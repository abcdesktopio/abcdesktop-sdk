ifeq ($(origin ACCOUNTS_TEST_TARGETS_MK), undefined)
ACCOUNTS_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_allure,accounts,pytest,Pytest,$$(ACCOUNTS_ALLURE_REPORT_DIR)))
$(eval $(call fn_audit_allure,accounts,bats,Bats,$$(ACCOUNTS_BATS_ALLURE_REPORT_DIR)))
$(eval $(call fn_audit_group,accounts,coverage,Couverture,$$(ACCOUNTS_TEST_REPORT_DIR)/html,index))
$(eval $(call fn_audit_checks,accounts,$$(ACCOUNTS_HADOLINT_REPORT_DIR),$$(ACCOUNTS_TRIVY_REPORT_DIR)))

.PHONY: test-accounts-all
test-accounts-all: ## Run Accounts tests, reports, Dockerfile lint and image scans
	+@if [ -z "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		$(call log_start,"Running all Accounts checks..."); \
	fi; \
	if $(MAKE) --no-print-directory -k test-accounts-report test-accounts-lint test-accounts-scan; then \
		if [ -z "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
			$(call log_success,"All Accounts checks passed"); \
		fi; \
	else \
		status=$$?; \
		{ $(call log_error,"Accounts checks failed"); } >&2; \
		exit $$status; \
	fi

.PHONY: test-accounts-build
test-accounts-build: accounts-build ## Build the Accounts Python test image
	@$(call log_start,"Building Accounts Python test image $(ACCOUNTS_TEST_IMAGE)..."); \
	if $(DOCKER_CLI) build \
		--build-arg "PYTHON_IMAGE=$(ACCOUNTS_IMAGE)" \
		--tag "$(ACCOUNTS_TEST_IMAGE)" \
		--file "$(ACCOUNTS_TEST_DOCKERFILE)" "$(ACCOUNTS_TEST_DOCKER_CONTEXT)"; then \
		$(call log_success,"Accounts Python test image built: $(ACCOUNTS_TEST_IMAGE)"); \
	else \
		status=$$?; \
		{ $(call log_error,"Failed to build Accounts Python test image $(ACCOUNTS_TEST_IMAGE)"); } >&2; \
		exit $$status; \
	fi

.PHONY: test-accounts
test-accounts: test-accounts-build ## Test account CSV generation with coverage and Allure results
	@mkdir -p "$(ACCOUNTS_TEST_REPORT_DIR)" "$(ACCOUNTS_ALLURE_REPORT_DIR)"
	@$(call log_start,"Running Accounts pytest tests..."); \
	if $(DOCKER_CLI) run --rm --network none \
		--user "$$(id -u):$$(id -g)" \
		--volume "$(RUN_DIR)/src/main/modules/accounts:/workspace/src/main/modules/accounts:ro" \
		--volume "$(RUN_DIR)/src/test/modules/accounts:/workspace/src/test/modules/accounts:ro" \
		--volume "$(abspath $(ACCOUNTS_TEST_REPORT_DIR)):/reports" \
		--volume "$(abspath $(ACCOUNTS_ALLURE_REPORT_DIR)):/allure" \
		--env COVERAGE_FILE=/reports/.coverage \
		"$(ACCOUNTS_TEST_IMAGE)" -m pytest -p no:cacheprovider \
		--cov=/workspace/src/main/modules/accounts \
		--cov-config=/workspace/src/test/modules/accounts/.coveragerc \
		--cov-fail-under=1 \
		--cov-report=term-missing --cov-report=xml:/reports/coverage.xml \
		--cov-report=html:/reports/html \
		--alluredir=/allure/allure-results --clean-alluredir \
		src/test/modules/accounts/test_generate_accounts.py; then \
		$(call log_info,"Coverage reports: $(ACCOUNTS_TEST_REPORT_DIR)"); \
		$(call log_info,"Pytest Allure results: $(ACCOUNTS_ALLURE_REPORT_DIR)/allure-results"); \
		$(call log_success,"Accounts pytest tests passed"); \
	else \
		status=$$?; \
		{ $(call log_error,"Accounts pytest tests failed"); } >&2; \
		exit $$status; \
	fi

.PHONY: test-accounts-bats
test-accounts-bats: ## Test Accounts Make targets and produce Allure results
	@test -n "$(strip $(ACCOUNTS_BATS_ALLURE_REPORT_DIR))" && \
		test "$(abspath $(ACCOUNTS_BATS_ALLURE_REPORT_DIR))" != / || \
		{ $(call log_error,"Invalid Accounts Bats Allure report directory"); exit 1; } >&2
	@mkdir -p "$(ACCOUNTS_BATS_ALLURE_REPORT_DIR)"
	@rm -rf -- "$(abspath $(ACCOUNTS_BATS_ALLURE_REPORT_DIR))/allure-results"
	@$(call log_start,"Building Accounts Bats test image $(ACCOUNTS_BATS_IMAGE)..."); \
	if $(call fn_bats_image_build,$(ACCOUNTS_BATS_IMAGE)); then \
		$(call log_success,"Accounts Bats test image built: $(ACCOUNTS_BATS_IMAGE)"); \
	else \
		status=$$?; \
		{ $(call log_error,"Failed to build Accounts Bats test image $(ACCOUNTS_BATS_IMAGE)"); } >&2; \
		exit $$status; \
	fi
	@mkdir -p "$(ACCOUNTS_BATS_ALLURE_REPORT_DIR)/allure-results"
	@$(call log_start,"Running Accounts Bats tests..."); \
	if $(call fn_bats_run,$(ACCOUNTS_BATS_IMAGE),\
		--volume "$(abspath $(ACCOUNTS_BATS_ALLURE_REPORT_DIR))/allure-results:/results",\
		$(call fn_bats_report_command,accounts,accounts)); then \
		$(call log_info,"Bats Allure results: $(ACCOUNTS_BATS_ALLURE_REPORT_DIR)/allure-results"); \
		$(call log_success,"Accounts Bats tests passed"); \
	else \
		status=$$?; \
		{ $(call log_error,"Accounts Bats tests failed"); } >&2; \
		exit $$status; \
	fi

.PHONY: test-accounts-lint
test-accounts-lint: test-hadolint-image test-trivy-image ## Lint the Accounts runtime and test Dockerfiles
	@mkdir -p "$(ACCOUNTS_HADOLINT_REPORT_DIR)" "$(TRIVY_CACHE_DIR)"
	@overall_status=0; \
	$(call log_start,"Linting accounts Python runtime Dockerfile..."); \
	$(call fn_hadolint_reports,\
		$(ACCOUNTS_TEST_PYTHON_DOCKERFILE),\
		$(ACCOUNTS_HADOLINT_CONFIG_FILE),\
		$(ACCOUNTS_HADOLINT_REPORT_PREFIX),\
		$(ACCOUNTS_HADOLINT_REPORT_DIR),\
		$(ACCOUNTS_HADOLINT_ARTIFACT_NAME),\
		$(ACCOUNTS_HADOLINT_FAILURE_THRESHOLD)); \
	$(call fn_hadolint_report_summary,\
		$(ACCOUNTS_HADOLINT_REPORT_DIR),\
		$(ACCOUNTS_HADOLINT_REPORT_PREFIX)) \
	$(call fn_hadolint_report_result,Accounts runtime Dockerfile Hadolint) \
	if [ $$status -ne 0 ]; then overall_status=1; fi; \
	$(call log_start,"Linting accounts Python test Dockerfile..."); \
	$(call fn_hadolint_reports,\
		$(ACCOUNTS_TEST_DOCKERFILE),\
		$(ACCOUNTS_TEST_HADOLINT_CONFIG_FILE),\
		$(ACCOUNTS_TEST_HADOLINT_REPORT_PREFIX),\
		$(ACCOUNTS_HADOLINT_REPORT_DIR),\
		$(ACCOUNTS_TEST_HADOLINT_ARTIFACT_NAME),\
		$(ACCOUNTS_HADOLINT_FAILURE_THRESHOLD)); \
	$(call fn_hadolint_report_summary,\
		$(ACCOUNTS_HADOLINT_REPORT_DIR),\
		$(ACCOUNTS_TEST_HADOLINT_REPORT_PREFIX)) \
	$(call fn_hadolint_report_result,Accounts test Dockerfile Hadolint) \
	if [ $$status -ne 0 ]; then overall_status=1; fi; \
	exit $$overall_status

.PHONY: test-accounts-scan
test-accounts-scan: test-accounts-build test-trivy-image $(TRIVY_DB_DEPS) ## Scan the Accounts runtime and test images
	@set -eu; \
	mkdir -p "$(RUN_DIR)/target" "$(ACCOUNTS_TRIVY_REPORT_DIR)"; \
	image_archive=$$(mktemp "$(RUN_DIR)/target/accounts-image.XXXXXX"); \
	trap 'rm -f "$$image_archive"' EXIT; \
	overall_status=0; \
	for kind in runtime test; do \
		case "$$kind" in \
			runtime) image="$(ACCOUNTS_IMAGE)"; prefix="$(ACCOUNTS_TRIVY_IMAGE_REPORT_PREFIX)" ;; \
			test) image="$(ACCOUNTS_TEST_IMAGE)"; prefix="$(ACCOUNTS_TEST_TRIVY_IMAGE_REPORT_PREFIX)" ;; \
		esac; \
		if ! $(DOCKER_CLI) image save --output "$$image_archive" "$$image"; then \
			{ $(call log_error,"Could not save Accounts $$kind image: $$image"); } >&2; \
			overall_status=1; continue; \
		fi; \
		$(call log_start,"Scanning accounts Python $$kind image with Trivy..."); \
		if $(call fn_trivy_scan,\
			-v "$$image_archive":/image/image.tar:ro,\
			image-archive,\
			/image/image.tar,\
			$$prefix,\
			$(ACCOUNTS_TRIVY_REPORT_DIR),\
			$(ACCOUNTS_TRIVY_SCANNERS),\
			$(ACCOUNTS_TRIVY_SEVERITY),\
			$(ACCOUNTS_TRIVY_FULL_SCAN_EXIT_CODE)); then \
			status=0; \
		else status=$$?; fi; \
		$(call fn_trivy_report_summary,\
			$(ACCOUNTS_TRIVY_REPORT_DIR),\
			$$prefix $$prefix-ignore-unfixed) \
		$(call fn_trivy_report_result,Accounts Python $$kind image Trivy scan) \
		if [ $$status -ne 0 ]; then overall_status=1; fi; \
	done; \
	exit $$overall_status

