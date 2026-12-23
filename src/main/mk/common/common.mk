# DOC_BEGIN
# Common definitions and utilities for all Makefiles.
#
# ## Features
#
# This module:
#
# - Defines standardized global variables:
#     - `SHELL`: Shell used for command execution (default: `/bin/bash`).
#     - `SUDO`: Sudo command, used for privileged operations.
#     - `COMMA`: Comma, useful for list manipulation in Makefile macros.
# - Provides general project paths:
#     - `PROJECT_ROOT`: Root directory of the project.
#     - `PROJECT_NAME`: Name of the project, derived from the root directory.
# - Provides ANSI color codes for terminal output:
#     - `RESET`, `BOLD`, `RED`, `GREEN`, `YELLOW`, `BLUE`, `MAGENTA`, `CYAN`.
#       These variables allow styling of messages (errors, success, etc.).
#
# ## Usage
#
# ```
# $(info $(GREEN)Build succeeded!$(RESET))
# ```
#
# !!! warning
#     Should be included first in all Makefiles to ensure variable and style consistency.
#
# DOC_END

# Prevent multiple inclusions
ifeq ($(origin COMMON_MK), undefined)
COMMON_MK := $(COMMON_PACKAGE)/common.mk

# ------------ General Settings ------------

SHELL := /bin/bash
SUDO  := sudo
COMMA := ,

# ------------ Project Paths ------------
PROJECT_ROOT := $(CURDIR)
PROJECT_NAME := $(shell basename $(CURDIR))

# ------------ Color Definitions ------------
RESET   :=\033[0m
BOLD    :=\033[1m
RED     :=\033[0;31m
GREEN   :=\033[0;32m
YELLOW  :=\033[0;33m
BLUE    :=\033[0;34m
MAGENTA :=\033[0;35m
CYAN    :=\033[0;36m

endif # End of multiple inclusion protection
