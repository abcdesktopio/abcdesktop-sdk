ifeq ($(origin CILIUM_TEST_CONFIG_MK), undefined)
CILIUM_TEST_CONFIG_MK := 1
CILIUM_BATS_IMAGE ?= $(BATS_TEST_IMAGE)
CILIUM_BATS_ALLURE_REPORT_DIR ?= $(RUN_DIR)/target/test/cilium/allure/bats
endif
