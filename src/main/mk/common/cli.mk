# DOC_BEGIN
# Command-line interface (CLI) utilities for Makefiles.
#
# ## Features
#
# - Displays help options (e.g., -- -a for all helps)
# - Configure log level and timestamp directly from the CLI
# - Supports interactive CLI features and shortcuts
# - Allows overriding log settings via environment variables or CLI flags
#
# ## Usage
#
# ```
# make cli-help
# LOG_LEVEL=0 make cli-help           # Show help with DEBUG log level
# make log-test -- -a                 # Show all helps
# make log-test -- -t                 # Enable timestamps in logs
# make log-test -- -nt                # Disable timestamps in logs
# make log-test -- -l2                # Set log level to WARNING (n=0,1,2,3,4,5)
# ```
#
# !!! warning
#     Always include this module after `log.mk` to ensure logging options are available.
# DOC_END

# Prevent multiple inclusions
ifeq ($(origin CLI_MK), undefined)
CLI_MK := $(COMMON_PACKAGE)/cli.mk

include $(COMMON_PACKAGE)/log.mk

# ------------ CLI Options ------------

# Option -t : Active LOG_TIMESTAMP
ifneq (,$(filter -t,$(MAKECMDGOALS)))
    LOG_TIMESTAMP = 1
endif

ifneq (,$(filter -nt,$(MAKECMDGOALS)))
    LOG_TIMESTAMP = 0
endif

# Option -l : Define LOG_LEVEL
ifneq (,$(filter -l%,$(MAKECMDGOALS)))
    LOG_LEVEL_ARG := $(patsubst -l%,%,$(filter -l%,$(MAKECMDGOALS)))
    ifeq ($(LOG_LEVEL_ARG),0)
        LOG_LEVEL = $(TRACE_LEVEL)
    else ifeq ($(LOG_LEVEL_ARG),1)
        LOG_LEVEL = $(DEBUG_LEVEL)
    else ifeq ($(LOG_LEVEL_ARG),2)
        LOG_LEVEL = $(INFO_LEVEL)
    else ifeq ($(LOG_LEVEL_ARG),3)
        LOG_LEVEL = $(WARN_LEVEL)
    else ifeq ($(LOG_LEVEL_ARG),4)
        LOG_LEVEL = $(ERROR_LEVEL)
    else ifeq ($(LOG_LEVEL_ARG),5)
        LOG_LEVEL = $(FATAL_LEVEL)
    else
        $(error Invalid log level. Use -l0 (TRACE), -l1 (DEBUG), -l2 (INFO), -l3 (WARN), -l4 (ERROR), -l5 (FATAL))
    endif
endif

# ------------ CLI Targets ------------

##
# Display CLI help options
#
# This target displays all available command-line options including
# help options (-- -a) and log options (LOG_LEVEL, LOG_TIMESTAMP).
# Use this target to discover how to configure log level and timestamps.
#
# @example make cli-help
# @example LOG_LEVEL=0 make cli-help
##
.PHONY: cli-help
cli-help: ## Display CLI help options
	@echo -e  "$(BOLD)$(BLUE)Help options:$(RESET)"
	@echo -e  ""
	@echo -e  "  -- -a              - Show all helps"
	@echo -e  "  -- -m <module>     - Show help for one module"
	@echo -e  ""
	@echo -e  "$(BOLD)$(BLUE)Log options:$(RESET)"
	@echo -e  ""
	@echo -e  "Configure via .env file or environment variables (e.g., 'LOG_LEVEL=0 make log-test'):"
	@echo -e  "  LOG_LEVEL=0..5     - Set log level (0=$(CYAN)TRACE$(RESET), 1=$(CYAN)DEBUG$(RESET), 2=$(GREEN)INFO$(RESET), 3=$(YELLOW)WARN$(RESET), 4=$(RED)ERROR$(RESET), 5=$(RED)FATAL$(RESET))"
	@echo -e  "  LOG_TIMESTAMP=1    - Enable timestamp in logs"
	@echo -e  ""
	@echo -e  "  -- -t              - Enable timestamp in logs (shortcut)"
	@echo -e  "  -- -nt             - Disable timestamp in logs (shortcut)"
	@echo -e  "  -- -ln             - Set log level (n=0..5) (shortcut)"

.PHONY: -a
.PHONY: -t
.PHONY: -nt
.PHONY: -l0
.PHONY: -l1
.PHONY: -l2
.PHONY: -l3
.PHONY: -l4
.PHONY: -l5
-a -t -nt -l0 -l1 -l2 -l3 -l4 -l5: ; @true

endif # End of multiple inclusion protection