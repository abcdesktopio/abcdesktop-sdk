ifeq ($(origin CLUSTER_TEST_TARGETS_MK), undefined)
CLUSTER_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_allure,cluster,bats,Bats,$$(CLUSTER_BATS_ALLURE_REPORT_DIR)))

.PHONY: test-cluster-all test-cluster-bats test-cluster-report test-cluster-clean
test-cluster-all: test-cluster-report ## Run cluster contract tests and generate Allure reports

test-cluster-bats: ## Run mocked cluster orchestration and backend contract tests
	$(call fn_module_bats,cluster,$(CLUSTER_BATS_IMAGE),$(CLUSTER_BATS_ALLURE_REPORT_DIR))

test-cluster-report: ## Run cluster Bats tests and generate Allure reports
	$(call fn_module_bats_report,cluster,$(CLUSTER_BATS_ALLURE_REPORT_DIR))

test-cluster-clean: ## Remove only default cluster test reports, not backend state
	$(call fn_module_test_clean,cluster)

endif
