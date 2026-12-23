ifeq ($(origin ABCDESKTOP_TEST_PACKAGE_MK), undefined)
ABCDESKTOP_TEST_PACKAGE_MK := 1
ABCDESKTOP_TEST_PACKAGE := $(TEST_MODULES_DIR)/abcdesktop/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(ABCDESKTOP_TEST_PACKAGE)/$(module).mk)))
endif
