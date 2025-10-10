#!/bin/bash

# Script to verify .env file is properly loaded by Docker

echo "🔍 Verifying environment configuration..."
echo ""

# Check if .env file exists
if [ ! -f .env ]; then
    echo "❌ .env file not found!"
    echo "   Run: cp .env.example .env"
    exit 1
fi

echo "✅ .env file found"
echo ""

# Source the .env file
set -a
source .env
set +a

# Check required variables
required_vars=(
    "SIGNALWIRE_SPACE"
    "SIGNALWIRE_PROJECT_ID"
    "SIGNALWIRE_API_TOKEN"
    "SIGNALWIRE_FROM_NUMBER"
    "POSTGRES_DB"
    "POSTGRES_USER"
    "POSTGRES_PASSWORD"
    "APP_PORT"
)

echo "📋 Checking required environment variables:"
echo ""

all_good=true
for var in "${required_vars[@]}"; do
    if [ -z "${!var}" ]; then
        echo "❌ $var is not set or empty"
        all_good=false
    else
        if [[ "$var" == *"TOKEN"* ]] || [[ "$var" == *"PASSWORD"* ]]; then
            echo "✅ $var: [REDACTED]"
        else
            echo "✅ $var: ${!var}"
        fi
    fi
done

echo ""

if [ "$all_good" = true ]; then
    echo "✅ All required environment variables are set!"
    echo ""
    echo "📦 Testing Docker Compose configuration..."
    docker-compose config > /dev/null 2>&1
    if [ $? -eq 0 ]; then
        echo "✅ Docker Compose configuration is valid!"
    else
        echo "❌ Docker Compose configuration has errors"
        echo "   Run: docker-compose config"
        exit 1
    fi
else
    echo "❌ Some environment variables are missing"
    echo "   Please edit .env file and set all required values"
    exit 1
fi

echo ""
echo "🎉 Environment is properly configured!"