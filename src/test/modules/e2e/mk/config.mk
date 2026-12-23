ifeq ($(origin E2E_TEST_CONFIG_MK), undefined)
E2E_TEST_CONFIG_MK := 1
E2E_BATS_IMAGE ?= $(BATS_TEST_IMAGE)
E2E_BATS_ALLURE_REPORT_DIR ?= $(RUN_DIR)/target/test/e2e/allure/bats
endif
