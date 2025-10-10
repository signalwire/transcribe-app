FROM python:3.11-slim

# Install system dependencies
RUN apt-get update && apt-get install -y \
    gcc \
    libpq-dev \
    netcat-openbsd \
    && rm -rf /var/lib/apt/lists/*

# Set working directory
WORKDIR /application

# Copy requirements first for better caching
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Copy all application code
COPY app/ /application/app/
COPY config/ /application/config/
COPY wsgi.py /application/wsgi.py
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# Create migrations directory
RUN mkdir -p /application/migrations/versions

# Set Python path
ENV PYTHONPATH=/application

# Create a non-root user
RUN useradd -m -u 1000 appuser && chown -R appuser:appuser /application /entrypoint.sh
USER appuser

EXPOSE 3000

ENTRYPOINT ["/entrypoint.sh"]
CMD ["gunicorn", "--bind", "0.0.0.0:3000", "--workers", "1", "--worker-class", "eventlet", "--log-level", "info", "wsgi:app"]