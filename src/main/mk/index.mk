# Load shared Make infrastructure and each module's mk/index.mk.

TRACE_INCLUDE ?= 0

define include_if_exists
	$(if $(strip $(1)),\
	$(if $(filter 1,$(TRACE_INCLUDE)),$(info [TRACE] + $(1)))\
	$(if $(wildcard $(1)),\
		$(eval include $(1)) \
		$(if $(filter 1,$(TRACE_INCLUDE)),$(info [TRACE] ! $(1) included)),\
		$(warning [WARNING] Missing include file: $(1)) \
		$(if $(filter 1,$(TRACE_INCLUDE)),$(info [TRACE] ! $(1) missing))),\
	)
endef

MK_PACKAGES := $(realpath $(dir $(lastword $(MAKEFILE_LIST))))
MAIN_MODULES_DIR := $(abspath $(MK_PACKAGES)/../modules)
DOCS_MK_PACKAGE := $(abspath $(MK_PACKAGES)/../../doc/mk)
MK_MODULES  := \
	common \
	abcdesktop \
	util \
	audit \
	skaffold \
	accounts \
	docs \
	k6 \
	monitoring \
	metrics-server \
	registry \
	kind \
	cluster \
	cilium \
	e2e

HELP_MODULE_MODE := $(and $(filter help,$(MAKECMDGOALS)),$(filter -m,$(MAKECMDGOALS)))

$(foreach module,$(if $(HELP_MODULE_MODE),common,$(MK_MODULES)),\
	$(call include_if_exists,$(if $(filter docs,$(module)),$(DOCS_MK_PACKAGE),$(if $(filter common,$(module)),$(MK_PACKAGES)/common,$(MAIN_MODULES_DIR)/$(module)/mk))/index.mk))

$(foreach guard,$(filter %_MK,$(.VARIABLES)),$(eval unexport $(guard)))
