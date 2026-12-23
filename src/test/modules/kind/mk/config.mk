ifeq ($(origin KIND_TEST_CONFIG_MK), undefined)
KIND_TEST_CONFIG_MK := 1
KIND_BATS_IMAGE ?= $(BATS_TEST_IMAGE)
KIND_BATS_ALLURE_REPORT_DIR ?= $(RUN_DIR)/target/test/kind/allure/bats
endif
