ifeq ($(origin HADOLINT_TEST_PACKAGE_MK), undefined)
HADOLINT_TEST_PACKAGE_MK := 1
HADOLINT_TEST_PACKAGE := $(TEST_MODULES_DIR)/hadolint/mk
HADOLINT_TEST_MK_MODULES := config functions targets

$(foreach module,$(HADOLINT_TEST_MK_MODULES),\
	$(call include_if_exists,$(HADOLINT_TEST_PACKAGE)/$(module).mk))

endif
