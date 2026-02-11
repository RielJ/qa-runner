#!/bin/bash

#===============================================================================
# QA Development Environment Runner
#===============================================================================
# This script sets up and runs both the frontend and backend for QA testing.
# Non-technical testers can run the full stack with a single command.
#
# USAGE:
#   ./qa-runner.sh --frontend-branch <branch> --backend-branch <branch>
#   ./qa-runner.sh -f <branch> -b <branch>
#   ./qa-runner.sh -f <branch> -b <branch> --fresh --seed
#   ./qa-runner.sh --help
#
# EXAMPLES:
#   ./qa-runner.sh -f main -b main                    # Normal run
#   ./qa-runner.sh -f main -b main --fresh            # Fresh database
#   ./qa-runner.sh -f main -b main --fresh --seed     # Fresh DB + test data
#   ./qa-runner.sh -f main -b main --reset-all        # Complete reset
#
# PREREQUISITES (will be checked and installed automatically):
#   - Homebrew
#   - Docker Desktop
#   - Git
#   - Node.js (configurable version)
#   - Add your own package manager checks in the "Prerequisite Checking" section
#
# CUSTOMIZATION:
#   Update the "Configuration" section below to match your project:
#   - Directory names, ports, Node.js version, startup commands, etc.
#===============================================================================

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
NC='\033[0m' # No Color

#===============================================================================
# Configuration — CUSTOMIZE THESE FOR YOUR PROJECT
#===============================================================================

FRONTEND_DIR="frontend"
BACKEND_DIR="backend"
REQUIRED_NODE_VERSION="20"
SCRIPT_VERSION="1.0.0"

# Docker compose file used for infrastructure services (database, cache, etc.)
DOCKER_COMPOSE_FILE="docker-compose.dev.yml"

# Commands — replace these with your project's actual commands
BACKEND_INSTALL_CMD="npm install"           # e.g. "uv sync --all-extras", "pip install -r requirements.txt", "bundle install"
BACKEND_MIGRATE_CMD="npm run migrate"       # e.g. "npx prisma migrate deploy", "python manage.py migrate", "rake db:migrate"
BACKEND_SEED_CMD="npm run seed"             # e.g. "npx prisma db seed", "python manage.py seed_data"
BACKEND_START_CMD="npm start"               # e.g. "node server.js", "python manage.py runserver", "rails server"
FRONTEND_INSTALL_CMD="npm install"          # e.g. "pnpm install", "yarn install"
FRONTEND_START_CMD="npm run dev"            # e.g. "pnpm dev", "yarn dev"

# Process names to kill on --stop (used with pkill -f)
BACKEND_PROCESS_PATTERN="node server"       # e.g. "manage.py runserver", "rails server"
FRONTEND_PROCESS_PATTERN="node.*dev"        # e.g. "vite", "next dev"

# Ports
FRONTEND_PORT="3000"
BACKEND_PORT="8000"
DB_PORT="5432"
REDIS_PORT="6379"

# Self-update URL (optional — set to your own Gist or raw GitHub URL)
# GIST_RAW_URL="https://gist.githubusercontent.com/your-user/your-gist-id/raw/qa-runner.sh"
GIST_RAW_URL=""

# Default values
FRONTEND_BRANCH=""
BACKEND_BRANCH=""
SKIP_PREREQ_CHECK=false
FRESH_DATABASE=false
SEED_DATABASE=false
RESET_ALL=false
SETUP_ONLY=false
STOP_ONLY=false
UPDATE_SCRIPT=false

#===============================================================================
# Helper Functions
#===============================================================================

