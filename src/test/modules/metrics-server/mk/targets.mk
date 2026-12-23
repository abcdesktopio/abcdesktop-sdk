ifeq ($(origin METRICS_SERVER_TEST_TARGETS_MK), undefined)
METRICS_SERVER_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_allure,metrics-server,bats,Bats,$$(METRICS_SERVER_BATS_ALLURE_REPORT_DIR)))

.PHONY: test-metrics-server-all test-metrics-server-bats test-metrics-server-report test-metrics-server-clean
test-metrics-server-all: test-metrics-server-report ## Run Metrics Server tests and generate Allure reports

test-metrics-server-bats: ## Run mocked Metrics Server lifecycle and TLS trust tests
	$(call fn_module_bats,metrics-server,$(METRICS_SERVER_BATS_IMAGE),$(METRICS_SERVER_BATS_ALLURE_REPORT_DIR))

test-metrics-server-report: ## Run Metrics Server tests and generate Allure reports
	$(call fn_module_bats_report,metrics-server,$(METRICS_SERVER_BATS_ALLURE_REPORT_DIR))

test-metrics-server-clean: ## Remove only default Metrics Server test reports
	$(call fn_module_test_clean,metrics-server)

endif
