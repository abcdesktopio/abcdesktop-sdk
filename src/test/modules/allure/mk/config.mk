ifeq ($(origin ALLURE_TEST_CONFIG_MK), undefined)
ALLURE_TEST_CONFIG_MK := 1

ALLURE_DOCKER_DIR := $(RUN_DIR)/src/test/modules/allure/docker
ALLURE2_IMAGE ?= abcdesktop-sdk-allure2:local
ALLURE3_IMAGE ?= abcdesktop-sdk-allure3:local
ALLURE3_VERSION ?= 3.33.0
ALLURE3_NPM_VERSION ?= 12.2.3
ALLURE3_APPEND_HISTORY ?= false
ALLURE_REPORT_DIR ?=
ALLURE_CHECK_REPORT_DIR ?= $(RUN_DIR)/target/test/allure

endif