print_banner() {
    echo ""
    echo -e "${CYAN}╔════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║           QA Development Environment Runner              ║${NC}"
    echo -e "${CYAN}║                     Version: ${SCRIPT_VERSION}                          ║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

print_step() {
    echo -e "${BLUE}▶${NC} $1"
}

print_success() {
    echo -e "${GREEN}✓${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}⚠${NC} $1"
}

print_error() {
    echo -e "${RED}✗${NC} $1"
}

print_info() {
    echo -e "${CYAN}ℹ${NC} $1"
}

print_danger() {
    echo -e "${MAGENTA}!${NC} $1"
}

update_script() {
    if [ -z "$GIST_RAW_URL" ]; then
        print_error "No update URL configured. Set GIST_RAW_URL in the script."
        return 1
    fi

    print_banner
    print_step "Checking for updates..."
    echo ""

    local temp_file=$(mktemp)
    if curl -fsSL "$GIST_RAW_URL" -o "$temp_file" 2>/dev/null; then
        # Verify it's actually a script, not an HTML error page
        if head -1 "$temp_file" | grep -q "^#!/bin/bash"; then
            local new_version=$(grep "^SCRIPT_VERSION=" "$temp_file" | cut -d'"' -f2)

            if [ "$new_version" != "$SCRIPT_VERSION" ]; then
                print_info "New version available: $new_version (current: $SCRIPT_VERSION)"
                cp "$temp_file" "$0"
                chmod +x "$0"
                rm "$temp_file"
                print_success "Script updated to version $new_version"
                echo ""
                echo "Run the script again to use the new version."
            else
                rm "$temp_file"
                print_success "Already on latest version ($SCRIPT_VERSION)"
            fi
        else
            rm "$temp_file"
            print_error "Downloaded file doesn't look like a valid script"
            return 1
        fi
    else
        rm "$temp_file" 2>/dev/null || true
        print_error "Failed to download update. Check your internet connection."
        return 1
    fi
}

show_help() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Required Options (except for --stop):"
    echo "  -f, --frontend-branch BRANCH   Branch to checkout for frontend"
    echo "  -b, --backend-branch BRANCH    Branch to checkout for backend"
    echo ""
    echo "Quick Commands:"
    echo "  --stop                         Stop all running services and Docker containers"
    echo "  --update                       Update this script to the latest version"
    echo ""
    echo "Database Options:"
    echo "  --fresh                        Wipe database completely and start fresh"
    echo "  --seed                         Seed database with test data after setup"
    echo "  --reset-all                    Full reset: wipe DB, remove dependencies, reinstall"
    echo ""
    echo "Other Options:"
    echo "  --setup-only                   Setup everything but don't start servers"
    echo "  --skip-prereq                  Skip prerequisite checks"
    echo "  -h, --help                     Show this help message"
    echo ""
    echo "Examples:"
    echo "  $0 --stop                                # Stop everything"
    echo "  $0 -f main -b main                       # Normal run"
    echo "  $0 -f main -b main --fresh               # Fresh database (wipes all data)"
    echo "  $0 -f main -b main --fresh --seed        # Fresh DB with test data"
    echo "  $0 -f main -b main --seed                # Keep DB, add test data"
    echo "  $0 -f main -b main --reset-all           # Complete reset of everything"
    echo "  $0 -f main -b main --setup-only          # Setup without running servers"
    echo ""
    echo "Database Reset Levels:"
    echo "  --fresh      Stops Docker, removes volumes, restarts, runs migrations"
    echo "  --seed       Runs your seed command to populate test data"
    echo "  --reset-all  Does --fresh + removes node_modules/.venv + reinstalls"
    echo ""
}

confirm_action() {
    local message=$1
    echo ""
    echo -e "${YELLOW}╔════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${YELLOW}║                        WARNING                            ║${NC}"
    echo -e "${YELLOW}╚════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "${YELLOW}$message${NC}"
    echo ""
    read -p "Are you sure you want to continue? (y/N): " -n 1 -r
    echo ""
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        print_info "Operation cancelled."
        exit 0
    fi
}

#===============================================================================
# Prerequisite Checking
#===============================================================================

check_homebrew() {
    if ! command -v brew &> /dev/null; then
        print_error "Homebrew is not installed!"
        echo ""
        echo "Please install Homebrew by running:"
        echo -e "${YELLOW}/bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\"${NC}"
        echo ""
        echo "After installation, restart your terminal and run this script again."
        return 1
    fi
    print_success "Homebrew is installed"
    return 0
}

