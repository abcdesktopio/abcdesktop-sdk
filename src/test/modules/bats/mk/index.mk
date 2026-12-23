ifeq ($(origin BATS_TEST_PACKAGE_MK), undefined)
BATS_TEST_PACKAGE_MK := 1
BATS_TEST_PACKAGE := $(TEST_MODULES_DIR)/bats/mk

include $(BATS_TEST_PACKAGE)/config.mk
include $(BATS_TEST_PACKAGE)/functions.mk
include $(BATS_TEST_PACKAGE)/targets.mk
endif
