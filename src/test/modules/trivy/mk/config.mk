ifeq ($(origin TRIVY_TEST_CONFIG_MK), undefined)
TRIVY_TEST_CONFIG_MK := 1

TRIVY_VERSION_DEFAULT := 0.77.0
TRIVY_VERSION ?= $(TRIVY_VERSION_DEFAULT)
TRIVY_SHA256_DEFAULT := c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6
TRIVY_SHA256 ?= $(TRIVY_SHA256_DEFAULT)
TRIVY_IMAGE_DEFAULT := $(PROJECT_NAME)-trivy:$(TRIVY_VERSION)
TRIVY_IMAGE ?= $(TRIVY_IMAGE_DEFAULT)
DOCKER_CLI ?= docker
TRIVY_DOCKERFILE := $(RUN_DIR)/src/test/modules/trivy/docker/Dockerfile.trivy
TRIVY_DOCKER_CONTEXT := $(RUN_DIR)/src/test/modules/trivy/docker
TRIVY_CACHE_DIR ?= $(RUN_DIR)/target/.cache/trivy
TRIVY_REPORT_TEMPLATE := $(TEST_MODULES_DIR)/trivy/templates/custom-html.tpl
TRIVY_SCAN_SCRIPT := $(TEST_MODULES_DIR)/trivy/scripts/trivy-scan.sh
TRIVY_COMMON_SHELL_LIB_DIR := $(abspath $(RUN_DIR)/src/test/scripts/shell/common)
TRIVY_RUN_OPTIONS ?= --user $(shell id -u):$(shell id -g)
TRIVY_SCAN_RUN_OPTIONS ?= --user $(shell id -u):$(shell id -g)
TRIVY_SCANNERS ?= vuln
TRIVY_SEVERITY ?= HIGH,CRITICAL
TRIVY_FULL_SCAN_EXIT_CODE ?= 1
TRIVY_DB_PREPARED ?= 0
TRIVY_DB_DEPS = $(if $(filter 1,$(TRIVY_DB_PREPARED)),,test-trivy-db)
TRIVY_CHECK_REPORT_DIR ?= $(RUN_DIR)/target/test/trivy

endif
