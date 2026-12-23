# Monitoring package: local kube-prometheus-stack installation and access.

ifeq ($(origin MONITORING_PACKAGE_MK), undefined)
MONITORING_PACKAGE_MK := $(MAIN_MODULES_DIR)/monitoring/mk/index.mk
MONITORING_PACKAGE := $(MAIN_MODULES_DIR)/monitoring/mk
MONITORING_MK_MODULES := config functions targets

$(foreach module,$(MONITORING_MK_MODULES),\
	$(eval $(call include_if_exists,$(MONITORING_PACKAGE)/$(module).mk)))

endif
