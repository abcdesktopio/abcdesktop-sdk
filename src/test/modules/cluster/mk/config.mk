ifeq ($(origin CLUSTER_TEST_CONFIG_MK), undefined)
CLUSTER_TEST_CONFIG_MK := 1
CLUSTER_BATS_IMAGE ?= $(BATS_TEST_IMAGE)
CLUSTER_BATS_ALLURE_REPORT_DIR ?= $(RUN_DIR)/target/test/cluster/allure/bats
endif
