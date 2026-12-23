ifeq ($(origin SKAFFOLD_CONFIG_MK), undefined)
SKAFFOLD_CONFIG_MK := 1

SKAFFOLD_VERSION_DEFAULT := v2.26.0
SKAFFOLD_VERSION ?= $(SKAFFOLD_VERSION_DEFAULT)
SKAFFOLD_IMAGE_DEFAULT := $(PROJECT_NAME)-skaffold:$(SKAFFOLD_VERSION)
SKAFFOLD_IMAGE ?= $(SKAFFOLD_IMAGE_DEFAULT)
SKAFFOLD_DOCKERFILE := $(RUN_DIR)/src/main/modules/skaffold/docker/Dockerfile.skaffold
SKAFFOLD_DOCKER_CONTEXT := $(RUN_DIR)/src/main/modules/skaffold
SKAFFOLD_TAIL ?= false
SKAFFOLD_NAMESPACE = $(NAMESPACE)-$(subst .,-,$(VERSION))-$(1)-dev
SKAFFOLD_ROOT ?= $(abspath $(RUN_DIR)/..)
SKAFFOLD_CONFIG := $(RUN_DIR)/src/main/modules/skaffold/resources/skaffold-$(VERSION).yaml
SKAFFOLD_RUN := $(RUN_DIR)/src/main/modules/skaffold/skaffold-run.sh

SKAFFOLD_COMMAND = bash "$(SKAFFOLD_RUN)" "$(RUN_DIR)" "$(SKAFFOLD_ROOT)" \
	"$(SKAFFOLD_IMAGE)" "$(YQ_IMAGE)" "$(VERSION)"

endif
