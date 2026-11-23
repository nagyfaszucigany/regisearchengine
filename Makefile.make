SHELL := /bin/bash
.DEFAULT_GOAL := help

.PHONY: help
help:
	@echo "Targets:"
	@echo "  build          Build all components"
	@echo "  test           Run unit + integration + perf + stress suites"
	@echo "  dev            Run gateway + local Modal dev server"
	@echo "  monitoring     Start KDB tick + helper exporters"
	@echo "  deploy         Deploy Modal + gateway + crawler"
	@echo ""
	@echo "Usage:"
	@echo "  make build"
	@echo "  make test"
	@echo "  make dev"

.PHONY: build
build:
	@./scripts/build_all.sh

.PHONY: test
test:
	@./scripts/run_tests.sh

.PHONY: dev
dev:
	@./scripts/deploy_gateway.sh --dev

.PHONY: monitoring
monitoring:
	@./scripts/start_monitoring.sh

.PHONY: deploy
deploy:
	@./scripts/deploy_modal.sh
	@./scripts/deploy_gateway.sh
	@./scripts/deploy_crawler.sh
