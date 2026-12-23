ifeq ($(origin HADOLINT_TEST_TARGETS_MK), undefined)
HADOLINT_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_checks,hadolint,$$(HADOLINT_CHECK_REPORT_DIR)/hadolint,$$(HADOLINT_CHECK_REPORT_DIR)/trivy))

.PHONY: test-hadolint-all
test-hadolint-all: ## Lint and scan the shared Hadolint image
	+@$(MAKE) --no-print-directory -k test-hadolint-lint test-hadolint-scan

.PHONY: test-hadolint-clean
test-hadolint-clean: ## Remove default Hadolint test reports
	$(call fn_module_test_clean,hadolint)

.PHONY: test-hadolint-build
test-hadolint-build: ## Build the shared Hadolint test image
	$(DOCKER_CLI) build --pull \
		--build-arg "HADOLINT_VERSION=$(HADOLINT_VERSION)" \
		--build-arg "HADOLINT_SHA256=$(HADOLINT_SHA256)" \
		--tag "$(HADOLINT_IMAGE)" \
		--file "$(HADOLINT_DOCKERFILE)" \
		"$(HADOLINT_DOCKER_CONTEXT)"

.PHONY: test-hadolint-image
test-hadolint-image: ## Build the shared Hadolint image if it is missing
	@if ! $(DOCKER_CLI) image inspect "$(HADOLINT_IMAGE)" >/dev/null 2>&1; then \
		$(MAKE) --no-print-directory test-hadolint-build || exit $$?; \
	fi

test-hadolint-lint: CHECK_DIR = $(HADOLINT_CHECK_REPORT_DIR)/hadolint
test-hadolint-lint: CHECK_BASE = $(HADOLINT_CHECK_REPORT_DIR)
test-hadolint-lint: CHECK_DOCKERFILE = $(HADOLINT_DOCKERFILE)
test-hadolint-lint: CHECK_PREFIX = tool-hadolint
.PHONY: test-hadolint-lint
test-hadolint-lint: test-hadolint-image test-trivy-image ## Lint the shared Hadolint Dockerfile
	@test -n "$(strip $(CHECK_BASE))" && test "$(abspath $(CHECK_BASE))" != / || \
		{ echo "Invalid tool Hadolint report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(CHECK_DIR))" "$(TRIVY_CACHE_DIR)"
	@overall_status=0; \
	$(call fn_module_image_lint,$(CHECK_DOCKERFILE),$(CHECK_PREFIX),$(abspath $(CHECK_DIR)),$(CHECK_DOCKERFILE)) \
	exit $$overall_status

test-hadolint-scan: CHECK_DIR = $(HADOLINT_CHECK_REPORT_DIR)/trivy
test-hadolint-scan: CHECK_BASE = $(HADOLINT_CHECK_REPORT_DIR)
test-hadolint-scan: CHECK_IMAGE = $(HADOLINT_IMAGE)
test-hadolint-scan: CHECK_PREFIX = tool-hadolint
.PHONY: test-hadolint-scan
test-hadolint-scan: test-hadolint-image test-trivy-image $(TRIVY_DB_DEPS) ## Scan the shared Hadolint image
	@test -n "$(strip $(CHECK_BASE))" && test "$(abspath $(CHECK_BASE))" != / || \
		{ echo "Invalid tool Trivy report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(CHECK_DIR))"
	@set -eu; \
	image_archive=$$(mktemp "$(abspath $(CHECK_DIR))/.image.XXXXXX"); \
	trap 'rm -f -- "$$image_archive"' EXIT; overall_status=0; \
	$(call fn_module_image_scan,$(CHECK_IMAGE),$(CHECK_PREFIX),$(abspath $(CHECK_DIR))) \
	exit $$overall_status

endif
