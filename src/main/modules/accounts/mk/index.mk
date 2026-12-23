# Account data generation package.

ifeq ($(origin ACCOUNTS_PACKAGE_MK), undefined)
ACCOUNTS_PACKAGE_MK := $(MAIN_MODULES_DIR)/accounts/mk/index.mk
ACCOUNTS_PACKAGE := $(MAIN_MODULES_DIR)/accounts/mk
ACCOUNTS_MK_MODULES := config targets

$(foreach module,$(ACCOUNTS_MK_MODULES),\
	$(eval $(call include_if_exists,$(ACCOUNTS_PACKAGE)/$(module).mk)))

endif