.PHONY: test-accounts-report
test-accounts-report: ## Run Accounts pytest and Bats tests and generate their Allure reports
	+@if [ -n "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		$(call log_info,"Would run Accounts tests and generate Allure reports"); exit 0; \
	fi; \
	set -eu; \
	$(call log_start,"Running Accounts tests and generating Allure reports..."); \
	test -n "$(strip $(ACCOUNTS_ALLURE_REPORT_DIR))" && \
		test "$(abspath $(ACCOUNTS_ALLURE_REPORT_DIR))" != / && \
		test -n "$(strip $(ACCOUNTS_BATS_ALLURE_REPORT_DIR))" && \
		test "$(abspath $(ACCOUNTS_BATS_ALLURE_REPORT_DIR))" != / || \
		{ $(call log_error,"Invalid Accounts Allure report directory"); exit 1; } >&2; \
	for report_dir in "$(abspath $(ACCOUNTS_ALLURE_REPORT_DIR))" "$(abspath $(ACCOUNTS_BATS_ALLURE_REPORT_DIR))"; do \
		mkdir -p "$$report_dir"; \
		rm -rf -- "$$report_dir/allure-results"; \
	done; \
	test_status=0; report_status=0; \
	$(MAKE) --no-print-directory -k test-accounts test-accounts-bats || test_status=$$?; \
	for report_dir in "$(abspath $(ACCOUNTS_ALLURE_REPORT_DIR))" "$(abspath $(ACCOUNTS_BATS_ALLURE_REPORT_DIR))"; do \
		set -- "$$report_dir/allure-results/"*-result.json; \
		if [ -f "$$1" ]; then \
			if $(MAKE) --no-print-directory -k test-allure-report \
				ALLURE_REPORT_DIR="$$report_dir"; then \
				$(call log_info,"Allure reports: $$report_dir"); \
			else \
				{ $(call log_error,"Failed to generate Allure reports in $$report_dir"); } >&2; \
				report_status=1; \
			fi; \
		else \
			{ $(call log_error,"Accounts tests produced no Allure results in $$report_dir; reports were not generated"); } >&2; \
			report_status=1; \
		fi; \
	done; \
	if [ $$test_status -ne 0 ] || [ $$report_status -ne 0 ]; then \
		{ $(call log_error,"Accounts tests or Allure reports failed"); } >&2; \
		exit 1; \
	fi; \
	$(call log_success,"Accounts tests and Allure reports completed")

.PHONY: test-accounts-clean
test-accounts-clean: ## Remove generated Accounts test reports
	@set -eu; \
	$(call log_start,"Cleaning Accounts test reports..."); \
	for path in "$(RUN_DIR)/target" "$(RUN_DIR)/target/test" "$(RUN_DIR)/target/test/accounts"; do \
		if [ -L "$$path" ]; then \
			{ $(call log_error,"Refusing to clean through symlink: $$path"); } >&2; exit 1; \
		fi; \
	done; \
	rm -rf -- "$(RUN_DIR)/target/test/accounts"; \
	$(call log_success,"Accounts test reports cleaned")

endif
