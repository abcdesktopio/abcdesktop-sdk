# ABCDesktop package: deployment, context, port-forward and administration.

ifeq ($(origin ABCDESKTOP_PACKAGE_MK), undefined)
ABCDESKTOP_PACKAGE_MK := $(MAIN_MODULES_DIR)/abcdesktop/mk/index.mk
ABCDESKTOP_PACKAGE := $(MAIN_MODULES_DIR)/abcdesktop/mk
ABCDESKTOP_MK_MODULES := config functions targets

$(foreach module,$(ABCDESKTOP_MK_MODULES),\
	$(eval $(call include_if_exists,$(ABCDESKTOP_PACKAGE)/$(module).mk)))

endif
