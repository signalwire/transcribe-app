#!/bin/sh

echo "Starting SignalWire Transcription Service..."

# Set Python path
export PYTHONPATH=/application

# Wait for database to be ready
echo "Waiting for PostgreSQL..."
while ! nc -z postgres 5432; do
    sleep 0.1
done
echo "PostgreSQL is ready!"

# Wait for Redis to be ready
echo "Waiting for Redis..."
while ! nc -z redis 6379; do
    sleep 0.1
done
echo "Redis is ready!"

# Change to application directory
cd /application

# Initialize database if needed
if [ ! -d "/application/migrations/versions" ]; then
    echo "Initializing database migrations..."
    flask db init
fi

# Run migrations
echo "Running database migrations..."
flask db migrate -m "Auto migration" 2>/dev/null || true
flask db upgrade

# Start the application
echo "Starting Flask application on port ${APP_PORT:-3000}..."

# Execute the command passed to the container
exec "$@"