check_git() {
    if ! command -v git &> /dev/null; then
        print_error "Git is not installed!"
        echo ""
        echo "Installing Git via Homebrew..."
        brew install git
        if [ $? -ne 0 ]; then
            print_error "Failed to install Git"
            return 1
        fi
    fi
    print_success "Git is installed ($(git --version | cut -d' ' -f3))"
    return 0
}

check_docker() {
    if ! command -v docker &> /dev/null; then
        print_error "Docker is not installed!"
        echo ""
        echo "Installing Docker Desktop via Homebrew..."
        brew install --cask docker
        if [ $? -ne 0 ]; then
            print_error "Failed to install Docker Desktop"
            echo "Please install Docker Desktop manually from: https://www.docker.com/products/docker-desktop"
            return 1
        fi
        echo ""
        print_warning "Docker Desktop has been installed. Please:"
        echo "  1. Open Docker Desktop from your Applications folder"
        echo "  2. Complete the setup wizard"
        echo "  3. Wait for Docker to start (whale icon in menu bar)"
        echo "  4. Run this script again"
        return 1
    fi

    # Check if Docker daemon is running
    if ! docker info &> /dev/null; then
        print_warning "Docker Desktop is not running. Starting it now..."
        open -a Docker

        # Wait for Docker to be ready
        print_info "Waiting for Docker to start (this may take a minute)..."
        local max_attempts=60
        local attempt=1
        while ! docker info &> /dev/null; do
            if [ $attempt -ge $max_attempts ]; then
                print_error "Docker failed to start within 60 seconds"
                echo "Please start Docker Desktop manually and run this script again"
                return 1
            fi
            echo -n "."
            sleep 2
            ((attempt++))
        done
        echo ""
        print_success "Docker Desktop is now running"
    else
        print_success "Docker is installed and running"
    fi
    return 0
}

check_node() {
    if ! command -v node &> /dev/null; then
        print_error "Node.js is not installed!"
        echo ""
        echo "Installing Node.js v${REQUIRED_NODE_VERSION} via Homebrew..."
        brew install node@${REQUIRED_NODE_VERSION}
        if [ $? -ne 0 ]; then
            print_error "Failed to install Node.js"
            return 1
        fi
        echo "export PATH=\"/opt/homebrew/opt/node@${REQUIRED_NODE_VERSION}/bin:\$PATH\"" >> ~/.zshrc
        export PATH="/opt/homebrew/opt/node@${REQUIRED_NODE_VERSION}/bin:$PATH"
    fi

    # Check version
    NODE_VERSION=$(node -v | sed 's/v//' | cut -d'.' -f1)
    if [ "$NODE_VERSION" -lt "$REQUIRED_NODE_VERSION" ]; then
        print_warning "Node.js version is v$(node -v), but v${REQUIRED_NODE_VERSION}+ is recommended"
        echo "Would you like to upgrade? (y/n)"
        read -r response
        if [[ "$response" =~ ^[Yy]$ ]]; then
            brew install node@${REQUIRED_NODE_VERSION}
            export PATH="/opt/homebrew/opt/node@${REQUIRED_NODE_VERSION}/bin:$PATH"
        fi
    fi
    print_success "Node.js is installed ($(node -v))"
    return 0
}

# ──────────────────────────────────────────────────────────────
# CUSTOMIZE: Add checks for your package managers below.
# Follow the same pattern: check if installed, install if not.
#
# Examples:
#
#   check_pnpm() {
#       if ! command -v pnpm &> /dev/null; then
#           brew install pnpm
#       fi
#       print_success "pnpm is installed ($(pnpm -v))"
#   }
#
#   check_yarn() {
#       if ! command -v yarn &> /dev/null; then
#           npm install -g yarn
#       fi
#       print_success "yarn is installed ($(yarn -v))"
#   }
#
#   check_uv() {
#       if ! command -v uv &> /dev/null; then
#           brew install uv
#       fi
#       print_success "uv is installed ($(uv --version))"
#   }
# ──────────────────────────────────────────────────────────────

