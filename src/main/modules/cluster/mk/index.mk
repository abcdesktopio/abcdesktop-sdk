ifeq ($(origin CLUSTER_PACKAGE_MK), undefined)
CLUSTER_PACKAGE_MK := 1
CLUSTER_PACKAGE := $(MAIN_MODULES_DIR)/cluster/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(CLUSTER_PACKAGE)/$(module).mk)))
endif
