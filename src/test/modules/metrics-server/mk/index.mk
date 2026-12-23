ifeq ($(origin METRICS_SERVER_TEST_PACKAGE_MK), undefined)
METRICS_SERVER_TEST_PACKAGE_MK := 1
METRICS_SERVER_TEST_PACKAGE := $(TEST_MODULES_DIR)/metrics-server/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(METRICS_SERVER_TEST_PACKAGE)/$(module).mk)))
endif
