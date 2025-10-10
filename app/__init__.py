from flask import Flask
from flask_sqlalchemy import SQLAlchemy
from flask_migrate import Migrate
from flask_cors import CORS
from flask_socketio import SocketIO
from flask_bcrypt import Bcrypt
from werkzeug.middleware.proxy_fix import ProxyFix
import redis
import os

# Initialize extensions with session options for thread safety
db = SQLAlchemy()
migrate = Migrate()
socketio = SocketIO()
bcrypt = Bcrypt()
redis_client = None


def create_app(config_name=None):
    """Application factory pattern."""
    from config.config import config

    app = Flask(__name__)

    # Load configuration
    config_name = config_name or os.environ.get('FLASK_ENV', 'development')
    app.config.from_object(config[config_name])

    # Add ProxyFix middleware to handle X-Forwarded headers from nginx
    app.wsgi_app = ProxyFix(app.wsgi_app, x_for=1, x_proto=1, x_host=1, x_prefix=1)

    # Initialize extensions
    db.init_app(app)
    migrate.init_app(app, db, directory='/application/migrations')
    bcrypt.init_app(app)

    # Configure CORS
    CORS(app, origins=app.config['CORS_ORIGINS'], supports_credentials=True)

    # Initialize SocketIO
    socketio.init_app(
        app,
        cors_allowed_origins=app.config['CORS_ORIGINS'],
        async_mode=app.config['SOCKETIO_ASYNC_MODE'],
        logger=True,
        engineio_logger=True
    )

    # Initialize Redis with connection pooling and retries
    global redis_client
    from redis.connection import ConnectionPool
    from redis.retry import Retry
    from redis.backoff import ExponentialBackoff

    # Create retry strategy
    retry = Retry(ExponentialBackoff(cap=10, base=1), 3)

    # Create connection pool with robust settings
    pool = ConnectionPool.from_url(
        app.config['REDIS_URL'],
        decode_responses=True,
        socket_timeout=10,
        socket_connect_timeout=10,
        socket_keepalive=True,
        retry_on_timeout=True,
        retry_on_error=[ConnectionError, TimeoutError],
        retry=retry,
        health_check_interval=30,
        max_connections=50
    )

    redis_client = redis.Redis(connection_pool=pool)

    # Test connection with retry
    try:
        redis_client.ping()
        app.logger.info(f"Redis connected successfully at {app.config['REDIS_URL']}")
    except Exception as e:
        app.logger.warning(f"Initial Redis connection failed: {str(e)} - will retry on demand")

    # Register blueprints
    from app.api import auth_bp, calls_bp, swml_bp, webhooks_bp

    app.register_blueprint(auth_bp, url_prefix='/api/auth')
    app.register_blueprint(calls_bp, url_prefix='/api/calls')
    app.register_blueprint(swml_bp, url_prefix='/api/swml')
    app.register_blueprint(webhooks_bp, url_prefix='/api/webhooks')

    # Register SocketIO events
    from app.services import socketio_events

    # Configure logging for the app
    import logging
    import sys

    # Create a logger for the app
    app.logger.setLevel(logging.DEBUG)

    # Create console handler with formatting
    handler = logging.StreamHandler(sys.stdout)
    handler.setLevel(logging.DEBUG)
    formatter = logging.Formatter('%(asctime)s - %(name)s - %(levelname)s - %(message)s')
    handler.setFormatter(formatter)

    # Add handler to app logger
    app.logger.addHandler(handler)

    # Also set up module loggers
    for module in ['app.api', 'app.services', 'app.models']:
        module_logger = logging.getLogger(module)
        module_logger.setLevel(logging.DEBUG)
        module_logger.addHandler(handler)

    # Add request/response logging middleware
    @app.before_request
    def log_request():
        """Log all incoming requests."""
        import json
        from flask import request

        app.logger.info("="*60)
        app.logger.info(f"REQUEST: {request.method} {request.path}")
        app.logger.info(f"Full URL: {request.url}")
        app.logger.info(f"Remote IP: {request.remote_addr}")
        app.logger.info(f"Headers: {dict(request.headers)}")

        if request.args:
            app.logger.info(f"Query Params: {dict(request.args)}")

        if request.form:
            app.logger.info(f"Form Data: {dict(request.form)}")

        # Always try to get the body for POST/PUT/PATCH requests
        if request.method in ['POST', 'PUT', 'PATCH']:
            if request.is_json:
                try:
                    json_data = request.get_json(force=True, silent=False)
                    app.logger.info(f"JSON Body: {json.dumps(json_data, indent=2)}")
                except Exception as e:
                    app.logger.info(f"JSON Parse Error: {e}")
                    if request.data:
                        app.logger.info(f"Raw Body: {request.data.decode('utf-8', errors='ignore')}")
            elif request.form:
                app.logger.info(f"Form Body: {dict(request.form)}")
            elif request.data:
                app.logger.info(f"Raw Body: {request.data.decode('utf-8', errors='ignore')}")
            else:
                app.logger.info("No body content found")

        app.logger.info("="*60)

    @app.after_request
    def log_response(response):
        """Log all responses."""
        from flask import request

        app.logger.info(f"RESPONSE: {response.status_code} for {request.method} {request.path}")

        # Only log response body for non-200 statuses or specific paths
        if response.status_code >= 400:
            try:
                app.logger.info(f"Error Response: {response.get_data(as_text=True)[:1000]}")
            except:
                pass

        return response

    return app