ifeq ($(origin K6_TEST_PACKAGE_MK), undefined)
K6_TEST_PACKAGE_MK := 1
K6_TEST_PACKAGE := $(TEST_MODULES_DIR)/k6/mk
K6_TEST_MK_MODULES := config targets

$(foreach module,$(K6_TEST_MK_MODULES),\
	$(call include_if_exists,$(K6_TEST_PACKAGE)/$(module).mk))

endif
