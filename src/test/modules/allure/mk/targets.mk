ifeq ($(origin ALLURE_TEST_TARGETS_MK), undefined)
ALLURE_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_checks,allure,$$(ALLURE_CHECK_REPORT_DIR)/hadolint,$$(ALLURE_CHECK_REPORT_DIR)/trivy))

.PHONY: test-allure-all
test-allure-all: ## Lint and scan the shared Allure images
	+@$(MAKE) --no-print-directory -k test-allure-lint test-allure-scan

.PHONY: test-allure-clean
test-allure-clean: ## Remove default Allure test reports
	$(call fn_module_test_clean,allure)

.PHONY: test-allure-build2
test-allure-build2:
	docker build --tag "$(ALLURE2_IMAGE)" --file "$(ALLURE_DOCKER_DIR)/Dockerfile.allure2" "$(ALLURE_DOCKER_DIR)"
.PHONY: test-allure-build3
test-allure-build3:
	docker build --build-arg "ALLURE_VERSION=$(ALLURE3_VERSION)" --build-arg "NPM_VERSION=$(ALLURE3_NPM_VERSION)" \
		--tag "$(ALLURE3_IMAGE)" --file "$(ALLURE_DOCKER_DIR)/Dockerfile.allure3" "$(ALLURE_DOCKER_DIR)"

.PHONY: test-allure-lint
test-allure-lint: test-hadolint-image test-trivy-image ## Lint the shared Allure Dockerfiles
	@test -n "$(strip $(ALLURE_CHECK_REPORT_DIR))" && test "$(abspath $(ALLURE_CHECK_REPORT_DIR))" != / || \
		{ echo "Invalid Allure report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(ALLURE_CHECK_REPORT_DIR))/hadolint" "$(TRIVY_CACHE_DIR)"
	@overall_status=0; \
	$(call fn_module_image_lint,$(ALLURE_DOCKER_DIR)/Dockerfile.allure2,tool-allure2,$(abspath $(ALLURE_CHECK_REPORT_DIR))/hadolint,src/test/modules/allure/docker/Dockerfile.allure2) \
	$(call fn_module_image_lint,$(ALLURE_DOCKER_DIR)/Dockerfile.allure3,tool-allure3,$(abspath $(ALLURE_CHECK_REPORT_DIR))/hadolint,src/test/modules/allure/docker/Dockerfile.allure3) \
	exit $$overall_status

.PHONY: test-allure-scan
test-allure-scan: test-trivy-image $(TRIVY_DB_DEPS) ## Scan the shared Allure images
	@test -n "$(strip $(ALLURE_CHECK_REPORT_DIR))" && test "$(abspath $(ALLURE_CHECK_REPORT_DIR))" != / || \
		{ echo "Invalid Allure report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(ALLURE_CHECK_REPORT_DIR))/trivy"
	+@if [ -n "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		echo "Would build and scan the Allure images"; exit 0; \
	fi; \
	set -eu; \
	$(call fn_module_image_clear_reports,tool-allure2,$(abspath $(ALLURE_CHECK_REPORT_DIR))/trivy) \
	$(call fn_module_image_clear_reports,tool-allure3,$(abspath $(ALLURE_CHECK_REPORT_DIR))/trivy) \
	$(MAKE) --no-print-directory test-allure-build2 test-allure-build3; \
	image_archive=$$(mktemp "$(abspath $(ALLURE_CHECK_REPORT_DIR))/trivy/.image.XXXXXX"); \
	trap 'rm -f -- "$$image_archive"' EXIT; overall_status=0; \
	$(call fn_module_image_scan,$(ALLURE2_IMAGE),tool-allure2,$(abspath $(ALLURE_CHECK_REPORT_DIR))/trivy) \
	$(call fn_module_image_scan,$(ALLURE3_IMAGE),tool-allure3,$(abspath $(ALLURE_CHECK_REPORT_DIR))/trivy) \
	exit $$overall_status

.PHONY: test-allure-report
test-allure-report: test-allure-report2 test-allure-report3 ## Generate Allure 2 and 3 reports

.PHONY: test-allure-report2
test-allure-report2: ## Generate an Allure 2 report from ALLURE_REPORT_DIR
	$(call ALLURE_RENDER,$(ALLURE2_IMAGE),2,,)

.PHONY: test-allure-report3
test-allure-report3: ## Generate an Allure 3 report from ALLURE_REPORT_DIR
	$(call ALLURE_RENDER,$(ALLURE3_IMAGE),3,--build-arg "ALLURE_VERSION=$(ALLURE3_VERSION)" --build-arg "NPM_VERSION=$(ALLURE3_NPM_VERSION)",--env "ALLURE_APPEND_HISTORY=$(ALLURE3_APPEND_HISTORY)")

endif
