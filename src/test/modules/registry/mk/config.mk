ifeq ($(origin REGISTRY_TEST_CONFIG_MK), undefined)
REGISTRY_TEST_CONFIG_MK := 1
REGISTRY_BATS_IMAGE ?= $(BATS_TEST_IMAGE)
REGISTRY_BATS_ALLURE_REPORT_DIR ?= $(RUN_DIR)/target/test/registry/allure/bats
REGISTRY_HADOLINT_REPORT_DIR ?= $(RUN_DIR)/target/test/registry/hadolint
REGISTRY_TRIVY_REPORT_DIR ?= $(RUN_DIR)/target/test/registry/trivy
endif
