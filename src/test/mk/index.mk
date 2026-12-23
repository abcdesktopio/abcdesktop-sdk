# Loader for test make packages. The main make packages are loaded first.
TEST_MK_PACKAGES := $(realpath $(dir $(lastword $(MAKEFILE_LIST))))
TEST_MODULES_DIR := $(abspath $(TEST_MK_PACKAGES)/../modules)
TEST_MK_MODULES := k6 trivy hadolint allure bats abcdesktop accounts docs skaffold util audit registry kind cluster cilium monitoring metrics-server e2e

ifeq ($(HELP_MODULE_MODE),)
$(foreach module,$(TEST_MK_MODULES),\
	$(call include_if_exists,$(TEST_MODULES_DIR)/$(module)/mk/index.mk))
endif

$(foreach guard,$(filter %_MK,$(.VARIABLES)),$(eval unexport $(guard)))
