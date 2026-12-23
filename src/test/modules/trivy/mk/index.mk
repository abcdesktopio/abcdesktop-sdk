ifeq ($(origin TRIVY_TEST_PACKAGE_MK), undefined)
TRIVY_TEST_PACKAGE_MK := 1
TRIVY_TEST_PACKAGE := $(TEST_MODULES_DIR)/trivy/mk
TRIVY_TEST_MK_MODULES := config functions targets

$(foreach module,$(TRIVY_TEST_MK_MODULES),\
	$(call include_if_exists,$(TRIVY_TEST_PACKAGE)/$(module).mk))

endif
