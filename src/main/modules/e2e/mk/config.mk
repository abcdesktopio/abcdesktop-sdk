ifeq ($(origin E2E_CONFIG_MK), undefined)
E2E_CONFIG_MK := 1

E2E_DIR := $(RUN_DIR)/src/main/modules/e2e
E2E_PROJECT_ROOT := $(RUN_DIR)
E2E_MAKEFILE := $(RUN_DIR)/Makefile
E2E_IMAGE ?= $(PROJECT_NAME)-e2e:local
E2E_TAGS ?= @sessions
override E2E_OPENLDAP_CSV := $(RUN_DIR)/src/main/modules/accounts/resources/accounts.csv
E2E_ACCOUNT_ID ?= Hubert J. Farnsworth
E2E_NAMESPACE ?=
E2E_BDD_REPORTS_DIR ?= $(RUN_DIR)/target/abcdesktop/$(VERSION)/e2e
E2E_BDD_CAMPAIGN_DIR ?=

export E2E_DIR E2E_PROJECT_ROOT E2E_MAKEFILE E2E_IMAGE E2E_TAGS E2E_OPENLDAP_CSV E2E_ACCOUNT_ID E2E_NAMESPACE
export E2E_BDD_REPORTS_DIR

endif
