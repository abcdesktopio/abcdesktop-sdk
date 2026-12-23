ifeq ($(origin REGISTRY_PACKAGE_MK), undefined)
REGISTRY_PACKAGE_MK := 1
REGISTRY_PACKAGE := $(MAIN_MODULES_DIR)/registry/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(REGISTRY_PACKAGE)/$(module).mk)))
endif
