ifeq ($(origin SKAFFOLD_TEST_PACKAGE_MK), undefined)
SKAFFOLD_TEST_PACKAGE_MK := 1
SKAFFOLD_TEST_PACKAGE := $(TEST_MODULES_DIR)/skaffold/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(SKAFFOLD_TEST_PACKAGE)/$(module).mk)))
endif
