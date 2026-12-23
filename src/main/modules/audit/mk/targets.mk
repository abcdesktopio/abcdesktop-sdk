.PHONY: audit-list
audit-list: ## List modules available for the cross-module audit
	@$(call fn_audit,list)

.PHONY: audit-all
audit-all: ## Run module checks and generate the audit dashboard
	+@if [ -n "$(AUDIT_NO_EXEC_FLAGS)" ]; then \
		echo "Would discover and audit selected modules"; exit 0; \
	fi; \
	set -eu; \
	$(call fn_audit_lock,$(AUDIT_REPORT_DIR)) \
	$(call fn_audit,all)

.PHONY: audit-report
audit-report: ## Generate the dashboard for the selected module reports
	@set -eu; \
	$(call fn_audit_lock,$(AUDIT_REPORT_DIR)) \
	$(call fn_audit,report)

.PHONY: audit-module
audit-module: ## Re-run one module and update its existing audit results
	+@if [ -n "$(AUDIT_NO_EXEC_FLAGS)" ]; then \
		echo "Would audit module $(AUDIT_MODULE)"; exit 0; \
	fi; \
	set -eu; \
	$(call fn_audit_lock,$(AUDIT_REPORT_DIR)) \
	$(call fn_audit,module)

.PHONY: audit-serve
audit-serve: ## Serve the live audit dashboard in a terminal on loopback
	@$(call require_cmds,ss curl gnome-terminal $(DOCKER_CLI)); \
	$(call require_graphical_session); \
	$(call fn_audit,serve)

.PHONY: audit-clean
audit-clean: ## Remove the default audit dashboard without deleting module reports
	@set -eu; \
	for path in "$(RUN_DIR)/target" "$(RUN_DIR)/target/test" "$(RUN_DIR)/target/test/audit"; do \
		if [ -L "$$path" ]; then \
			echo "Refusing to clean through symlink: $$path" >&2; exit 1; \
		fi; \
	done; \
	if [ -d "$(RUN_DIR)/target/test" ]; then \
		$(call fn_audit_lock,$(RUN_DIR)/target/test/audit) \
		rm -rf -- "$(RUN_DIR)/target/test/audit"; \
	fi
