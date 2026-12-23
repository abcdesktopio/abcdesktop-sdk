ifeq ($(origin K6_TEST_TARGETS_MK), undefined)
K6_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_allure,k6,tests,Tests,$$(K6_TEST_REPORTS_DIR)))
$(eval $(call fn_audit_checks,k6,$$(K6_HADOLINT_REPORT_DIR),$$(K6_TRIVY_REPORT_DIR)))

.PHONY: test-k6-all
test-k6-all: ## Run k6 reports, Dockerfile lint and image scans
	+@$(MAKE) --no-print-directory -k test-k6-report test-k6-lint test-k6-scan

.PHONY: test-k6-lint
test-k6-lint: test-hadolint-image test-trivy-image ## Lint the k6 runtime and test Dockerfiles
	@test -n "$(strip $(K6_HADOLINT_REPORT_DIR))" && test "$(abspath $(K6_HADOLINT_REPORT_DIR))" != / || \
		{ echo "Invalid k6 Hadolint report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(K6_HADOLINT_REPORT_DIR))" "$(TRIVY_CACHE_DIR)"
	@overall_status=0; \
	$(call fn_module_image_lint,$(K6_DOCKERFILE),k6-runtime,$(abspath $(K6_HADOLINT_REPORT_DIR)),src/main/modules/k6/docker/Dockerfile) \
	$(call fn_module_image_lint,$(K6_TEST_DOCKERFILE),k6-test,$(abspath $(K6_HADOLINT_REPORT_DIR)),src/test/modules/k6/docker/Dockerfile) \
	exit $$overall_status

.PHONY: test-k6-scan
test-k6-scan: test-trivy-image $(TRIVY_DB_DEPS) ## Scan k6 runtime and test images
	@test -n "$(strip $(K6_TRIVY_REPORT_DIR))" && test "$(abspath $(K6_TRIVY_REPORT_DIR))" != / || \
		{ echo "Invalid k6 Trivy report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(K6_TRIVY_REPORT_DIR))"
	+@if [ -n "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		echo "Would build and scan the k6 images"; exit 0; \
	fi; \
	set -eu; \
	$(call fn_module_image_clear_reports,k6-runtime,$(abspath $(K6_TRIVY_REPORT_DIR))) \
	$(call fn_module_image_clear_reports,k6-test,$(abspath $(K6_TRIVY_REPORT_DIR))) \
	$(MAKE) --no-print-directory test-k6-build; \
	image_archive=$$(mktemp "$(abspath $(K6_TRIVY_REPORT_DIR))/.image.XXXXXX"); \
	trap 'rm -f -- "$$image_archive"' EXIT; overall_status=0; \
	$(call fn_module_image_scan,$(K6_IMAGE),k6-runtime,$(abspath $(K6_TRIVY_REPORT_DIR))) \
	$(call fn_module_image_scan,$(K6_TEST_IMAGE),k6-test,$(abspath $(K6_TRIVY_REPORT_DIR))) \
	exit $$overall_status

.PHONY: test-k6-build
test-k6-build: k6-build ## Build the k6 regression test image
	docker build \
		--build-arg "K6_IMAGE=$(K6_IMAGE)" \
		--tag "$(K6_TEST_IMAGE)" \
		--file "$(K6_TEST_DOCKERFILE)" \
		"$(K6_TEST_DOCKER_CONTEXT)"

.PHONY: test-k6-unit
test-k6-unit: K6_TEST_SUITE = unit
test-k6-unit: test-k6-build ## Run mocked JavaScript tests in Docker
	$(K6_TEST_RUN) \
		node \
		--experimental-vm-modules \
		$(K6_TEST_NODE_REPORTER) \
		--test 'src/test/modules/k6/test-unit/node/**/*.test.mjs'

.PHONY: test-k6-integration
test-k6-integration: K6_TEST_SUITE = integration
test-k6-integration: test-k6-build ## Run real k6 tests against a local fake API
	$(K6_TEST_RUN) \
		node \
		$(K6_TEST_NODE_REPORTER) \
		--test 'src/test/modules/k6/test-integration/node/**/*.test.mjs'

.PHONY: test-k6-browser
test-k6-browser: k6-browser-build ## Run the isolated Chromium and noVNC integration test
	K6_BROWSER_TEST_IMAGE="$(K6_BROWSER_IMAGE)" node --test "$(K6_TEST_DIR)/test-browser/browser-vnc.test.mjs"

.PHONY: test-k6-bats
test-k6-bats: K6_TEST_SUITE = orchestration
test-k6-bats: ## Run k6 shell tests in the shared Bats image
	@$(call fn_bats_image_build,$(K6_BATS_IMAGE))
ifneq ($(strip $(K6_TEST_RESULTS_DIR)),)
	$(call fn_bats_run,$(K6_BATS_IMAGE),$(K6_TEST_REPORT_MOUNT),\
		$(call fn_bats_report_command,k6,orchestration,src/test/modules/k6/test-orchestration))
else
	$(call fn_bats_run,$(K6_BATS_IMAGE),,bats src/test/modules/k6/test-orchestration)
endif

.PHONY: test-k6
test-k6: test-accounts test-k6-unit test-k6-integration test-k6-bats ## Run all k6 regression tests

.PHONY: test-k6-report
test-k6-report: ## Run all k6 regression tests and generate Allure 2 and 3 reports
	+@bash "$(K6_TEST_DIR)/scripts/report.sh" "$(abspath $(K6_TEST_REPORTS_DIR))" "$(RUN_DIR)" "$(MAKE)"

.PHONY: test-k6-clean
test-k6-clean: ## Remove k6 test results, reports, history and archives
	@set -eu; \
	for path in "$(RUN_DIR)/target" "$(RUN_DIR)/target/test" "$(RUN_DIR)/target/test/k6" \
		"$(RUN_DIR)/target/test/k6/hadolint" "$(RUN_DIR)/target/test/k6/trivy"; do \
		if [ -L "$$path" ]; then \
			echo "Refusing to clean through symlink: $$path" >&2; exit 1; \
		fi; \
	done
	@bash "$(K6_TEST_DIR)/scripts/clean.sh" "$(abspath $(K6_TEST_REPORTS_DIR))" "$(RUN_DIR)"
	@if [ "$(abspath $(K6_TEST_REPORTS_DIR))" = "$(abspath $(RUN_DIR)/target/test/k6)" ]; then \
		set -eu; \
		rm -rf -- "$(RUN_DIR)/target/test/k6/hadolint" "$(RUN_DIR)/target/test/k6/trivy"; \
	fi

endif
