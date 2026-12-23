ifeq ($(origin ALLURE_TEST_PACKAGE_MK), undefined)
ALLURE_TEST_PACKAGE_MK := 1
ALLURE_TEST_PACKAGE := $(TEST_MODULES_DIR)/allure/mk
ALLURE_TEST_MK_MODULES := config functions targets

$(foreach module,$(ALLURE_TEST_MK_MODULES),\
	$(call include_if_exists,$(ALLURE_TEST_PACKAGE)/$(module).mk))

endif
