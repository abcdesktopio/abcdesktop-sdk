$(eval $(call fn_audit_checks,bats,$$(BATS_HADOLINT_REPORT_DIR),$$(BATS_TRIVY_REPORT_DIR)))

.PHONY: test-bats-build
test-bats-build: ## Build the shared Bats test image
	$(call fn_bats_image_build,$(BATS_TEST_IMAGE))

.PHONY: test-bats-lint
test-bats-lint: test-hadolint-image test-trivy-image ## Lint the shared Bats Dockerfile
	@test -n "$(strip $(BATS_TEST_REPORTS_DIR))" && test "$(abspath $(BATS_TEST_REPORTS_DIR))" != / && \
		test -n "$(strip $(BATS_HADOLINT_REPORT_DIR))" && test "$(abspath $(BATS_HADOLINT_REPORT_DIR))" != / || \
		{ echo "Invalid Bats Hadolint report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(BATS_HADOLINT_REPORT_DIR))" "$(TRIVY_CACHE_DIR)"
	@overall_status=0; \
	$(call fn_module_image_lint,$(BATS_TEST_DOCKERFILE),bats-runtime,$(abspath $(BATS_HADOLINT_REPORT_DIR)),src/test/modules/bats/docker/Dockerfile.bats) \
	exit $$overall_status

.PHONY: test-bats-scan
test-bats-scan: test-trivy-image $(TRIVY_DB_DEPS) ## Scan the shared Bats test image
	@test -n "$(strip $(BATS_TEST_REPORTS_DIR))" && test "$(abspath $(BATS_TEST_REPORTS_DIR))" != / && \
		test -n "$(strip $(BATS_TRIVY_REPORT_DIR))" && test "$(abspath $(BATS_TRIVY_REPORT_DIR))" != / || \
		{ echo "Invalid Bats Trivy report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(BATS_TRIVY_REPORT_DIR))"
	+@if [ -n "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		echo "Would build and scan the Bats image"; exit 0; \
	fi; \
	set -eu; \
	$(call fn_module_image_clear_reports,bats-runtime,$(abspath $(BATS_TRIVY_REPORT_DIR))) \
	$(MAKE) --no-print-directory test-bats-build; \
	image_archive=$$(mktemp "$(abspath $(BATS_TRIVY_REPORT_DIR))/.image.XXXXXX"); \
	trap 'rm -f -- "$$image_archive"' EXIT; overall_status=0; \
	$(call fn_module_image_scan,$(BATS_TEST_IMAGE),bats-runtime,$(abspath $(BATS_TRIVY_REPORT_DIR))) \
	exit $$overall_status

.PHONY: test-bats-all
test-bats-all: ## Run shared Bats Dockerfile lint and image scan
	+@$(MAKE) --no-print-directory -k test-bats-lint test-bats-scan

.PHONY: test-bats-clean
test-bats-clean: ## Remove default shared Bats image check reports
	$(call fn_module_test_clean,bats)
