ifeq ($(origin CILIUM_PACKAGE_MK), undefined)
CILIUM_PACKAGE_MK := 1
CILIUM_PACKAGE := $(MAIN_MODULES_DIR)/cilium/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(CILIUM_PACKAGE)/$(module).mk)))
endif
