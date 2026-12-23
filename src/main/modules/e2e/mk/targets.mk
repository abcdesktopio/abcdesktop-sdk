ifeq ($(origin E2E_TARGETS_MK), undefined)
E2E_TARGETS_MK := 1

.PHONY: e2e-build e2e-check e2e-image-ensure e2e e2e-report-check e2e-report
e2e-build: $(E2E_DIR)/docker/Dockerfile.playwright $(E2E_DIR)/src/package.json $(E2E_DIR)/src/package-lock.json ## Build the locked Playwright BDD runtime
	@$(call log_start,"Building E2E runtime image $(E2E_IMAGE)...")
	@if docker build --tag "$(E2E_IMAGE)" \
		--file "$(E2E_DIR)/docker/Dockerfile.playwright" "$(E2E_DIR)"; then \
		$(call log_success,"E2E runtime image built: $(E2E_IMAGE)"); \
	else \
		status=$$?; \
		{ $(call log_fatal,"Failed to build E2E runtime image $(E2E_IMAGE)"); } >&2; \
		exit $$status; \
	fi

e2e-check:
	@$(call log_start,"Checking E2E session prerequisites...")
	@if bash "$(E2E_DIR)/scripts/e2e.sh" --check; then \
		$(call log_success,"E2E session prerequisites checked"); \
	else \
		status=$$?; \
		{ $(call log_fatal,"E2E session prerequisite check failed"); } >&2; \
		exit $$status; \
	fi

e2e-image-ensure: e2e-check
	+@if [ -n "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		$(call log_info,"Would ensure the E2E runtime image is available"); \
	elif ! docker image inspect "$(E2E_IMAGE)" >/dev/null 2>&1; then \
		$(MAKE) --no-print-directory e2e-build || exit $$?; \
	fi

e2e: e2e-image-ensure ## Run OpenLDAP session scenarios and render Allure reports
	@$(call log_start,"Running E2E session scenarios...")
	+@if [ -n "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		$(call log_info,"Would run E2E session scenarios and render reports"); exit 0; \
	fi; \
	if bash "$(E2E_DIR)/scripts/e2e.sh"; then \
		$(call log_success,"E2E campaign and reports completed"); \
	else \
		status=$$?; \
		{ $(call log_fatal,"E2E campaign or reports failed"); } >&2; \
		exit $$status; \
	fi

e2e-report-check:
	@test -n "$(strip $(E2E_BDD_CAMPAIGN_DIR))" && \
		test -d "$(E2E_BDD_CAMPAIGN_DIR)/allure-results" || \
		{ $(call log_fatal,"E2E_BDD_CAMPAIGN_DIR must contain allure-results; make e2e renders reports automatically"); exit 1; } >&2

e2e-report: e2e-report-check ## Render a selected E2E campaign with shared Allure 2 and 3
	@$(call log_start,"Rendering E2E campaign reports...")
	+@if $(MAKE) --no-print-directory -k test-allure-report \
		ALLURE_REPORT_DIR="$(abspath $(E2E_BDD_CAMPAIGN_DIR))"; then \
		test -f "$(E2E_BDD_CAMPAIGN_DIR)/allure2-report/index.html" && \
		test -f "$(E2E_BDD_CAMPAIGN_DIR)/allure3-report/index.html" || \
			{ $(call log_fatal,"E2E campaign report index is missing"); exit 1; } >&2; \
		$(call log_success,"E2E campaign reports rendered"); \
	else \
		status=$$?; \
		{ $(call log_fatal,"Failed to render E2E campaign reports"); } >&2; \
		exit $$status; \
	fi

endif
