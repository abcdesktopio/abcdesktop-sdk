ifeq ($(origin KIND_PACKAGE_MK), undefined)
KIND_PACKAGE_MK := 1
KIND_PACKAGE := $(MAIN_MODULES_DIR)/kind/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(KIND_PACKAGE)/$(module).mk)))
endif
