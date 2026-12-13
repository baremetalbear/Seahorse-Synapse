# Provided wiring. Each target calls a script you write.
SHELL := /usr/bin/env bash

.PHONY: help engine build-dev build up down reset psql migrate test scan api-check api-test api-run worker-run

help:
	@grep -E '^[a-z-]+:' Makefile | cut -d: -f1

engine:
	@./scripts/engine.sh

build-dev:
	@source scripts/engine.sh && $$(detect_engine) build -f container/Containerfile.dev -t seahorse-pg:dev container

build:
	@source scripts/engine.sh && $$(detect_engine) build -f container/Containerfile -t seahorse-pg:pinned container

up:
	@./scripts/up.sh

down:
	@./scripts/down.sh

reset:
	@./scripts/reset.sh

psql:
	@./scripts/psql.sh

migrate:
	@./scripts/migrate.sh

test:
	@./scripts/test.sh

scan:
	@./scripts/scan_image.sh

# Rust Memory API (Phase 2; see docs/00-developer-guide.md and docs/06-learning-guide-rust-api.md)
api-check:
	cd api && cargo check --workspace

api-test:
	cd api && cargo test --workspace

api-run:
	cd api && cargo run -p seahorse-api

worker-run:
	cd api && cargo run -p seahorse-worker
