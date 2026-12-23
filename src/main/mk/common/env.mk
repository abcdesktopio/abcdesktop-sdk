# DOC_BEGIN
# Environment variable management for Makefiles.
#
# ## Features
#
# - Loads environment variables from .env files
# - Supports build-specific overrides: .env.debug, .env.release, etc.
# - Automatically exports all variables to Make and shell
# - Allows BUILD_TYPE selection (Debug/Release)
# - Provides inspection and debugging of configuration
#
# The environment variables are loaded in the following order:
#
#  1. .env (base configuration, always loaded)
#  2. .env.<code>build_type</code> (lowercase, e.g., .env.debug, .env.release)
#
# The common variables include logging settings and other environment-specific configurations :
#
# - LOG_LEVEL: Logging verbosity (0-5)
# - LOG_TIMESTAMP: timestamp enable (0-1)
#
# ## Usage
#
# ```
# make env
# BUILD_TYPE=Release make env
# make env | grep LOG_LEVEL
# ```
#
# !!! warning
#     Always include this module after `log.mk` to enable logging for environment actions.
# DOC_END

# Prevent multiple inclusions
ifeq ($(origin ENV_MK), undefined)
ENV_MK := $(COMMON_PACKAGE)/env.mk

# Include log.mk first to get level constants (INFO_LEVEL, etc.)
include $(COMMON_PACKAGE)/log.mk

# Build type: Debug | Release (empty uses .env)
# Priority: command line > environment variable > .env file
BUILD_TYPE ?=

# .env files are looked up next to the top-level Makefile, not in the cwd,
# so `make -C elsewhere -f /path/Makefile` behaves the same.
ENV_FILE_DIR := $(dir $(firstword $(MAKEFILE_LIST)))

# Step 1: Save original BUILD_TYPE if provided via command line/environment
_BUILD_TYPE_CMDLINE := $(BUILD_TYPE)

define export_env_keys
$(eval _ENV_KEYS := $(shell sed -nE 's/^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*=.*/\1/p' "$(1)"))
$(if $(filter 0,$(.SHELLSTATUS)),,$(error Impossible de lire $(1)))
$(if $(strip $(_ENV_KEYS)),$(eval export $(_ENV_KEYS)))
endef

# Step 2: Always include common .env if it exists (contains BUILD_TYPE)
ifneq ("$(wildcard $(ENV_FILE_DIR).env)","")
    include $(ENV_FILE_DIR).env
    $(call export_env_keys,$(ENV_FILE_DIR).env)
endif

# Step 3: Restore BUILD_TYPE from command line if it was provided
ifneq ($(_BUILD_TYPE_CMDLINE),)
    BUILD_TYPE := $(_BUILD_TYPE_CMDLINE)
endif

# Step 4: Load build-type specific .env file (e.g., .env.debug, .env.release)
ifneq ($(BUILD_TYPE),)
    ENV_FILE := $(ENV_FILE_DIR).env.$(shell echo $(BUILD_TYPE) | tr A-Z a-z)
    ifneq ("$(wildcard $(ENV_FILE))","")
        include $(ENV_FILE)
        $(call export_env_keys,$(ENV_FILE))
    endif
endif

# Step 3: Normalize LOG_LEVEL when provided as a textual value (e.g. DEBUG, INFO)
# Make logging expects numeric levels (0=TRACE,1=DEBUG,2=INFO,3=WARN,4=ERROR,5=FATAL)
LOG_LEVEL := $(strip $(LOG_LEVEL))
LOG_TIMESTAMP := $(strip $(LOG_TIMESTAMP))

ifeq ($(LOG_LEVEL),)
    # no LOG_LEVEL provided, keep default
else
    ifneq ($(filter 0 1 2 3 4 5,$(LOG_LEVEL)),)
        # already numeric — nothing to do
    else
        ifeq ($(LOG_LEVEL),TRACE)
            LOG_LEVEL := $(TRACE_LEVEL)
        else ifeq ($(LOG_LEVEL),DEBUG)
            LOG_LEVEL := $(DEBUG_LEVEL)
        else ifeq ($(LOG_LEVEL),INFO)
            LOG_LEVEL := $(INFO_LEVEL)
        else ifeq ($(LOG_LEVEL),WARN)
            LOG_LEVEL := $(WARN_LEVEL)
        else ifeq ($(LOG_LEVEL),ERROR)
            LOG_LEVEL := $(ERROR_LEVEL)
        else ifeq ($(LOG_LEVEL),FATAL)
            LOG_LEVEL := $(FATAL_LEVEL)
        else
            LOG_LEVEL := $(INFO_LEVEL)
        endif
    endif
endif

##
# Display and inspect environment configuration
#
# Lists all environment variables defined in .env file with their current values.
# Filters out comments and empty lines for clean output.
#
# Environment file structure:
#
# - .env: Base configuration (always loaded)
# - .env.debug: Debug-specific overrides (BUILD_TYPE=Debug)
# - .env.release: Release-specific overrides (BUILD_TYPE=Release)
#
# Variables are exported to all make targets and shell commands.
# Use this target to verify configuration and troubleshoot variable issues.
#
# Common variables:
#
# - LOG_LEVEL: Logging verbosity (0-5)
# - LOG_TIMESTAMP: timestamp enable (0-1)
#
# @example make env
# @example BUILD_TYPE=Release make env
# @example make env | grep LOG_LEVEL
##
env: ## Display environment variables from .env and .env.$(BUILD_TYPE)
	@if [ -f "$(ENV_FILE_DIR).env" ]; then \
		$(call log_start,"Listing environment variables from $(ENV_FILE_DIR).env:"); \
		grep -v '^\s*#' $(ENV_FILE_DIR).env | grep -E '^\s*[A-Za-z_][A-Za-z0-9_]*=' | while read line; do \
			varname=$$(echo "$$line" | cut -d= -f1); \
			$(call log_info,"$$varname=$${!varname}"); \
		done; \
	else \
		$(call log_warn,"No .env file in $(ENV_FILE_DIR); nothing to list."); \
	fi
	@if [ -n "$(ENV_FILE)" ] && [ -f "$(ENV_FILE)" ]; then \
		$(call log_start,"Listing environment variables from $(ENV_FILE):"); \
		grep -v '^\s*#' $(ENV_FILE) | grep -E '^\s*[A-Za-z_][A-Za-z0-9_]*=' | while read line; do \
			varname=$$(echo "$$line" | cut -d= -f1); \
			$(call log_info,"$$varname=$${!varname}"); \
		done; \
	fi
	@$(call log_success,"Environment variables listed successfully.")

endif # End of multiple inclusion protection