run_prerequisite_checks() {
    echo ""
    print_step "Checking prerequisites..."
    echo ""

    local failed=false

    check_homebrew || failed=true

    if [ "$failed" = true ]; then
        echo ""
        print_error "Please install Homebrew first, then run this script again."
        exit 1
    fi

    check_git || failed=true
    check_docker || failed=true
    check_node || failed=true
    # CUSTOMIZE: Add your package manager checks here, e.g.:
    # check_pnpm || failed=true
    # check_uv || failed=true

    if [ "$failed" = true ]; then
        echo ""
        print_error "Some prerequisites are missing. Please fix the issues above and run this script again."
        exit 1
    fi

    echo ""
    print_success "All prerequisites are met!"
    echo ""
}

#===============================================================================
# Repository Management
#===============================================================================

check_directory_exists() {
    local dir=$1
    if [ ! -d "$dir" ]; then
        print_error "Directory '$dir' not found!"
        echo "Make sure you have cloned both repositories in this folder."
        echo ""
        echo "Expected structure:"
        echo "  $(pwd)/"
        echo "  ├── $FRONTEND_DIR/"
        echo "  └── $BACKEND_DIR/"
        exit 1
    fi
}

update_branch() {
    local dir=$1
    local branch=$2
    local name=$3

    print_step "Updating $name to branch: $branch"

    cd "$dir"

    # Fetch all branches from remote
    print_info "Fetching latest changes..."
    git fetch --all --prune

    # Check if branch exists
    if ! git rev-parse --verify "origin/$branch" &> /dev/null; then
        print_error "Branch '$branch' does not exist in $name repository!"
        echo "Available branches:"
        git branch -r | grep -v HEAD | sed 's/origin\//  /' | head -20
        cd ..
        exit 1
    fi

    # Stash any local changes
    if [ -n "$(git status --porcelain)" ]; then
        print_warning "Local changes detected. Stashing..."
        git stash push -m "Auto-stash by qa-runner on $(date)"
    fi

    # Checkout the branch
    git checkout "$branch" 2>/dev/null || git checkout -b "$branch" "origin/$branch"

    # Pull latest changes
    print_info "Pulling latest changes..."
    git pull origin "$branch"

    print_success "$name is now on branch '$branch' ($(git rev-parse --short HEAD))"

    cd ..
}

#===============================================================================
# Database Management
#===============================================================================

reset_database() {
    print_step "Resetting database (fresh start)..."
    echo ""

    cd "$BACKEND_DIR"

    # Stop any running containers
    print_info "Stopping Docker services..."
    docker compose -f "$DOCKER_COMPOSE_FILE" down 2>/dev/null || true

    # Remove volumes to wipe all data
    print_danger "Removing database volumes (all data will be erased)..."
    docker compose -f "$DOCKER_COMPOSE_FILE" down -v 2>/dev/null || true

    print_success "Database volumes removed"

    cd ..
}

reset_all_dependencies() {
    print_step "Performing full reset (removing all dependencies)..."
    echo ""

    # Reset backend
    print_info "Removing backend virtual environment..."
    cd "$BACKEND_DIR"
    rm -rf .venv
    rm -rf __pycache__
    rm -rf .mypy_cache
    rm -rf .pytest_cache
    rm -rf .ruff_cache
    print_success "Backend dependencies removed"
    cd ..

    # Reset frontend
    print_info "Removing frontend node_modules..."
    cd "$FRONTEND_DIR"
    rm -rf node_modules
    rm -rf dist
    rm -rf .vite
    print_success "Frontend dependencies removed"
    cd ..
}

seed_database() {
    print_step "Seeding database with test data..."
    echo ""

    cd "$BACKEND_DIR"

    # ──────────────────────────────────────────────────────────────
    # CUSTOMIZE: Replace these with your own seed commands
    # ──────────────────────────────────────────────────────────────
    print_info "Running seed command..."
    $BACKEND_SEED_CMD || print_warning "Some seed data may already exist"

    cd ..
    print_success "Database seeding complete!"
    echo ""
}

#===============================================================================
# Service Management
#===============================================================================

