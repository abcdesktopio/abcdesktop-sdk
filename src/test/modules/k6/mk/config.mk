ifeq ($(origin K6_TEST_CONFIG_MK), undefined)
K6_TEST_CONFIG_MK := 1

K6_TEST_IMAGE ?= abcdesktop-sdk-k6-test:local
K6_BATS_IMAGE ?= $(BATS_TEST_IMAGE)
K6_TEST_DIR := $(RUN_DIR)/src/test/modules/k6
K6_TEST_DOCKERFILE := $(RUN_DIR)/src/test/modules/k6/docker/Dockerfile
K6_TEST_DOCKER_CONTEXT := $(RUN_DIR)/src/test/modules/k6/docker
K6_TEST_REPORTS_DIR ?= $(RUN_DIR)/target/test/k6
K6_HADOLINT_REPORT_DIR ?= $(K6_TEST_REPORTS_DIR)/hadolint
K6_TRIVY_REPORT_DIR ?= $(K6_TEST_REPORTS_DIR)/trivy

ifneq ($(strip $(K6_TEST_RESULTS_DIR)),)
K6_TEST_REPORT_MOUNT = \
	--volume "$(K6_TEST_RESULTS_DIR):/results" \
	--env "ALLURE_RESULTS_DIR=/results" \
	--env "ALLURE_LABEL_parentSuite=$(K6_TEST_SUITE)"
K6_TEST_NODE_REPORTER = \
	--test-reporter spec \
	--test-reporter-destination stdout \
	--test-reporter /opt/k6-test/node_modules/allure-node-test/dist/esm/reporter.js \
	--test-reporter-destination stdout
endif

K6_TEST_RUN = docker run \
	--rm \
	--user "$$(id -u):$$(id -g)" \
	--network none \
	--volume "$(RUN_DIR):/workspace/project:ro" \
	--workdir /workspace/project \
	$(K6_TEST_REPORT_MOUNT) \
	"$(K6_TEST_IMAGE)"

endif
