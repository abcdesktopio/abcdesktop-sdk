ifeq ($(origin AUDIT_TEST_CONFIG_MK), undefined)
AUDIT_TEST_CONFIG_MK := 1
AUDIT_BATS_IMAGE ?= $(BATS_TEST_IMAGE)
AUDIT_BATS_ALLURE_REPORT_DIR ?= $(RUN_DIR)/target/test/audit-tests/allure/bats
endif
