ifeq ($(origin KIND_CONFIG_MK), undefined)
KIND_CONFIG_MK := 1

KIND_CLUSTER_NAME ?= kind-1
KIND_NODE_IMAGE ?= kindest/node:v1.35.0@sha256:452d707d4862f52530247495d180205e029056831160e22870e37e3f6c1ac31f
KIND_TIMEOUT ?= 120s
KIND_STATE_ROOT ?= $(RUN_DIR)/target/kind
KIND_KUBECONFIG ?= $(HOME)/.kube/config
KIND_SCRIPT := $(RUN_DIR)/src/main/modules/kind/scripts/kind.sh
KIND_CONFIG_SOURCE := $(RUN_DIR)/src/main/modules/kind/resources/cluster.yaml
KIND_REGISTRY_NODE_SCRIPT := $(RUN_DIR)/src/main/modules/kind/scripts/registry-node.sh

export KIND_CLUSTER_NAME KIND_NODE_IMAGE KIND_TIMEOUT
export KIND_CONFIG_SOURCE KIND_SCRIPT KIND_REGISTRY_NODE_SCRIPT
export KIND_STATE_ROOT := $(abspath $(KIND_STATE_ROOT))
export KIND_KUBECONFIG := $(abspath $(KIND_KUBECONFIG))

endif
