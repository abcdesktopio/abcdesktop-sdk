ifeq ($(origin ACCOUNTS_TEST_PACKAGE_MK), undefined)
ACCOUNTS_TEST_PACKAGE_MK := 1
ACCOUNTS_TEST_PACKAGE := $(TEST_MODULES_DIR)/accounts/mk
ACCOUNTS_TEST_MK_MODULES := config targets

$(foreach module,$(ACCOUNTS_TEST_MK_MODULES),\
	$(eval $(call include_if_exists,$(ACCOUNTS_TEST_PACKAGE)/$(module).mk)))

endif
