ifeq ($(origin TRIVY_TEST_TARGETS_MK), undefined)
TRIVY_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_checks,trivy,$$(TRIVY_CHECK_REPORT_DIR)/hadolint,$$(TRIVY_CHECK_REPORT_DIR)/trivy))

.PHONY: test-trivy-all
test-trivy-all: ## Lint and scan the shared Trivy image
	+@$(MAKE) --no-print-directory -k test-trivy-lint test-trivy-scan

.PHONY: test-trivy-clean
test-trivy-clean: ## Remove default Trivy test reports
	$(call fn_module_test_clean,trivy)

.PHONY: test-trivy-build
test-trivy-build: ## Build the shared Trivy test image
	$(DOCKER_CLI) build --pull \
		--build-arg "TRIVY_VERSION=$(TRIVY_VERSION)" \
		--build-arg "TRIVY_SHA256=$(TRIVY_SHA256)" \
		--tag "$(TRIVY_IMAGE)" \
		--file "$(TRIVY_DOCKERFILE)" \
		"$(TRIVY_DOCKER_CONTEXT)"

.PHONY: test-trivy-image
test-trivy-image: ## Build the shared Trivy image if it is missing
	@if ! $(DOCKER_CLI) image inspect "$(TRIVY_IMAGE)" >/dev/null 2>&1; then \
		$(MAKE) --no-print-directory test-trivy-build || exit $$?; \
	fi

.PHONY: test-trivy-db
test-trivy-db: test-trivy-image ## Download or refresh the Trivy vulnerability database
	@$(call log_start,"Updating Trivy database...")
	@mkdir -p "$(TRIVY_CACHE_DIR)"
	@$(DOCKER_CLI) run --rm $(TRIVY_RUN_OPTIONS) \
		-e TRIVY_CACHE_DIR=/cache \
		-v "$(TRIVY_CACHE_DIR)":/cache \
		--entrypoint sh "$(TRIVY_IMAGE)" -c 'trivy image --download-db-only'
	@$(call log_success,"Trivy database is up to date")

test-trivy-lint: CHECK_DIR = $(TRIVY_CHECK_REPORT_DIR)/hadolint
test-trivy-lint: CHECK_BASE = $(TRIVY_CHECK_REPORT_DIR)
test-trivy-lint: CHECK_DOCKERFILE = $(TRIVY_DOCKERFILE)
test-trivy-lint: CHECK_PREFIX = tool-trivy
.PHONY: test-trivy-lint
test-trivy-lint: test-hadolint-image test-trivy-image ## Lint the shared Trivy Dockerfile
	@test -n "$(strip $(CHECK_BASE))" && test "$(abspath $(CHECK_BASE))" != / || \
		{ echo "Invalid tool Hadolint report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(CHECK_DIR))" "$(TRIVY_CACHE_DIR)"
	@overall_status=0; \
	$(call fn_module_image_lint,$(CHECK_DOCKERFILE),$(CHECK_PREFIX),$(abspath $(CHECK_DIR)),$(CHECK_DOCKERFILE)) \
	exit $$overall_status

test-trivy-scan: CHECK_DIR = $(TRIVY_CHECK_REPORT_DIR)/trivy
test-trivy-scan: CHECK_BASE = $(TRIVY_CHECK_REPORT_DIR)
test-trivy-scan: CHECK_IMAGE = $(TRIVY_IMAGE)
test-trivy-scan: CHECK_PREFIX = tool-trivy
.PHONY: test-trivy-scan
test-trivy-scan: test-trivy-image $(TRIVY_DB_DEPS) ## Scan the shared Trivy image
	@test -n "$(strip $(CHECK_BASE))" && test "$(abspath $(CHECK_BASE))" != / || \
		{ echo "Invalid tool Trivy report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(CHECK_DIR))"
	@set -eu; \
	image_archive=$$(mktemp "$(abspath $(CHECK_DIR))/.image.XXXXXX"); \
	trap 'rm -f -- "$$image_archive"' EXIT; overall_status=0; \
	$(call fn_module_image_scan,$(CHECK_IMAGE),$(CHECK_PREFIX),$(abspath $(CHECK_DIR))) \
	exit $$overall_status

endif
