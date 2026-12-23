# DOC_BEGIN
# Common utilities package loader for Makefiles.
#
# This index file loads all shared utility modules in the correct dependency order.
#
# ## Features
#
# - common: Shared variables and configurations
# - log: Logging functions and level management
# - env: Environment variable handling
# - cli: Command-line interface helpers
# - help: Auto-generated help system
#
# ## Usage
#
#   Include this file in your Makefile to enable all common utilities:
#   ```
#   include path/to/toolbox/src/main/mk/common/index.mk
#   ```
#
# DOC_END

COMMON_PACKAGE := $(MK_PACKAGES)/common
COMMON_SHELL_LIB_DIR := $(abspath $(MK_PACKAGES)/../scripts/shell/common)
COMMON_MK_MODULES := \
	common \
	net \
	env \
	log \
	cli \
	help

$(foreach module,$(COMMON_MK_MODULES),\
	$(eval $(call include_if_exists,$(COMMON_PACKAGE)/$(module).mk)))