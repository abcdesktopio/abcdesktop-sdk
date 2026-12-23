ifeq ($(origin CILIUM_TEST_TARGETS_MK), undefined)
CILIUM_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_allure,cilium,bats,Bats,$$(CILIUM_BATS_ALLURE_REPORT_DIR)))

.PHONY: test-cilium-all test-cilium-bats test-cilium-report test-cilium-clean
test-cilium-all: test-cilium-report ## Run Cilium shell tests and generate Allure reports

test-cilium-bats: ## Run mocked Cilium and Hubble lifecycle tests and produce Allure results
	$(call fn_module_bats,cilium,$(CILIUM_BATS_IMAGE),$(CILIUM_BATS_ALLURE_REPORT_DIR))

test-cilium-report: ## Run Cilium Bats tests and generate Allure reports
	$(call fn_module_bats_report,cilium,$(CILIUM_BATS_ALLURE_REPORT_DIR))

test-cilium-clean: ## Remove only default Cilium test reports
	$(call fn_module_test_clean,cilium)

endif
