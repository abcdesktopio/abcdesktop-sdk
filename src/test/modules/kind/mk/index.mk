ifeq ($(origin KIND_TEST_PACKAGE_MK), undefined)
KIND_TEST_PACKAGE_MK := 1
KIND_TEST_PACKAGE := $(TEST_MODULES_DIR)/kind/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(KIND_TEST_PACKAGE)/$(module).mk)))
endif
