ifeq ($(origin MONITORING_TEST_TARGETS_MK), undefined)
MONITORING_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_allure,monitoring,bats,Bats,$$(MONITORING_BATS_ALLURE_REPORT_DIR)))

.PHONY: test-monitoring-all test-monitoring-bats test-monitoring-report test-monitoring-clean
test-monitoring-all: test-monitoring-report ## Run monitoring shell tests and generate Allure reports

test-monitoring-bats: ## Run mocked stack lifecycle and scoped port-forward tests
	$(call fn_module_bats,monitoring,$(MONITORING_BATS_IMAGE),$(MONITORING_BATS_ALLURE_REPORT_DIR))

test-monitoring-report: ## Run monitoring Bats tests and generate Allure reports
	$(call fn_module_bats_report,monitoring,$(MONITORING_BATS_ALLURE_REPORT_DIR))

test-monitoring-clean: ## Remove only default monitoring test reports
	$(call fn_module_test_clean,monitoring)

endif
