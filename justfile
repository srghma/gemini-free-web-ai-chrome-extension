set shell := ["bash", "-euo", "pipefail", "-c"]

default:
    @just --list

# Install / sync Extension and Server dependencies
setup:
    cd extension && bun install --frozen-lockfile
    cd server && bun install --frozen-lockfile

update:
    cd extension && bun update --latest
    cd server && bun update --latest

# Run all checks, linters, tests, and builds
all: ext-lint ext-test ext-build srv-check srv-lint srv-test srv-build

# Format both Extension and Server sources
fmt: ext-fmt srv-fmt
# Regenerate google-ai-functions.json from shared/toolCallSchemas.ts
gen-functions:
    ./gen-google-ai-functions.ts


# Convenience aliases
check: srv-check
lint: ext-lint srv-lint
test: ext-test srv-test
build: ext-build srv-build
start: srv-start
dev: srv-dev

# --- Chrome Extension (extension/) ---

ext-fmt:
    cd extension && bun run check

ext-lint:
    cd extension && bunx biome check src aistudio-select-system-instruction-on-enter-chrome-extension-src vite.config.ts vite.aistudio-defaults.config.ts

ext-test:
    cd extension && bun test

ext-build:
    cd extension && bun run build

# --- Unified SvelteKit + Bun Server (server/) ---

srv-fmt:
    cd server && bun run format

srv-check:
    cd server && bun run check

srv-lint:
    cd server && bun run lint

srv-test:
    cd server && bun test tests

srv-build:
    cd server && bun run build

srv-dev:
    cd server && bun run dev

srv-start:
    cd server && bun run start
