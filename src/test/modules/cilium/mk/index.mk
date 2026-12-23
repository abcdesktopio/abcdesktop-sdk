ifeq ($(origin CILIUM_TEST_PACKAGE_MK), undefined)
CILIUM_TEST_PACKAGE_MK := 1
CILIUM_TEST_PACKAGE := $(TEST_MODULES_DIR)/cilium/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(CILIUM_TEST_PACKAGE)/$(module).mk)))
endif
