# DOC_BEGIN
# Auto-generated help system for Makefiles.
#
# ## Features
#
# - Extracts and displays target documentation from `##` comments
# - Groups and displays help by module, with color highlighting
# - Manages module guard variables for proper reloading in sub-makes
# - Sets the default goal to `help` for user-friendly entry point
# - Extensible framework: custom modules can add their own help entries
# - Extension point: override `call_help_functions` to aggregate custom help from other modules
#
# ## Usage
#
# ```
# make help
# make help -- -a         # Show all help entries from all modules
# make help -- -m accounts # Show help for the accounts module
# ```
#
# ## How it works
#
# - Add `##` comments after your target definitions to document them
# - Run `make help` to see all available commands and their descriptions
# - Use `-- -a` to display detailed help from all included modules
# - Use `-- -m <module>` to display the main and test commands for one module
# - To aggregate help from custom modules, override the `call_help_functions` function in your Makefile or module. This function is called automatically by the `help` target.
#
# !!! warning
#     Always include this module after `common.mk` and `log.mk` to ensure color and logging support.
# DOC_END

# Prevent multiple inclusions
ifeq ($(origin HELP_MK), undefined)
HELP_MK := $(COMMON_PACKAGE)/help.mk

include $(COMMON_PACKAGE)/common.mk
include $(COMMON_PACKAGE)/log.mk
include $(COMMON_PACKAGE)/cli.mk

# Automatically find and unexport all *_MK module guard variables
# This allows modules to be properly reloaded in sub-makes
ALL_VARS := $(.VARIABLES)
MK_GUARDS := $(filter %_MK,$(ALL_VARS))
$(foreach guard,$(MK_GUARDS),$(eval unexport $(guard)))

.DEFAULT_GOAL := help

# call_help_functions: Aggregate and display help from all modules.
#
# This function is designed as an extension point for the help system.
# By default, it does nothing, but you can override it in your own Makefile
# or in a module to call additional help targets or display custom help entries.
#
# Example: To add custom help entries from a module, override as follows:
#
#     define call_help_functions
#         @$(MAKE) -s mymodule-help
#     endef
#
# This will call the 'mymodule-help' target when 'make help' is run.
define call_help_functions
#   	@$(MAKE) -s log-test
endef

# This function extracts and displays help entries from a given Makefile.
define fn_help
	CURRENT_MK=$1; \
	REL_PATH=$$(realpath --relative-to=$(PROJECT_ROOT) "$$CURRENT_MK"); \
	COMMANDS_FILE=$$(mktemp); \
	grep -E '^[a-zA-Z0-9_-]+:.*##' "$$REL_PATH" | sed 's/###/##/' > "$$COMMANDS_FILE" 2>/dev/null || true; \
	if [ -s "$$COMMANDS_FILE" ]; then \
		echo -e "$(BOLD)Commands from $$REL_PATH:$(RESET)"; \
		while IFS= read -r line; do \
			TARGET=$$(echo "$$line" | sed 's/:.*##.*//'); \
			DESC=$$(echo "$$line" | sed 's/^[^#]*## //'); \
			printf "  make %-28s - %s\n" "$$TARGET" "$$DESC"; \
		done < "$$COMMANDS_FILE"; \
		echo ""; \
	fi; \
	rm -f "$$COMMANDS_FILE"
endef

##
# Display available commands
#
# Shows all makefile targets with their descriptions.
# Use '-- -a' flag to display all helps from all modules.
# Automatically groups commands by module and highlights them with colors.
#
# The `help` target calls the `call_help_functions` function, which can be overridden to aggregate help from custom modules or display additional help entries.
#
# @example make help
# @example make help -- -a
# @example make help -- -m accounts
##
.PHONY: help
help: ## Display available commands
ifneq ($(HELP_MODULE_MODE),)
	@echo -e "$(BOLD)$(BLUE)Commands for module $(HELP_MODULE_GOALS):$(RESET)"; \
	echo ""; \
	for file in $(sort $(wildcard $(MK_PACKAGES)/$(HELP_MODULE_GOALS)/*.mk $(MAIN_MODULES_DIR)/$(HELP_MODULE_GOALS)/mk/*.mk $(TEST_MODULES_DIR)/$(HELP_MODULE_GOALS)/mk/*.mk $(if $(filter docs,$(HELP_MODULE_GOALS)),$(DOCS_MK_PACKAGE)/*.mk))); do \
		$(call fn_help,$$file); \
	done
else
	@echo -e  "$(BOLD)$(BLUE)Available commands:$(RESET)"
	@echo -e  ""
	@$(call call_help_functions)
	@echo -e  ""
	@MAIN_MAKEFILE=$$(echo "$(MAKEFILE_LIST)" | cut -d' ' -f1); \
	if grep -q '##' $$MAIN_MAKEFILE; then \
		$(call fn_help,$$MAIN_MAKEFILE); \
	fi
	@if echo  "$(MAKECMDGOALS)" | grep -q -- "-a"; then \
		echo -e "$(BOLD)$(BLUE)Detailed commands from modules:$(RESET)"; \
		echo -e ""; \
		UNIQUE_FILES=$$(echo  "$(MAKEFILE_LIST)" | tr ' ' '\n' | tail -n +2 | sort -u); \
		for file in $$UNIQUE_FILES; do \
			if grep -q '##' $$file; then \
				$(call fn_help,$$file); \
			fi; \
		done; \
	fi
endif

endif # End of multiple inclusion protection