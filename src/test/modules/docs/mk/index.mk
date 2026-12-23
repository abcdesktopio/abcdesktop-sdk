ifeq ($(origin DOCS_TEST_PACKAGE_MK), undefined)
DOCS_TEST_PACKAGE_MK := 1
DOCS_TEST_PACKAGE := $(TEST_MODULES_DIR)/docs/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(DOCS_TEST_PACKAGE)/$(module).mk)))

endif
