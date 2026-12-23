ifeq ($(origin CLUSTER_TEST_PACKAGE_MK), undefined)
CLUSTER_TEST_PACKAGE_MK := 1
CLUSTER_TEST_PACKAGE := $(TEST_MODULES_DIR)/cluster/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(CLUSTER_TEST_PACKAGE)/$(module).mk)))
endif
