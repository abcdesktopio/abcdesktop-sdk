ifeq ($(origin UTIL_TEST_PACKAGE_MK), undefined)
UTIL_TEST_PACKAGE_MK := 1
include $(TEST_MODULES_DIR)/util/mk/targets.mk
endif
