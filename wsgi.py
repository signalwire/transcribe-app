import os
import sys
import logging

# Configure logging BEFORE importing Flask/app
logging.basicConfig(
    level=logging.DEBUG,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s',
    force=True
)

# Set specific loggers to DEBUG
logging.getLogger('app').setLevel(logging.DEBUG)
logging.getLogger('app.api').setLevel(logging.DEBUG)
logging.getLogger('app.services').setLevel(logging.DEBUG)
logging.getLogger('werkzeug').setLevel(logging.DEBUG)
logging.getLogger('gunicorn.error').setLevel(logging.DEBUG)
logging.getLogger('gunicorn.access').setLevel(logging.DEBUG)

# Add the app directory to the Python path
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from app import create_app, socketio

# Create the application instance
app = create_app()

# This is what Gunicorn will import
if __name__ == "__main__":
    port = int(os.environ.get('APP_PORT', 3000))
    socketio.run(app, debug=True, host='0.0.0.0', port=port)