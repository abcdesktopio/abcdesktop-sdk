# Modules register their own report locations; directory expressions stay lazy.
define fn_audit_group
AUDIT_GROUPS_$(1) += $(2)
AUDIT_LABEL_$(1)_$(2) := $(3)
AUDIT_DIR_$(1)_$(2) = $(4)
AUDIT_TYPE_$(1)_$(2) := $(5)
endef

define fn_audit_allure
$(call fn_audit_group,$(1),$(2)-2,$(3) — Allure 2,$(4)/allure2-report,index)
$(call fn_audit_group,$(1),$(2)-3,$(3) — Allure 3,$(4)/allure3-report,index)
endef

define fn_audit_checks
$(call fn_audit_group,$(1),hadolint,Hadolint,$(2),html)
$(call fn_audit_group,$(1),trivy,Trivy,$(3),html)
endef

define fn_audit
	env \
		AUDIT_PROJECT="$(RUN_DIR)" AUDIT_MAKE="$(MAKE)" AUDIT_DOCKER="$(DOCKER_CLI)" AUDIT_NODE_IMAGE="$(NODE_IMAGE)" AUDIT_MODULES="$(AUDIT_MODULES)" AUDIT_MODULE="$(AUDIT_MODULE)" \
		AUDIT_KNOWN_MODULES="$(AUDIT_KNOWN_MODULES)" AUDIT_MODULES_DIR="$(TEST_MODULES_DIR)" \
		AUDIT_REPORT_DIR="$(abspath $(AUDIT_REPORT_DIR))" AUDIT_PORT="$(AUDIT_PORT)" AUDIT_REPORT_PORT="$(AUDIT_REPORT_PORT)" \
		$(foreach module,$(AUDIT_KNOWN_MODULES),\
			"AUDIT_GROUPS_$(module)=$(AUDIT_GROUPS_$(module))" \
			$(foreach group,$(AUDIT_GROUPS_$(module)),\
				"AUDIT_LABEL_$(module)_$(group)=$(AUDIT_LABEL_$(module)_$(group))" \
				"AUDIT_DIR_$(module)_$(group)=$(abspath $(AUDIT_DIR_$(module)_$(group)))" \
				"AUDIT_TYPE_$(module)_$(group)=$(AUDIT_TYPE_$(module)_$(group))")) \
		bash "$(RUN_DIR)/src/main/modules/audit/run.sh" "$(1)"
endef

define fn_audit_lock
	test -n "$(strip $(1))" && test "$(abspath $(1))" != / && \
		test "$(abspath $(1))" != "$(abspath $(RUN_DIR))" && \
		test "$(abspath $(1))" != "$${HOME:-}" || \
		{ echo "Invalid audit report directory" >&2; exit 1; }; \
	if ! command -v flock >/dev/null 2>&1; then \
		echo "flock is required for audit report operations" >&2; exit 1; \
	fi; \
	lock_parent=$$(dirname "$(abspath $(1))"); \
	mkdir -p "$$lock_parent"; \
	lock_parent=$$(cd "$$lock_parent" && pwd -P); \
	lock_path="$$lock_parent/$$(basename "$(abspath $(1))").lock"; \
	if [ -L "$$lock_path" ]; then \
		echo "Refusing symlinked audit lock: $$lock_path" >&2; exit 1; \
	fi; \
	exec 9>>"$$lock_path"; \
	if flock -n -E 75 9; then :; else \
		lock_status=$$?; \
		if [ "$$lock_status" -eq 75 ]; then \
			echo "Another audit report operation is already running: $(abspath $(1))" >&2; \
		else \
			echo "Cannot lock audit report directory: $(abspath $(1))" >&2; \
		fi; \
		exit 1; \
	fi;
endef
