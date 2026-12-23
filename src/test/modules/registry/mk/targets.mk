ifeq ($(origin REGISTRY_TEST_TARGETS_MK), undefined)
REGISTRY_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_allure,registry,bats,Bats,$$(REGISTRY_BATS_ALLURE_REPORT_DIR)))
$(eval $(call fn_audit_checks,registry,$$(REGISTRY_HADOLINT_REPORT_DIR),$$(REGISTRY_TRIVY_REPORT_DIR)))

.PHONY: test-registry-all test-registry-bats test-registry-report test-registry-clean test-registry-lint test-registry-scan
test-registry-all: ## Run registry reports, Dockerfile lint and image scans
	+@$(MAKE) --no-print-directory -k test-registry-report test-registry-lint test-registry-scan

test-registry-bats: ## Run registry Bats tests and produce Allure results
	$(call fn_module_bats,registry,$(REGISTRY_BATS_IMAGE),$(REGISTRY_BATS_ALLURE_REPORT_DIR))

test-registry-report: ## Run registry Bats tests and generate Allure reports
	$(call fn_module_bats_report,registry,$(REGISTRY_BATS_ALLURE_REPORT_DIR))

test-registry-clean: ## Remove default registry test reports
	$(call fn_module_test_clean,registry)

test-registry-lint: test-hadolint-image test-trivy-image ## Lint registry and UI Dockerfiles
	@test -n "$(strip $(REGISTRY_HADOLINT_REPORT_DIR))" && test "$(abspath $(REGISTRY_HADOLINT_REPORT_DIR))" != / || \
		{ echo "Invalid registry Hadolint report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(REGISTRY_HADOLINT_REPORT_DIR))" "$(TRIVY_CACHE_DIR)"
	@overall_status=0; \
	$(call fn_module_image_lint,$(REGISTRY_DOCKERFILE),registry,$(abspath $(REGISTRY_HADOLINT_REPORT_DIR)),src/main/modules/registry/docker/Dockerfile.registry) \
	$(call fn_module_image_lint,$(REGISTRY_UI_DOCKERFILE),registry-ui,$(abspath $(REGISTRY_HADOLINT_REPORT_DIR)),src/main/modules/registry/docker/Dockerfile.registry-ui) \
	exit $$overall_status

test-registry-scan: test-trivy-image $(TRIVY_DB_DEPS) ## Scan registry and UI runtime images
	@test -n "$(strip $(REGISTRY_TRIVY_REPORT_DIR))" && test "$(abspath $(REGISTRY_TRIVY_REPORT_DIR))" != / || \
		{ echo "Invalid registry Trivy report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(REGISTRY_TRIVY_REPORT_DIR))"
	+@if [ -n "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		echo "Would build and scan registry images"; exit 0; \
	fi; \
	set -eu; \
	$(call fn_module_image_clear_reports,registry,$(abspath $(REGISTRY_TRIVY_REPORT_DIR))) \
	$(call fn_module_image_clear_reports,registry-ui,$(abspath $(REGISTRY_TRIVY_REPORT_DIR))) \
	$(MAKE) --no-print-directory registry-build; \
	image_archive=$$(mktemp "$(abspath $(REGISTRY_TRIVY_REPORT_DIR))/.image.XXXXXX"); \
	trap 'rm -f -- "$$image_archive"' EXIT; overall_status=0; \
	$(call fn_module_image_scan,$(REGISTRY_IMAGE),registry,$(abspath $(REGISTRY_TRIVY_REPORT_DIR))) \
	$(call fn_module_image_scan,$(REGISTRY_UI_IMAGE),registry-ui,$(abspath $(REGISTRY_TRIVY_REPORT_DIR))) \
	exit $$overall_status

endif
