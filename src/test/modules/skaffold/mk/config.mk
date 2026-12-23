ifeq ($(origin SKAFFOLD_TEST_CONFIG_MK), undefined)
SKAFFOLD_TEST_CONFIG_MK := 1
SKAFFOLD_BATS_IMAGE ?= $(BATS_TEST_IMAGE)
SKAFFOLD_BATS_ALLURE_REPORT_DIR ?= $(RUN_DIR)/target/test/skaffold/allure/bats
SKAFFOLD_E2E_SCRIPT := $(RUN_DIR)/src/test/modules/skaffold/scripts/e2e.sh
SKAFFOLD_E2E_FIXTURE_DIR := $(RUN_DIR)/src/test/modules/skaffold/fixtures/http-app
SKAFFOLD_E2E_TIMEOUT ?= 180
SKAFFOLD_E2E_REPORT_DIR ?= $(RUN_DIR)/target/test/skaffold/e2e
endif
