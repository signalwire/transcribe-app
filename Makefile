# Makefile for SignalWire Transcription System

# Load environment variables from .env file
ifneq (,$(wildcard ./.env))
    include .env
    export
endif

# Variables
DOCKER_COMPOSE = docker-compose --env-file .env
APP_CONTAINER = signalwire-app
DB_CONTAINER = signalwire-db
REDIS_CONTAINER = signalwire-redis

# Export all environment variables for docker-compose
export COMPOSE_PROJECT_NAME ?= signalwire-transcription
export POSTGRES_DB ?= signalwire_transcribe
export POSTGRES_USER ?= postgres
export POSTGRES_PASSWORD ?= postgres123
export REDIS_PORT ?= 6379
export POSTGRES_PORT ?= 5432
export APP_PORT ?= 3000

# Colors for terminal output
GREEN = \033[0;32m
YELLOW = \033[1;33m
RED = \033[0;31m
NC = \033[0m # No Color

.PHONY: help
help: ## Show this help message
	@echo "$(GREEN)SignalWire Transcription System - Make Commands$(NC)"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "$(YELLOW)%-20s$(NC) %s\n", $$1, $$2}'

.PHONY: build
build: ## Build all Docker images
	@echo "$(GREEN)Building Docker images...$(NC)"
	$(DOCKER_COMPOSE) build --no-cache

.PHONY: rebuild
rebuild: down ## Rebuild all Docker images from scratch
	@echo "$(GREEN)Rebuilding Docker images from scratch...$(NC)"
	$(DOCKER_COMPOSE) build --no-cache --pull

.PHONY: up
up: ## Start all services in detached mode
	@echo "$(GREEN)Starting all services...$(NC)"
	$(DOCKER_COMPOSE) up -d
	@echo "$(GREEN)Services started successfully!$(NC)"
	@echo "API available at: http://localhost:$(APP_PORT)"

.PHONY: start
start: up ## Alias for 'up' - Start all services

.PHONY: stop
stop: ## Stop all services without removing containers
	@echo "$(YELLOW)Stopping all services...$(NC)"
	$(DOCKER_COMPOSE) stop

.PHONY: down
down: ## Stop and remove all containers
	@echo "$(RED)Stopping and removing all containers...$(NC)"
	$(DOCKER_COMPOSE) down

.PHONY: restart
restart: stop up ## Restart all services

.PHONY: logs
logs: ## Show logs from all services
	$(DOCKER_COMPOSE) logs -f

.PHONY: logs-app
logs-app: ## Show logs from app service only
	$(DOCKER_COMPOSE) logs -f app

.PHONY: logs-db
logs-db: ## Show logs from database service only
	$(DOCKER_COMPOSE) logs -f postgres

.PHONY: logs-redis
logs-redis: ## Show logs from Redis service only
	$(DOCKER_COMPOSE) logs -f redis

.PHONY: ps
ps: ## Show status of all services
	$(DOCKER_COMPOSE) ps

.PHONY: shell
shell: ## Open a shell in the app container
	@echo "$(GREEN)Opening shell in app container...$(NC)"
	$(DOCKER_COMPOSE) exec app /bin/sh

.PHONY: shell-db
shell-db: ## Open PostgreSQL shell
	@echo "$(GREEN)Opening PostgreSQL shell...$(NC)"
	$(DOCKER_COMPOSE) exec postgres psql -U $(POSTGRES_USER) -d $(POSTGRES_DB)

.PHONY: shell-redis
shell-redis: ## Open Redis CLI
	@echo "$(GREEN)Opening Redis CLI...$(NC)"
	$(DOCKER_COMPOSE) exec redis redis-cli

.PHONY: db-init
db-init: ## Initialize the database migrations
	@echo "$(GREEN)Initializing database migrations...$(NC)"
	$(DOCKER_COMPOSE) exec app flask db init

.PHONY: db-migrate
db-migrate: ## Create a new database migration
	@echo "$(GREEN)Creating database migration...$(NC)"
	@read -p "Enter migration message: " msg; \
	$(DOCKER_COMPOSE) exec app flask db migrate -m "$$msg"

.PHONY: db-upgrade
db-upgrade: ## Apply database migrations
	@echo "$(GREEN)Applying database migrations...$(NC)"
	$(DOCKER_COMPOSE) exec app flask db upgrade

.PHONY: db-downgrade
db-downgrade: ## Rollback database migration
	@echo "$(YELLOW)Rolling back database migration...$(NC)"
	$(DOCKER_COMPOSE) exec app flask db downgrade

.PHONY: db-setup
db-setup: db-init db-upgrade ## Initialize and upgrade database

.PHONY: clean
clean: down ## Stop containers and remove volumes
	@echo "$(RED)Removing all containers and volumes...$(NC)"
	$(DOCKER_COMPOSE) down -v

.PHONY: clean-all
clean-all: clean ## Deep clean - remove everything including images
	@echo "$(RED)Removing all images...$(NC)"
	$(DOCKER_COMPOSE) down --rmi all -v
	docker image prune -f

.PHONY: test
test: ## Run tests
	@echo "$(GREEN)Running tests...$(NC)"
	$(DOCKER_COMPOSE) exec app pytest

.PHONY: test-coverage
test-coverage: ## Run tests with coverage
	@echo "$(GREEN)Running tests with coverage...$(NC)"
	$(DOCKER_COMPOSE) exec app pytest --cov=app --cov-report=html --cov-report=term

.PHONY: format
format: ## Format Python code with black
	@echo "$(GREEN)Formatting code...$(NC)"
	$(DOCKER_COMPOSE) exec app black app/

.PHONY: lint
lint: ## Lint Python code with flake8
	@echo "$(GREEN)Linting code...$(NC)"
	$(DOCKER_COMPOSE) exec app flake8 app/

.PHONY: env-setup
env-setup: ## Copy .env.example to .env if it doesn't exist
	@if [ ! -f .env ]; then \
		echo "$(GREEN)Creating .env file from .env.example...$(NC)"; \
		cp .env.example .env; \
		echo "$(YELLOW)Please edit .env and add your SignalWire credentials$(NC)"; \
	else \
		echo "$(YELLOW).env file already exists$(NC)"; \
	fi

.PHONY: verify-env
verify-env: ## Verify environment configuration and Docker setup
	@bash scripts/verify-env.sh

.PHONY: check-env
check-env: ## Check if required environment variables are set
	@echo "$(GREEN)Checking environment variables...$(NC)"
	@if [ -z "$(SIGNALWIRE_SPACE)" ]; then \
		echo "$(RED)❌ SIGNALWIRE_SPACE is not set$(NC)"; \
		exit 1; \
	else \
		echo "$(GREEN)✓ SIGNALWIRE_SPACE: [SET]$(NC)"; \
	fi
	@if [ -z "$(SIGNALWIRE_PROJECT_ID)" ]; then \
		echo "$(RED)❌ SIGNALWIRE_PROJECT_ID is not set$(NC)"; \
		exit 1; \
	else \
		echo "$(GREEN)✓ SIGNALWIRE_PROJECT_ID: [SET]$(NC)"; \
	fi
	@if [ -z "$(SIGNALWIRE_API_TOKEN)" ]; then \
		echo "$(RED)❌ SIGNALWIRE_API_TOKEN is not set$(NC)"; \
		exit 1; \
	else \
		echo "$(GREEN)✓ SIGNALWIRE_API_TOKEN: [SET]$(NC)"; \
	fi
	@if [ -z "$(SIGNALWIRE_FROM_NUMBER)" ]; then \
		echo "$(RED)❌ SIGNALWIRE_FROM_NUMBER is not set$(NC)"; \
		exit 1; \
	else \
		echo "$(GREEN)✓ SIGNALWIRE_FROM_NUMBER: $(SIGNALWIRE_FROM_NUMBER)$(NC)"; \
	fi
	@echo "$(GREEN)✓ All required environment variables are set!$(NC)"

.PHONY: quick-start
quick-start: env-setup build up db-setup ## Quick start - setup everything and start
	@echo "$(GREEN)================================$(NC)"
	@echo "$(GREEN)SignalWire Transcription System is ready!$(NC)"
	@echo "$(GREEN)================================$(NC)"
	@echo ""
	@echo "API available at: http://localhost:$(APP_PORT)"
	@echo ""
	@echo "Next steps:"
	@echo "1. Edit .env file with your SignalWire credentials"
	@echo "2. Run 'make check-env' to verify configuration"
	@echo "3. Restart services: make restart"
	@echo "4. Check logs: make logs"

.PHONY: status
status: ## Show detailed status of all services
	@echo "$(GREEN)Service Status:$(NC)"
	@$(DOCKER_COMPOSE) ps
	@echo ""
	@echo "$(GREEN)Port Mappings:$(NC)"
	@echo "- Flask App: http://localhost:$(APP_PORT)"
	@echo "- PostgreSQL: localhost:$(POSTGRES_PORT)"
	@echo "- Redis: localhost:$(REDIS_PORT)"

.PHONY: backup-db
backup-db: ## Backup the database
	@echo "$(GREEN)Backing up database...$(NC)"
	@mkdir -p backups
	@BACKUP_FILE="backups/backup_$$(date +%Y%m%d_%H%M%S).sql"; \
	$(DOCKER_COMPOSE) exec -T postgres pg_dump -U $(POSTGRES_USER) $(POSTGRES_DB) > $$BACKUP_FILE; \
	echo "$(GREEN)Database backed up to $$BACKUP_FILE$(NC)"

.PHONY: restore-db
restore-db: ## Restore database from backup
	@echo "$(YELLOW)Available backups:$(NC)"
	@ls -la backups/*.sql 2>/dev/null || echo "No backups found"
	@read -p "Enter backup filename (e.g., backups/backup_20240101_120000.sql): " backup_file; \
	if [ -f "$$backup_file" ]; then \
		echo "$(GREEN)Restoring database from $$backup_file...$(NC)"; \
		$(DOCKER_COMPOSE) exec -T postgres psql -U $(POSTGRES_USER) $(POSTGRES_DB) < $$backup_file; \
		echo "$(GREEN)Database restored successfully$(NC)"; \
	else \
		echo "$(RED)Backup file not found$(NC)"; \
	fi

.PHONY: monitor
monitor: ## Monitor services with watch
	@watch -n 2 docker-compose ps

.PHONY: dev
dev: ## Start services with live code reloading
	@echo "$(GREEN)Starting in development mode with live reloading...$(NC)"
	$(DOCKER_COMPOSE) up

# Default target
.DEFAULT_GOAL := help