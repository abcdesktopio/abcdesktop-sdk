ifeq ($(origin E2E_TEST_PACKAGE_MK), undefined)
E2E_TEST_PACKAGE_MK := 1
E2E_TEST_PACKAGE := $(TEST_MODULES_DIR)/e2e/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(E2E_TEST_PACKAGE)/$(module).mk)))
endif
