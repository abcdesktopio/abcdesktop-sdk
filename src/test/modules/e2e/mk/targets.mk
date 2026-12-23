ifeq ($(origin E2E_TEST_TARGETS_MK), undefined)
E2E_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_allure,e2e,bats,Bats,$$(E2E_BATS_ALLURE_REPORT_DIR)))

.PHONY: test-e2e test-e2e-unit test-e2e-bats test-e2e-report
test-e2e: test-e2e-unit test-e2e-bats ## Run offline E2E unit and orchestration regressions
	@$(call log_success,"Offline E2E regressions passed")

test-e2e-unit: ## Run Node regressions without network access (build e2e-build first)
	@$(call log_start,"Running E2E Node regressions...")
	@if docker run --rm --network none --read-only --tmpfs /tmp:rw,exec,nosuid,nodev \
		--user "$$(id -u):$$(id -g)" \
		--mount "type=bind,src=$(RUN_DIR),dst=/workspace/project,readonly" \
		--mount "type=bind,src=$(E2E_DIR)/src,dst=/e2e/src,readonly" \
		--mount "type=bind,src=$(E2E_DIR)/scripts/run.sh,dst=/e2e-run.sh,readonly" \
		--entrypoint node "$(E2E_IMAGE)" --test \
		/workspace/project/src/test/modules/e2e/node/*.test.js; then \
		$(call log_success,"E2E Node regressions passed"); \
	else \
		status=$$?; \
		{ $(call log_fatal,"E2E Node regressions failed"); } >&2; \
		exit $$status; \
	fi

test-e2e-bats: ## Run E2E orchestration tests and produce Allure results
	@$(call log_start,"Running E2E Bats regressions...")
	$(call fn_module_bats,e2e,$(E2E_BATS_IMAGE),$(E2E_BATS_ALLURE_REPORT_DIR))
	@$(call log_success,"E2E Bats regressions passed")

test-e2e-report: ## Run E2E orchestration tests and render their Allure reports
	@$(call log_start,"Running E2E Bats regressions and rendering reports...")
	$(call fn_module_bats_report,e2e,$(E2E_BATS_ALLURE_REPORT_DIR))
	@$(call log_success,"E2E Bats regressions and reports completed")

endif
