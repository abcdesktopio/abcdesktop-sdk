ifeq ($(origin METRICS_SERVER_PACKAGE_MK), undefined)
METRICS_SERVER_PACKAGE_MK := 1
METRICS_SERVER_PACKAGE := $(MAIN_MODULES_DIR)/metrics-server/mk

$(foreach module,config targets,\
	$(eval $(call include_if_exists,$(METRICS_SERVER_PACKAGE)/$(module).mk)))
endif
