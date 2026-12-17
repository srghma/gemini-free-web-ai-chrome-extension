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

build: backend-generate-ts ext-build srv-build backend-lake-build-all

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
    cd backend && lake build generate-ts && lake exe generate-ts ../shared

backend-exe-server:
    cd backend && ./.lake/build/bin/server --port 5173 --static-dir ../frontend/build

backend-lake-build-all:
    cd backend && lake build Common AiResponseParser AiResponseParserSpec Server ServerSpec RawExecute.Main TsJsonCodecExtra ApiTypes GenerateTs.Main GenerateGoogleAiFunctions ai-response-parser-spec raw-execute generate-ts generate-google-ai-functions server server-spec

backend-test:
    cd backend && ./.lake/build/bin/ai-response-parser-spec
    cd backend && ./.lake/build/bin/server-spec

backend-check:
    python3 backend/check-modules.py
    just backend-lake-build-all
    just backend-test
