ifeq ($(origin UTIL_PACKAGE_MK), undefined)
UTIL_PACKAGE_MK := 1
UTIL_PACKAGE := $(MAIN_MODULES_DIR)/util/mk
$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(UTIL_PACKAGE)/$(module).mk)))
endif