setup_backend() {
    print_step "Setting up backend..."

    cd "$BACKEND_DIR"

    # Start Docker services (database, cache, etc.)
    print_info "Starting Docker services..."
    docker compose -f "$DOCKER_COMPOSE_FILE" up -d

    # Wait for database to be ready
    print_info "Waiting for database to be ready..."
    local max_attempts=30
    local attempt=1
    while ! docker compose -f "$DOCKER_COMPOSE_FILE" exec -T postgres pg_isready &>/dev/null; do
        if [ $attempt -ge $max_attempts ]; then
            print_warning "Database took too long to start, continuing anyway..."
            break
        fi
        echo -n "."
        sleep 1
        ((attempt++))
    done
    echo ""

    # Install dependencies
    print_info "Installing backend dependencies..."
    $BACKEND_INSTALL_CMD

    # Copy .env.example to .env if .env doesn't exist
    if [ ! -f ".env" ]; then
        if [ -f ".env.example" ]; then
            print_info "Creating .env from .env.example..."
            cp .env.example .env
            print_warning "Please review and update .env with proper values if needed"
        fi
    fi

    # Run migrations
    print_info "Running database migrations..."
    $BACKEND_MIGRATE_CMD

    cd ..
    print_success "Backend setup complete!"
}

setup_frontend() {
    print_step "Setting up frontend..."

    cd "$FRONTEND_DIR"

    # Install dependencies
    print_info "Installing frontend dependencies..."
    $FRONTEND_INSTALL_CMD

    # Copy .env.example to .env if .env doesn't exist
    if [ ! -f ".env" ]; then
        if [ -f ".env.example" ]; then
            print_info "Creating .env from .env.example..."
            cp .env.example .env
        fi
    fi

    cd ..
    print_success "Frontend setup complete!"
}

run_services() {
    print_step "Starting services..."
    echo ""

    # Start backend in background
    print_info "Starting backend server..."
    cd "$BACKEND_DIR"
    $BACKEND_START_CMD &
    BACKEND_PID=$!
    cd ..

    # Give backend a moment to start
    sleep 2

    # Start frontend in background
    print_info "Starting frontend server..."
    cd "$FRONTEND_DIR"
    $FRONTEND_START_CMD &
    FRONTEND_PID=$!
    cd ..

    echo ""
    echo -e "${GREEN}╔════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║                   Services are running!                   ║${NC}"
    echo -e "${GREEN}╚════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "${CYAN}Frontend:${NC}      http://localhost:${FRONTEND_PORT}"
    echo -e "${CYAN}Backend:${NC}       http://localhost:${BACKEND_PORT}"
    echo ""
    echo -e "${YELLOW}Press Ctrl+C to stop all services${NC}"
    echo ""

    # Handle Ctrl+C gracefully
    trap cleanup SIGINT SIGTERM

    # Wait for processes
    wait
}

cleanup() {
    echo ""
    print_step "Shutting down services..."

    # Kill frontend
    if [ ! -z "$FRONTEND_PID" ]; then
        kill $FRONTEND_PID 2>/dev/null || true
    fi

    # Kill backend
    if [ ! -z "$BACKEND_PID" ]; then
        kill $BACKEND_PID 2>/dev/null || true
    fi

    # Kill any additional workers
    # if [ ! -z "$WORKER_PID" ]; then
    #     kill $WORKER_PID 2>/dev/null || true
    # fi

    # Stop Docker services
    cd "$BACKEND_DIR"
    docker compose -f "$DOCKER_COMPOSE_FILE" down
    cd ..

    print_success "All services stopped"
    exit 0
}

stop_all_services() {
    print_banner
    print_step "Stopping all services..."
    echo ""

    # Kill running processes
    print_info "Stopping frontend processes..."
    pkill -f "$FRONTEND_PROCESS_PATTERN" 2>/dev/null || true

    print_info "Stopping backend processes..."
    pkill -f "$BACKEND_PROCESS_PATTERN" 2>/dev/null || true

    # Stop Docker services
    if [ -d "$BACKEND_DIR" ]; then
        print_info "Stopping Docker services..."
        cd "$BACKEND_DIR"
        docker compose -f "$DOCKER_COMPOSE_FILE" down 2>/dev/null || true
        cd ..
    fi

    echo ""
    print_success "All services have been stopped!"
    echo ""
    echo "Ports should now be free:"
    echo "  - Frontend: ${FRONTEND_PORT}"
    echo "  - Backend:  ${BACKEND_PORT}"
    echo "  - Database: ${DB_PORT}"
    echo "  - Redis:    ${REDIS_PORT}"
    echo ""
}

