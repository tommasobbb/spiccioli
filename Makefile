# One entry point for the common tasks. Run `make help` to list them.

BACKEND := backend
CORE    := apple/Packages/SpiccioliCore
APPLE   := apple

.PHONY: help db db-down api api-https sync-due migrate test test-backend test-core lint fmt app app-ios app-mac

help: ## List available targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-14s %s\n", $$1, $$2}'

db: ## Start local Postgres (Docker)
	docker compose up -d --wait db

db-down: ## Stop local Postgres (data is kept in the volume)
	docker compose down

api: ## Run the API with auto-reload on http://localhost:8000
	cd $(BACKEND) && uv run fastapi dev src/spiccioli/main.py

api-https: .certs/localhost.pem ## Run the API on https://localhost:8000 (the bank redirect needs https)
	cd $(BACKEND) && uv run uvicorn spiccioli.main:app --reload --port 8000 \
		--ssl-keyfile ../.certs/localhost-key.pem --ssl-certfile ../.certs/localhost.pem

.certs/localhost.pem:
	mkdir -p .certs
	openssl req -x509 -newkey rsa:2048 -nodes -days 825 -subj "/CN=localhost" \
		-addext "subjectAltName=DNS:localhost,IP:127.0.0.1" \
		-keyout .certs/localhost-key.pem -out .certs/localhost.pem 2>/dev/null

sync-due: ## Run the background bank sync once (normally run by a scheduler)
	cd $(BACKEND) && uv run spiccioli sync-due

migrate: ## Apply database migrations
	cd $(BACKEND) && uv run alembic upgrade head

test: test-backend test-core ## Run all tests

test-backend: ## Backend tests (needs `make db`)
	cd $(BACKEND) && uv run pytest

test-core: ## SpiccioliCore tests
	swift test --package-path $(CORE)

lint: ## Lint and type-check everything
	cd $(BACKEND) && uv run ruff check . && uv run ruff format --check . && uv run mypy && uv run lint-imports
	xcrun swift-format lint --strict -r $(APPLE)/App $(CORE)

fmt: ## Format everything
	cd $(BACKEND) && uv run ruff format . && uv run ruff check --fix .
	xcrun swift-format format -i -r $(APPLE)/App $(CORE)

app: app-ios app-mac ## Generate the Xcode project and build the app for iOS and macOS

app-ios: ## Build the app for the iOS simulator
	cd $(APPLE) && xcodegen generate --quiet
	xcodebuild -project $(APPLE)/Spiccioli.xcodeproj -scheme Spiccioli \
		-destination 'generic/platform=iOS Simulator' -quiet build

app-mac: ## Build the app for macOS
	cd $(APPLE) && xcodegen generate --quiet
	xcodebuild -project $(APPLE)/Spiccioli.xcodeproj -scheme Spiccioli \
		-destination 'generic/platform=macOS' -quiet build
