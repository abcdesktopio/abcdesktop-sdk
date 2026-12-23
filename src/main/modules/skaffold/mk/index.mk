ifeq ($(origin SKAFFOLD_PACKAGE_MK), undefined)
SKAFFOLD_PACKAGE_MK := 1
SKAFFOLD_PACKAGE := $(MAIN_MODULES_DIR)/skaffold/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(SKAFFOLD_PACKAGE)/$(module).mk)))
endif
