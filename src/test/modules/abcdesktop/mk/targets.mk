ifeq ($(origin ABCDESKTOP_TEST_TARGETS_MK), undefined)
ABCDESKTOP_TEST_TARGETS_MK := 1

$(eval $(call fn_audit_allure,abcdesktop,bats,Bats,$$(ABCDESKTOP_BATS_ALLURE_REPORT_DIR)))

.PHONY: test-abcdesktop-all
test-abcdesktop-all: ## Run ABCDesktop tests and generate Allure reports
	+@$(MAKE) --no-print-directory test-abcdesktop-report

.PHONY: test-abcdesktop-bats
test-abcdesktop-bats: ## Run ABCDesktop Bats tests and produce Allure results
	$(call fn_module_bats,abcdesktop,$(ABCDESKTOP_BATS_IMAGE),$(ABCDESKTOP_BATS_ALLURE_REPORT_DIR))

.PHONY: test-abcdesktop-report
test-abcdesktop-report: ## Run ABCDesktop Bats tests and generate Allure reports
	$(call fn_module_bats_report,abcdesktop,$(ABCDESKTOP_BATS_ALLURE_REPORT_DIR))

.PHONY: test-abcdesktop-clean
test-abcdesktop-clean: ## Remove default ABCDesktop test reports
	$(call fn_module_test_clean,abcdesktop)

endif
