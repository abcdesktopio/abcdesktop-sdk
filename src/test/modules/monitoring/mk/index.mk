ifeq ($(origin MONITORING_TEST_PACKAGE_MK), undefined)
MONITORING_TEST_PACKAGE_MK := 1
MONITORING_TEST_PACKAGE := $(TEST_MODULES_DIR)/monitoring/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(MONITORING_TEST_PACKAGE)/$(module).mk)))
endif