#===============================================================================
# Main Script
#===============================================================================

# Parse command line arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -f|--frontend-branch)
            FRONTEND_BRANCH="$2"
            shift 2
            ;;
        -b|--backend-branch)
            BACKEND_BRANCH="$2"
            shift 2
            ;;
        --fresh)
            FRESH_DATABASE=true
            shift
            ;;
        --seed)
            SEED_DATABASE=true
            shift
            ;;
        --reset-all)
            RESET_ALL=true
            FRESH_DATABASE=true
            shift
            ;;
        --setup-only)
            SETUP_ONLY=true
            shift
            ;;
        --stop)
            STOP_ONLY=true
            shift
            ;;
        --update)
            UPDATE_SCRIPT=true
            shift
            ;;
        --skip-prereq)
            SKIP_PREREQ_CHECK=true
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            print_error "Unknown option: $1"
            show_help
            exit 1
            ;;
    esac
done

# Handle --stop command (doesn't require branches)
if [ "$STOP_ONLY" = true ]; then
    stop_all_services
    exit 0
fi

# Handle --update command (doesn't require branches)
if [ "$UPDATE_SCRIPT" = true ]; then
    update_script
    exit 0
fi

# Validate required arguments
if [ -z "$FRONTEND_BRANCH" ] || [ -z "$BACKEND_BRANCH" ]; then
    print_error "Both frontend and backend branches are required!"
    echo ""
    show_help
    exit 1
fi

# Main execution
print_banner

echo -e "${CYAN}Configuration:${NC}"
echo "  Frontend branch: $FRONTEND_BRANCH"
echo "  Backend branch:  $BACKEND_BRANCH"
echo "  Fresh database:  $FRESH_DATABASE"
echo "  Seed database:   $SEED_DATABASE"
echo "  Reset all:       $RESET_ALL"
echo "  Setup only:      $SETUP_ONLY"
echo ""

# Confirmation for destructive operations
if [ "$FRESH_DATABASE" = true ]; then
    confirm_action "This will ERASE ALL DATA in your local database!"
fi

if [ "$RESET_ALL" = true ]; then
    confirm_action "This will ERASE ALL DATA and remove all dependencies. This may take a while to reinstall."
fi

# Run prerequisite checks
if [ "$SKIP_PREREQ_CHECK" = false ]; then
    run_prerequisite_checks
fi

# Check directories exist
check_directory_exists "$FRONTEND_DIR"
check_directory_exists "$BACKEND_DIR"

# Perform reset operations if requested
if [ "$RESET_ALL" = true ]; then
    reset_database
    reset_all_dependencies
elif [ "$FRESH_DATABASE" = true ]; then
    reset_database
fi

# Update repositories to specified branches
update_branch "$BACKEND_DIR" "$BACKEND_BRANCH" "Backend"
update_branch "$FRONTEND_DIR" "$FRONTEND_BRANCH" "Frontend"

# Setup services
setup_backend
setup_frontend

# Seed database if requested
if [ "$SEED_DATABASE" = true ]; then
    seed_database
fi

# Run services unless setup-only mode
if [ "$SETUP_ONLY" = true ]; then
    echo ""
    echo -e "${GREEN}╔════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║                   Setup Complete!                         ║${NC}"
    echo -e "${GREEN}╚════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo "To start the services manually:"
    echo ""
    echo "  Backend:  cd $BACKEND_DIR && $BACKEND_START_CMD"
    echo "  Frontend: cd $FRONTEND_DIR && $FRONTEND_START_CMD"
    echo ""
    echo "To stop Docker services:"
    echo "  cd $BACKEND_DIR && docker compose -f $DOCKER_COMPOSE_FILE down"
    echo ""
else
    run_services
fi
