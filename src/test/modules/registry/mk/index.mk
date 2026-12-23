ifeq ($(origin REGISTRY_TEST_PACKAGE_MK), undefined)
REGISTRY_TEST_PACKAGE_MK := 1
REGISTRY_TEST_PACKAGE := $(TEST_MODULES_DIR)/registry/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(REGISTRY_TEST_PACKAGE)/$(module).mk)))
endif
