ifeq ($(origin SKAFFOLD_TEST_TARGETS_MK), undefined)
SKAFFOLD_TEST_TARGETS_MK := 1

SKAFFOLD_HADOLINT_REPORT_DIR ?= $(RUN_DIR)/target/test/skaffold/hadolint
SKAFFOLD_TRIVY_REPORT_DIR ?= $(RUN_DIR)/target/test/skaffold/trivy

$(eval $(call fn_audit_allure,skaffold,bats,Bats,$$(SKAFFOLD_BATS_ALLURE_REPORT_DIR)))
$(eval $(call fn_audit_checks,skaffold,$$(SKAFFOLD_HADOLINT_REPORT_DIR),$$(SKAFFOLD_TRIVY_REPORT_DIR)))

.PHONY: test-skaffold-all
test-skaffold-all: ## Run skaffold reports, Dockerfile lint and image scan
	+@$(MAKE) --no-print-directory -k test-skaffold-report test-skaffold-lint test-skaffold-scan

.PHONY: test-skaffold-bats
test-skaffold-bats: ## Run skaffold Bats tests and produce Allure results
	$(call fn_module_bats,skaffold,$(SKAFFOLD_BATS_IMAGE),$(SKAFFOLD_BATS_ALLURE_REPORT_DIR))

.PHONY: test-skaffold-report
test-skaffold-report: ## Run skaffold Bats tests and generate Allure reports
	$(call fn_module_bats_report,skaffold,$(SKAFFOLD_BATS_ALLURE_REPORT_DIR))

.PHONY: test-skaffold-e2e
test-skaffold-e2e: cluster-registry-status ## Explicitly build, push and deploy a disposable HTTP app on the configured cluster
	+@$(MAKE) --no-print-directory skaffold-image util-yq-image-ensure
	@bash "$(SKAFFOLD_E2E_SCRIPT)" "$(RUN_DIR)" "$(SKAFFOLD_IMAGE)" "$(YQ_IMAGE)" \
		"$(SKAFFOLD_E2E_TIMEOUT)" "$(SKAFFOLD_E2E_REPORT_DIR)"

.PHONY: test-skaffold-clean
test-skaffold-clean: ## Remove default skaffold test reports
	$(call fn_module_test_clean,skaffold)

.PHONY: test-skaffold-lint
test-skaffold-lint: test-hadolint-image test-trivy-image ## Lint the Skaffold runtime and HTTP fixture Dockerfiles
	@test -n "$(strip $(SKAFFOLD_HADOLINT_REPORT_DIR))" && test "$(abspath $(SKAFFOLD_HADOLINT_REPORT_DIR))" != / || \
		{ echo "Invalid skaffold Hadolint report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(SKAFFOLD_HADOLINT_REPORT_DIR))" "$(TRIVY_CACHE_DIR)"
	@overall_status=0; \
	$(call fn_module_image_lint,$(SKAFFOLD_DOCKERFILE),skaffold-runtime,$(abspath $(SKAFFOLD_HADOLINT_REPORT_DIR)),src/main/modules/skaffold/docker/Dockerfile.skaffold) \
	$(call fn_module_image_lint,$(SKAFFOLD_E2E_FIXTURE_DIR)/Dockerfile,skaffold-e2e-app,$(abspath $(SKAFFOLD_HADOLINT_REPORT_DIR)),src/test/modules/skaffold/fixtures/http-app/Dockerfile) \
	exit $$overall_status

.PHONY: test-skaffold-scan
test-skaffold-scan: test-trivy-image $(TRIVY_DB_DEPS) ## Scan the Skaffold image
	@test -n "$(strip $(SKAFFOLD_TRIVY_REPORT_DIR))" && test "$(abspath $(SKAFFOLD_TRIVY_REPORT_DIR))" != / || \
		{ echo "Invalid skaffold Trivy report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(SKAFFOLD_TRIVY_REPORT_DIR))"
	+@if [ -n "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		echo "Would build and scan the Skaffold image"; exit 0; \
	fi; \
	set -eu; \
	$(call fn_module_image_clear_reports,skaffold-runtime,$(abspath $(SKAFFOLD_TRIVY_REPORT_DIR))) \
	$(MAKE) --no-print-directory skaffold-image; \
	image_archive=$$(mktemp "$(abspath $(SKAFFOLD_TRIVY_REPORT_DIR))/.image.XXXXXX"); \
	trap 'rm -f -- "$$image_archive"' EXIT; overall_status=0; \
	$(call fn_module_image_scan,$(SKAFFOLD_IMAGE),skaffold-runtime,$(abspath $(SKAFFOLD_TRIVY_REPORT_DIR))) \
	exit $$overall_status

endif
