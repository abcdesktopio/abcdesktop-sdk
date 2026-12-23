$(eval $(call fn_audit_allure,audit,bats,Bats,$$(AUDIT_BATS_ALLURE_REPORT_DIR)))

.PHONY: test-audit-all
test-audit-all: ## Run audit Node tests and generate Bats Allure reports
	+@$(MAKE) --no-print-directory -k test-audit-node test-audit-report

.PHONY: test-audit-node
test-audit-node: ## Run audit Node integration tests
	@$(call fn_bats_image_build,$(AUDIT_BATS_IMAGE))
	@$(call fn_bats_run,$(AUDIT_BATS_IMAGE),,node --test src/test/modules/audit/audit.test.mjs)

.PHONY: test-audit-bats
test-audit-bats: ## Run audit Make and shell tests and produce Allure results
	$(call fn_module_bats,audit,$(AUDIT_BATS_IMAGE),$(AUDIT_BATS_ALLURE_REPORT_DIR))

.PHONY: test-audit-report
test-audit-report: ## Run audit Bats tests and generate Allure reports
	$(call fn_module_bats_report,audit,$(AUDIT_BATS_ALLURE_REPORT_DIR))
