# DOC_BEGIN
# Structured logging utilities for Makefiles.
#
# ## Features
#
# - Multiple log levels: TRACE, DEBUG, INFO, WARN, ERROR, FATAL
# - Color-coded output with icons for each level
# - Optional timestamp support (enable with LOG_TIMESTAMP=1)
# - Log level filtering (set LOG_LEVEL)
# - Special target-level messages: START, SUCCESS
# - Consistent formatting across all modules
#
# ## Usage
#
# ```
# $(call log_info,"Build started...")
# $(call log_warn,"This is a warning!")
# $(call log_error,"Something failed!")
# $(call log_success,"Build completed successfully.")
# ```
#
# To test all log levels and features:
#
# ```
# make log-test
# LOG_LEVEL=0 make log-test         # Show all levels (including DEBUG)
# LOG_TIMESTAMP=1 make log-test     # Show timestamps in log output
# ```
#
# !!! warning
#     Always include this module after `common.mk` for color variables.
# DOC_END

# Prevent multiple inclusions
ifeq ($(origin LOG_MK), undefined)
LOG_MK := $(COMMON_PACKAGE)/log.mk

include $(COMMON_PACKAGE)/common.mk

# ------------ Logging Levels ------------
TRACE_LEVEL   := 0
DEBUG_LEVEL   := 1
INFO_LEVEL    := 2
WARN_LEVEL    := 3
ERROR_LEVEL   := 4
FATAL_LEVEL   := 5
TARGET_LEVEL  := 99  # Special level for log_start and log_success to always display

# ------------ Logging Configuration ------------

LOG_LEVEL     ?= $(INFO_LEVEL) # Default: show info messages
LOG_TIMESTAMP ?= 0             # Default: disable timestamps

# Ensure no trailing whitespace
LOG_LEVEL := $(strip $(LOG_LEVEL))
LOG_TIMESTAMP := $(strip $(LOG_TIMESTAMP))

# ------------ Icon Definitions ------------
TRACE_ICON   := 🔍
DEBUG_ICON   := 🔧
INFO_ICON    := ℹ️ 
WARN_ICON    := ⚠️ 
ERROR_ICON   := ❌
FATAL_ICON   := 💀
SUCCESS_ICON := ✅
START_ICON   := 🎯

# ------------ Function to generate log messages ------------
define log_message
	if [ $1 -ge $(LOG_LEVEL) ] || [ $1 -eq $(TARGET_LEVEL) ]; then \
		LEVEL="$3"; \
		ICON=""; \
		case $$LEVEL in \
			"TRACE")   ICON="$(TRACE_ICON)" ;; \
			"DEBUG")   ICON="$(DEBUG_ICON)" ;; \
			"INFO")    ICON="$(INFO_ICON)" ;; \
			"WARN")    ICON="$(WARN_ICON)" ;; \
			"ERROR")   ICON="$(ERROR_ICON)" ;; \
			"FATAL")   ICON="$(FATAL_ICON)" ;; \
			"START")   ICON="$(START_ICON)" ;; \
			"SUCCESS") ICON="$(SUCCESS_ICON)" ;; \
		esac; \
		if [ $(LOG_TIMESTAMP) -eq 1 ]; then \
			TIMESTAMP="$$(date +'%Y-%m-%d %H:%M:%S') $$(printf "[%-7s]" $$LEVEL)"; \
		else \
			TIMESTAMP=""; \
		fi; \
		echo -e "$2""$$TIMESTAMP" $$ICON" "$4"$(RESET)"; \
	fi
endef

# ------------ Logging Functions ------------
log_start   = $(call log_message,$(TARGET_LEVEL),$(MAGENTA),"START",$1)
log_trace   = $(call log_message,$(TRACE_LEVEL),$(CYAN),"TRACE",$1)
log_debug   = $(call log_message,$(DEBUG_LEVEL),$(CYAN),"DEBUG",$1)
log_info    = $(call log_message,$(INFO_LEVEL),$(GREEN),"INFO",$1)
log_warn    = $(call log_message,$(WARN_LEVEL),$(YELLOW),"WARN",$1)
log_error   = $(call log_message,$(ERROR_LEVEL),$(RED),"ERROR",$1)
log_fatal   = $(call log_message,$(FATAL_LEVEL),$(RED),"FATAL",$1)
log_success = $(call log_message,$(TARGET_LEVEL),$(BLUE),"SUCCESS",$1)

# ------------ Function to log an error and exit ------------
define log_error_and_exit
	$(call log_error,$1); \
	exit 1
endef

# ------------ Test logging functions ------------
##
# Test all logging functions
#
# Demonstrates all available logging levels and message types.
# This target shows examples of START, TRACE, DEBUG, INFO, WARN, ERROR, FATAL, and SUCCESS messages.
# Useful for verifying log configuration and testing different log levels.
#
# @example make log-test
# @example LOG_LEVEL=0 make log-test
# @example LOG_TIMESTAMP=1 make log-test
##
.PHONY: log-test
log-test: ### Test all logging functions
	@$(call log_start,"This is the start of a process")
	@$(call log_trace,"This is a trace message")
	@$(call log_debug,"This is a debug message")
	@$(call log_info,"This is an info message")
	@$(call log_warn,"This is a warning message")
	@$(call log_error,"This is an error message")
	@$(call log_fatal,"This is a fatal error message")
	@$(call log_success,"This is the successful end of the process")

endif # End of multiple inclusion protection
