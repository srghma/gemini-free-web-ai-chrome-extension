set shell := ["bash", "-euo", "pipefail", "-c"]

default:
    @just --list

# Install / sync Extension and Server dependencies
setup:
    cd extension && bun install --frozen-lockfile
    cd frontend && bun install --frozen-lockfile

update:
    cd extension && bun update --latest
    cd frontend && bun update --latest

# Run all checks, linters, tests, and builds
all: ext-lint ext-test ext-build srv-check srv-lint srv-build backend-check

# Format both Extension and Server sources
fmt: ext-fmt srv-fmt

# Convenience aliases
check: srv-check backend-check
lint: ext-lint srv-lint
test: ext-test backend-test

build: backend-generate-ts backend-generate-google-ai-functions ext-build srv-build

serve: build backend-exe-server

# --- Chrome Extension (extension/) ---

ext-fmt:
    cd extension && bun run check

ext-lint:
    cd extension && bunx biome check src aistudio-select-system-instruction-on-enter-chrome-extension-src vite.config.ts vite.aistudio-defaults.config.ts

ext-test:
    cd extension && bun test

ext-build:
    cd extension && bun run build

# --- Static SvelteKit Frontend (frontend/) ---

srv-fmt:
    cd frontend && bun run format

srv-check:
    cd frontend && bun run check

srv-lint:
    cd frontend && bun run lint

srv-build:
    cd frontend && bun run build

# --- Lean Backend (backend/) ---

backend-gen-roots:
    python3 backend/check-modules.py --write

backend-generate-ts:
    rm -rdf ./shared
    cd backend && lake exe generate-ts ../shared

backend-generate-google-ai-functions:
    cd backend && lake exe generate-google-ai-functions ../google-ai-functions.json

backend-exe-server:
    cd backend && lake exe server --port 5173 --static-dir ../frontend/build

backend-test:
    cd backend && lake exe ai-response-parser-spec
    # Build the `server` binary first: `server-spec` spawns `.lake/build/bin/server` directly
    # so it avoids `lake exe` startup/job-check overhead and fails loudly if missing.
    cd backend && lake build server && lake exe server-spec

backend-check:
    python3 backend/check-modules.py
    just backend-test
