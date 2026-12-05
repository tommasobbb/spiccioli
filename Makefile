# One entry point for the common tasks. Run `make help` to list them.

BACKEND := backend
CORE    := apple/Packages/SpiccioliCore
APPLE   := apple
API_PKG := apple/Packages/SpiccioliAPI
STORE   := apple/Packages/SpiccioliStore
# Hand-written Swift only: generated code is not linted or formatted.
SWIFT_SOURCES = $(APPLE)/App $(CORE) $(STORE)/Package.swift $(STORE)/Sources $(STORE)/Tests \
	$(API_PKG)/Package.swift $(API_PKG)/Tests \
	$(shell find $(API_PKG)/Sources -name '*.swift' -not -path '*/Generated/*')

.PHONY: help db db-down api api-https sync-due rates token migrate openapi generate-client test test-backend test-core test-store test-api lint lint-swift fmt app app-ios app-mac icon bank-icons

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

rates: ## Download the ECB exchange rates published since the last run (sync-due does it too)
	cd $(BACKEND) && uv run spiccioli rates

token: ## Make an access token for a device: make token DEVICE=iPhone (paste it into the app)
	cd $(BACKEND) && uv run spiccioli token create "$(or $(DEVICE),iPhone)"

migrate: ## Apply database migrations
	cd $(BACKEND) && uv run alembic upgrade head

openapi: ## Export the API contract and regenerate the Swift client from it
	cd $(BACKEND) && uv run spiccioli openapi ../$(API_PKG)/openapi/openapi.json
	$(MAKE) generate-client

generate-client: ## Regenerate the Swift client from the committed spec
	swift run --quiet --package-path $(APPLE)/Tools swift-openapi-generator generate \
		$(API_PKG)/openapi/openapi.json --config $(API_PKG)/openapi/openapi-generator-config.yaml \
		--output-directory $(API_PKG)/Sources/SpiccioliAPI/Generated

test: test-backend test-core test-store test-api ## Run all tests

test-backend: ## Backend tests (needs `make db`)
	cd $(BACKEND) && uv run pytest

test-core: ## SpiccioliCore tests
	swift test --package-path $(CORE)

test-store: ## SpiccioliStore tests (SQLite in memory, no simulator)
	swift test --package-path $(STORE)

test-api: ## SpiccioliAPI tests (canned server answers, no server needed)
	swift test --package-path $(API_PKG)

lint: ## Lint and type-check everything
	cd $(BACKEND) && uv run ruff check . && uv run ruff format --check . && uv run mypy && uv run lint-imports
	$(MAKE) lint-swift

lint-swift: ## Lint the hand-written Swift
	xcrun swift-format lint --strict -r $(SWIFT_SOURCES)

fmt: ## Format everything
	cd $(BACKEND) && uv run ruff format . && uv run ruff check --fix .
	xcrun swift-format format -i -r $(SWIFT_SOURCES)

app: app-ios app-mac ## Generate the Xcode project and build the app for iOS and macOS

app-ios: ## Build the app for the iOS simulator
	cd $(APPLE) && xcodegen generate --quiet
	xcodebuild -project $(APPLE)/Spiccioli.xcodeproj -scheme Spiccioli \
		-destination 'generic/platform=iOS Simulator' -quiet build

icon: ## Redraw the app icon PNGs from apple/Design/AppIcon (macOS, needs Node)
	$(APPLE)/Design/AppIcon/render.sh

bank-icons: ## Download the banks' app icons into the app's assets (apple/Tools/fetch_bank_icons.py)
	python3 -I $(APPLE)/Tools/fetch_bank_icons.py

app-mac: ## Build the app for macOS
	cd $(APPLE) && xcodegen generate --quiet
	xcodebuild -project $(APPLE)/Spiccioli.xcodeproj -scheme Spiccioli \
		-destination 'generic/platform=macOS' -quiet build
