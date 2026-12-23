ifeq ($(origin AUDIT_TEST_PACKAGE_MK), undefined)
AUDIT_TEST_PACKAGE_MK := 1
include $(TEST_MODULES_DIR)/audit/mk/config.mk
include $(TEST_MODULES_DIR)/audit/mk/targets.mk
endif
