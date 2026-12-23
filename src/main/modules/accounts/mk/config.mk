ifeq ($(origin ACCOUNTS_CONFIG_MK), undefined)
ACCOUNTS_CONFIG_MK := 1

ACCOUNT_TYPE_DEFAULT := OpenLDAP
ACCOUNT_TYPE ?= $(ACCOUNT_TYPE_DEFAULT)

ACCOUNTS_GENERATOR := $(RUN_DIR)/src/main/modules/accounts/generate-accounts.py
ACCOUNTS_OPENLDAP_CSV := $(RUN_DIR)/src/main/modules/accounts/resources/accounts.csv
ACCOUNTS_TEST_WORKBOOK := $(RUN_DIR)/vault/comptes tests OIO.xlsx
ACCOUNTS_OUTPUT ?= $(RUN_DIR)/target/accounts.csv
PYTHON_VERSION ?= 3.15.3
ACCOUNTS_IMAGE_DEFAULT := $(PROJECT_NAME)-accounts-python:$(PYTHON_VERSION)
ACCOUNTS_IMAGE ?= $(ACCOUNTS_IMAGE_DEFAULT)
ACCOUNTS_DOCKERFILE := $(RUN_DIR)/src/main/modules/accounts/docker/Dockerfile.python
ACCOUNTS_DOCKER_CONTEXT := $(RUN_DIR)/src/main/modules/accounts
ACCOUNTS_COMMA := ,

ifeq ($(filter Test all,$(ACCOUNT_TYPE)),)
ACCOUNTS_TEST_WORKBOOK_MOUNT :=
else
ACCOUNTS_TEST_WORKBOOK_MOUNT = \
	--mount "type=bind$(ACCOUNTS_COMMA)src=$(ACCOUNTS_TEST_WORKBOOK)$(ACCOUNTS_COMMA)dst=/input/comptes-tests.xlsx$(ACCOUNTS_COMMA)readonly"
endif

endif
