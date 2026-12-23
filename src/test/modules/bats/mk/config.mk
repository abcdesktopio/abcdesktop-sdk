BATS_TEST_IMAGE ?= $(PROJECT_NAME)-bats-test:local
BATS_TEST_DIR := $(RUN_DIR)/src/test/modules/bats
BATS_TEST_DOCKERFILE := $(RUN_DIR)/src/test/modules/bats/docker/Dockerfile.bats
BATS_TEST_CONVERTER := src/test/modules/bats/scripts/junit-to-allure.mjs
BATS_TEST_REPORTS_DIR ?= $(RUN_DIR)/target/test/bats
BATS_HADOLINT_REPORT_DIR ?= $(BATS_TEST_REPORTS_DIR)/hadolint
BATS_TRIVY_REPORT_DIR ?= $(BATS_TEST_REPORTS_DIR)/trivy
