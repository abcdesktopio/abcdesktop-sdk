ifeq ($(origin DOCS_TEST_TARGETS_MK), undefined)
DOCS_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_allure,docs,bats,Bats,$$(DOCS_BATS_ALLURE_REPORT_DIR)))
$(eval $(call fn_audit_checks,docs,$$(DOCS_HADOLINT_REPORT_DIR),$$(DOCS_TRIVY_REPORT_DIR)))

.PHONY: test-docs-all
test-docs-all: ## Run documentation reports, Dockerfile lint and image scans
	+@if [ -z "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		$(call log_start,"Running documentation checks..."); \
	fi; \
	if $(MAKE) --no-print-directory -k test-docs-report test-docs-lint test-docs-scan; then \
		if [ -z "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
			$(call log_success,"Documentation checks passed"); \
		fi; \
	else \
		status=$$?; \
		{ $(call log_error,"Documentation checks failed"); } >&2; \
		exit $$status; \
	fi

.PHONY: test-docs-report
test-docs-report: ## Run documentation Bats tests and generate Allure reports
	$(call fn_module_bats_report,docs,$(DOCS_BATS_ALLURE_REPORT_DIR))

.PHONY: test-docs-bats
test-docs-bats: ## Test documentation Make targets and produce Allure results
	@test -n "$(strip $(DOCS_BATS_ALLURE_REPORT_DIR))" && \
		test "$(abspath $(DOCS_BATS_ALLURE_REPORT_DIR))" != / || \
		{ $(call log_error,"Invalid documentation Bats Allure report directory"); exit 1; } >&2
	@mkdir -p "$(DOCS_BATS_ALLURE_REPORT_DIR)"
	@rm -rf -- "$(abspath $(DOCS_BATS_ALLURE_REPORT_DIR))/allure-results"
	@$(call log_start,"Building documentation Bats test image $(DOCS_BATS_IMAGE)..."); \
	if $(call fn_bats_image_build,$(DOCS_BATS_IMAGE)); then \
		$(call log_success,"Documentation Bats test image built: $(DOCS_BATS_IMAGE)"); \
	else \
		status=$$?; \
		{ $(call log_error,"Failed to build documentation Bats test image $(DOCS_BATS_IMAGE)"); } >&2; \
		exit $$status; \
	fi
	@mkdir -p "$(DOCS_BATS_ALLURE_REPORT_DIR)/allure-results"
	@$(call log_start,"Running documentation Bats tests..."); \
	if $(call fn_bats_run,$(DOCS_BATS_IMAGE),\
		--volume "$(abspath $(DOCS_BATS_ALLURE_REPORT_DIR))/allure-results:/results",\
		$(call fn_bats_report_command,docs,docs)); then \
		$(call log_info,"Bats Allure results: $(DOCS_BATS_ALLURE_REPORT_DIR)/allure-results"); \
		$(call log_success,"Documentation Bats tests passed"); \
	else \
		status=$$?; \
		{ $(call log_error,"Documentation Bats tests failed"); } >&2; \
		exit $$status; \
	fi

.PHONY: test-docs-lint
test-docs-lint: test-hadolint-image test-trivy-image ## Lint both documentation Dockerfiles
	@test -n "$(strip $(DOCS_HADOLINT_REPORT_DIR))" && \
		test "$(DOCS_HADOLINT_REPORT_PATH)" != / || \
		{ $(call log_error,"Invalid documentation Hadolint report directory"); exit 1; } >&2
	@mkdir -p "$(DOCS_HADOLINT_REPORT_PATH)" "$(TRIVY_CACHE_DIR)"
	@overall_status=0; \
	$(foreach tool,mkdocs zensical,\
		$(call log_start,"Linting $(tool) documentation Dockerfile..."); \
		$(call fn_hadolint_reports,\
			$(DOCS_SRC)/docker/Dockerfile.$(tool),\
			$(DOCS_HADOLINT_CONFIG_FILE),\
			docs-$(tool),\
			$(DOCS_HADOLINT_REPORT_PATH),\
			src/doc/docker/Dockerfile.$(tool),\
			$(DOCS_HADOLINT_FAILURE_THRESHOLD)); \
		$(call fn_hadolint_report_summary,$(DOCS_HADOLINT_REPORT_PATH),docs-$(tool)) \
		$(call fn_hadolint_report_result,$(tool) documentation Dockerfile Hadolint) \
		if [ $$status -ne 0 ]; then overall_status=1; fi;) \
	exit $$overall_status

.PHONY: test-docs-scan
test-docs-scan: test-trivy-image $(TRIVY_DB_DEPS) ## Scan both documentation images with Trivy
	+@if [ -n "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		$(call log_info,"Would build and scan both documentation images"); exit 0; \
	fi; \
	set -eu; \
	test -n "$(strip $(DOCS_TRIVY_REPORT_DIR))" && \
		test "$(DOCS_TRIVY_REPORT_PATH)" != / || \
		{ $(call log_error,"Invalid documentation Trivy report directory"); exit 1; } >&2; \
	mkdir -p "$(DOCS_TRIVY_REPORT_PATH)"; \
	image_archive=$$(mktemp "$(DOCS_TRIVY_REPORT_PATH)/.docs-image.XXXXXX"); \
	trap 'rm -f "$$image_archive"' EXIT; \
	overall_status=0; \
	for tool in mkdocs zensical; do \
		case "$$tool" in \
			mkdocs) image="$(DOCS_MKDOCS_IMAGE)" ;; \
			zensical) image="$(DOCS_ZENSICAL_IMAGE)" ;; \
		esac; \
		prefix="docs-$$tool"; \
		for suffix in json txt html; do \
			rm -f -- "$(DOCS_TRIVY_REPORT_PATH)/$$prefix.$$suffix" \
				"$(DOCS_TRIVY_REPORT_PATH)/$$prefix-ignore-unfixed.$$suffix"; \
		done; \
		if ! $(MAKE) --no-print-directory docs-image DOCS_TOOL="$$tool" DOCS_IMAGE="$$image"; then \
			{ $(call log_error,"Could not build $$tool documentation image"); } >&2; \
			overall_status=1; continue; \
		fi; \
		if ! $(DOCKER_CLI) image save --output "$$image_archive" "$$image"; then \
			{ $(call log_error,"Could not save $$tool documentation image: $$image"); } >&2; \
			overall_status=1; continue; \
		fi; \
		$(call log_start,"Scanning $$tool documentation image with Trivy..."); \
		if $(call fn_trivy_scan,\
			-v "$$image_archive":/image/image.tar:ro,\
			image-archive,\
			/image/image.tar,\
			$$prefix,\
			$(DOCS_TRIVY_REPORT_PATH),\
			$(DOCS_TRIVY_SCANNERS),\
			$(DOCS_TRIVY_SEVERITY),\
			$(DOCS_TRIVY_FULL_SCAN_EXIT_CODE)); then \
			status=0; \
		else status=$$?; fi; \
		reports_ready=1; \
		for suffix in json txt html; do \
			if [ ! -s "$(DOCS_TRIVY_REPORT_PATH)/$$prefix.$$suffix" ] || \
			   [ ! -s "$(DOCS_TRIVY_REPORT_PATH)/$$prefix-ignore-unfixed.$$suffix" ]; then \
				reports_ready=0; \
			fi; \
		done; \
		if [ $$reports_ready -eq 1 ]; then \
			$(call fn_trivy_report_summary,$(DOCS_TRIVY_REPORT_PATH),$$prefix $$prefix-ignore-unfixed) \
		else \
			{ $(call log_error,"Incomplete Trivy reports for $$tool documentation image"); } >&2; \
			status=2; \
		fi; \
		$(call fn_trivy_report_result,$$tool documentation image Trivy scan) \
		if [ $$status -ne 0 ]; then overall_status=1; fi; \
	done; \
	exit $$overall_status

.PHONY: test-docs-clean
test-docs-clean: ## Remove generated documentation test reports
	@set -eu; \
	$(call log_start,"Cleaning documentation test reports..."); \
	for path in "$(RUN_DIR)/target" "$(RUN_DIR)/target/test" "$(RUN_DIR)/target/test/docs"; do \
		if [ -L "$$path" ]; then \
			{ $(call log_error,"Refusing to clean through symlink: $$path"); } >&2; exit 1; \
		fi; \
	done; \
	rm -rf -- "$(RUN_DIR)/target/test/docs"; \
	$(call log_success,"Documentation test reports cleaned")

endif
