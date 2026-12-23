ifeq ($(origin KIND_TEST_TARGETS_MK), undefined)
KIND_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_allure,kind,bats,Bats,$$(KIND_BATS_ALLURE_REPORT_DIR)))

.PHONY: test-kind-all test-kind-bats test-kind-report test-kind-clean
test-kind-all: test-kind-report ## Run Kind shell tests and generate Allure reports

test-kind-bats: ## Run mocked Kind lifecycle and registry integration tests with Allure results
	$(call fn_module_bats,kind,$(KIND_BATS_IMAGE),$(KIND_BATS_ALLURE_REPORT_DIR))

test-kind-report: ## Run Kind Bats tests and generate Allure reports
	$(call fn_module_bats_report,kind,$(KIND_BATS_ALLURE_REPORT_DIR))

test-kind-clean: ## Remove only default Kind test reports, not cluster state
	$(call fn_module_test_clean,kind)

endif
