# QA Runner

A single bash script that lets non-technical QA testers run your full-stack app locally with one command. No dev experience required.

```bash
./qa-runner.sh -f feature/new-login -b main
```

The script checks for prerequisites, installs anything missing, checks out the specified branches, runs database migrations, and starts all services. The QA tester pastes one command, waits for green checkmarks, and opens `localhost:3000`.

## Why?

- **Staging deploys are slow** — 10-15 minutes per branch. QA shouldn't wait for a deploy cycle to test a one-line fix.
- **QA shouldn't depend on you** — if they need your machine or your help to test, you're the bottleneck.
- **QA shouldn't need dev knowledge** — they shouldn't have to understand git, Docker, or package managers.

## What's Included

This repo contains two approaches. Use whichever fits your situation, or both.

### Approach 1: Local Runner Script (recommended for daily QA)

`qa-runner.sh` — runs directly on the QA tester's machine with native speed.

```
qa-runner.sh          # The script — customize the Configuration section at the top
```

### Approach 2: Docker + ngrok (for remote access / CI)

`docker-environment/` — containerizes everything behind nginx, optionally exposed via ngrok.

```
docker-environment/
├── docker-compose.qa.yml    # All services: DB, cache, backend, frontend, nginx
├── Dockerfile.frontend      # Frontend container
├── nginx.conf               # Reverse proxy: /api -> backend, / -> frontend
├── start-qa.sh              # One-command startup with optional ngrok tunnel
├── backend.env              # Backend environment variables (placeholder)
└── frontend.env             # Frontend environment variables (placeholder)
```

## Quick Start

### Local Runner Script

1. Clone your frontend and backend repos into the same parent directory:

```
my-project/
├── frontend/
├── backend/
└── qa-runner.sh
```

2. Open `qa-runner.sh` and edit the **Configuration** section at the top to match your project:

```bash
FRONTEND_DIR="frontend"
BACKEND_DIR="backend"
REQUIRED_NODE_VERSION="20"
DOCKER_COMPOSE_FILE="docker-compose.dev.yml"

BACKEND_INSTALL_CMD="npm install"
BACKEND_MIGRATE_CMD="npm run migrate"
BACKEND_SEED_CMD="npm run seed"
BACKEND_START_CMD="npm start"
FRONTEND_INSTALL_CMD="npm install"
FRONTEND_START_CMD="npm run dev"
```

3. Make it executable and run:

```bash
chmod +x qa-runner.sh
./qa-runner.sh -f main -b main
```

### Docker Environment

1. Place the `docker-environment/` folder alongside your frontend and backend directories.

2. Edit `backend.env` and `frontend.env` with your actual environment variables.

3. Update the `command` in `docker-compose.qa.yml` to match your backend's install/start commands.

4. Run:

```bash
cd docker-environment
./start-qa.sh             # Local access at http://localhost:3000
./start-qa.sh --tunnel    # Expose via ngrok for remote QA
```

## Usage

```bash
# Normal run — test a frontend feature branch against main backend
./qa-runner.sh -f feature/new-login -b main

# Test a backend fix
./qa-runner.sh -f main -b fix/api-validation

# Fresh database (wipes all data, reruns migrations)
./qa-runner.sh -f main -b main --fresh

# Fresh database with test data
./qa-runner.sh -f main -b main --fresh --seed

# Full reset — wipe DB + remove all dependencies + reinstall
./qa-runner.sh -f main -b main --reset-all

# Stop all running services
./qa-runner.sh --stop

# Update the script itself (requires GIST_RAW_URL to be set)
./qa-runner.sh --update

# Setup only (install deps, run migrations, but don't start servers)
./qa-runner.sh -f main -b main --setup-only
```

## Customization

The script is designed to be forked and customized. Look for `CUSTOMIZE` comments throughout the code for sections that need project-specific changes:

- **Configuration variables** at the top — commands, ports, directory names
- **Prerequisite checks** — add checks for your specific package managers
- **Seed command** — replace with your project's data seeding logic
- **Self-update URL** — set `GIST_RAW_URL` to distribute updates to your QA team

## How It Works

1. **Prerequisite checking** — verifies Homebrew, Git, Docker, and Node.js are installed. Installs missing tools automatically via Homebrew.
2. **Branch management** — fetches latest changes, stashes local modifications, checks out the specified branches.
3. **Backend setup** — starts Docker infrastructure (database, cache), installs dependencies, runs migrations.
4. **Frontend setup** — installs dependencies, copies `.env.example` if needed.
5. **Service startup** — starts backend and frontend as background processes, shows a clean summary with URLs.
6. **Clean shutdown** — traps Ctrl+C to kill all processes and stop Docker containers.

## Blog Post

For the full story behind this project, including why the Docker + ngrok approach was tried first and why the local script won, read the blog post:

[How I Let My QA Tester Run Our Full Stack App Without Any Dev Experience](https://rielj.xyz/blog/qa-runner-script-non-technical-testers)

## License

MIT
