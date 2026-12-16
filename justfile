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
all: ext-lint ext-test ext-build srv-check srv-lint srv-test srv-build

# Format both Extension and Server sources
fmt: ext-fmt srv-fmt
# Regenerate google-ai-functions.json from shared/toolCallSchemas.ts
gen-functions:
    cd backend && lake exe generate-google-ai-functions ../google-ai-functions.json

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
    cd frontend && bun run format

srv-check:
    cd frontend && bun run check

srv-lint:
    cd frontend && bun run lint

srv-test:
    cd frontend && bun test tests

srv-build:
    cd frontend && bun run build

srv-dev:
    cd frontend && bun run dev

srv-start:
    cd frontend && bun run start

# --- Lean Backend (backend/) ---

backend-gen-roots:
    python3 backend/check-modules.py --write

backend-lake-build-all:
    cd backend && lake build Common AiResponseParser AiResponseParserSpec Server ServerSpec GenerateGoogleAiFunctions.Main RawExecute.Main ai-response-parser-spec generate-google-ai-functions raw-execute server server-spec

backend-test:
    cd backend && ./.lake/build/bin/ai-response-parser-spec
    cd backend && ./.lake/build/bin/server-spec

backend-check:
    python3 backend/check-modules.py
    just backend-lake-build-all
    just backend-test
