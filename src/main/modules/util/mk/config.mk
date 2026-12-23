ifeq ($(origin UTIL_CONFIG_MK), undefined)
UTIL_CONFIG_MK := 1
YQ_VERSION ?= 4.55.1
JQ_VERSION ?= 1.8.2
YQ_IMAGE ?= $(PROJECT_NAME)-yq:$(YQ_VERSION)-jq-$(JQ_VERSION)
YQ_DOCKERFILE := $(RUN_DIR)/src/main/modules/util/docker/Dockerfile.yq
YQ_DOCKER_CONTEXT := $(RUN_DIR)/src/main/modules/util/docker
NODE_VERSION ?= 22.24.0
NODE_BASE_IMAGE ?= node:22.24.0-alpine3.25@sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400
NODE_IMAGE ?= $(PROJECT_NAME)-node:$(NODE_VERSION)
NODE_DOCKERFILE := $(RUN_DIR)/src/main/modules/util/docker/Dockerfile.node
NODE_DOCKER_CONTEXT := $(RUN_DIR)/src/main/modules/util/docker
endif
