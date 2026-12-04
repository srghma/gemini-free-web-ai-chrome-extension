set shell := ["bash", "-euo", "pipefail", "-c"]

default:
    @just --list

# Install / sync Python and Extension dependencies
setup:
    uv sync --extra test
    cd extension && bun install --frozen-lockfile

# Run all checks, linters, tests, and builds
all: py-lint py-fmt-check py-test ext-lint ext-test ext-build

# Format both Python and Extension sources
fmt:
    uvx ruff format src tests server.py
    uvx ruff check --fix src tests server.py
    cd extension && bun run check

# --- Python (gemini_bridge) ---

py-lint:
    uvx ruff check src tests server.py

py-fmt-check:
    uvx ruff format --check src tests server.py

py-test:
    uv run --extra test pytest

# --- Chrome Extension (extension/) ---

ext-lint:
    cd extension && bunx biome check src vite.config.ts

ext-test:
    bun test

ext-build:
    cd extension && bun run build
