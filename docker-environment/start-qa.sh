#!/bin/bash

# QA Docker Environment Startup Script
# Usage:
#   ./start-qa.sh              # Start services locally at http://localhost:3000
#   ./start-qa.sh --tunnel     # Start services + ngrok tunnel for remote access
#   ./start-qa.sh --reset-env  # Reset frontend .env and start

set -e

cd "$(dirname "$0")"

echo "Starting QA Docker Environment..."

# Copy env file to frontend if it doesn't exist
if [ ! -f "../frontend/.env.local" ] || [ "$1" == "--reset-env" ]; then
    cp ./frontend.env ../frontend/.env.local
    echo "Created frontend/.env.local"
fi

# Build and start all services
echo "Starting Docker containers..."
docker compose -f docker-compose.qa.yml up --build -d

echo ""
echo "Waiting for services to be ready..."
sleep 10

# Check if services are running
if docker compose -f docker-compose.qa.yml ps | grep -q "Up"; then
    echo ""
    echo "All services are running!"
    echo ""
    echo "Local URL: http://localhost:3000"
    echo ""

    if [ "$1" == "--tunnel" ]; then
        echo "Starting ngrok tunnel..."
        echo "Press Ctrl+C to stop the tunnel"
        echo ""
        ngrok http 3000
    else
        echo "To expose for remote QA testing, run:"
        echo "  ngrok http 3000"
        echo ""
        echo "To view logs:"
        echo "  docker compose -f docker-compose.qa.yml logs -f"
        echo ""
        echo "To stop:"
        echo "  docker compose -f docker-compose.qa.yml down"
    fi
else
    echo "Some services failed to start. Check logs:"
    echo "  docker compose -f docker-compose.qa.yml logs"
    exit 1
fi
