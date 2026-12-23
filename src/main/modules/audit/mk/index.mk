ifeq ($(origin AUDIT_PACKAGE_MK), undefined)
AUDIT_PACKAGE_MK := 1
include $(MAIN_MODULES_DIR)/audit/mk/config.mk
include $(MAIN_MODULES_DIR)/audit/mk/functions.mk
include $(MAIN_MODULES_DIR)/audit/mk/targets.mk
endif
