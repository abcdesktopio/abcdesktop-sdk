# k6 performance test package: prerequisites, scenario runs, campaigns, replica campaigns.

ifeq ($(origin K6_PACKAGE_MK), undefined)
K6_PACKAGE_MK := $(MAIN_MODULES_DIR)/k6/mk/index.mk
K6_PACKAGE := $(MAIN_MODULES_DIR)/k6/mk
K6_MK_MODULES := config functions targets

include $(COMMON_PACKAGE)/log.mk

$(foreach module,$(K6_MK_MODULES),\
	$(eval $(call include_if_exists,$(K6_PACKAGE)/$(module).mk)))

endif
