# ABCDesktop configuration: paths, deployment and local access.
# Application variables (NAMESPACE, VERSION) must be defined in the
# project Makefile, before including src/main/mk/index.mk.

ifeq ($(origin ABCDESKTOP_CONFIG_MK), undefined)
ABCDESKTOP_CONFIG_MK := 1

RUN_DIR  := $(abspath $(MK_PACKAGES)/../../..)

CONF_K8S ?= $(abspath $(RUN_DIR)/../conf/kubernetes)
CONF_REF ?= $(abspath $(RUN_DIR)/../conf/reference)

WORKDIR       ?= target/abcdesktop/$(VERSION)
CONTEXT_STAMP := $(WORKDIR)/.context_standard_done

LOCAL_HOST ?= 0.0.0.0
LOCAL_PORT ?= 30443

# Snippets for the net.mk primitives (see common/net.mk).
ROUTER_WAIT_PATTERN := *"kubectl --namespace $(NAMESPACE) port-forward --address $(LOCAL_HOST) service/http-router $(LOCAL_PORT):80"
ROUTER_STOP_PATTERNS := *"kubectl --namespace $(NAMESPACE) port-forward --address "*" service/http-router $(LOCAL_PORT):80"|*"kubectl port-forward service/http-router --address "*" $(LOCAL_PORT):80 -n $(NAMESPACE)"
ROUTER_FORWARD_SUCCESS := echo "Router port-forward is listening on $(LOCAL_HOST):$(LOCAL_PORT) (PID $$pid)"

MONGODB_REPLICAS ?= 1
PYOS_REPLICAS ?= 1

HELM_RELEASE ?= abcdesktop
HELM_CHART := $(abspath $(RUN_DIR)/../helm-$(VERSION)/charts/abcdesktop)
HELM_TIMEOUT ?= 45m

PYOS_SCALE_TIMEOUT ?= 5m

PYOS_STATUS_TEMPLATE := {{.metadata.generation}}
PYOS_STATUS_TEMPLATE += {{if .status.observedGeneration}}{{.status.observedGeneration}}{{else}}0{{end}}
PYOS_STATUS_TEMPLATE += {{.spec.replicas}}
PYOS_STATUS_TEMPLATE += {{if .status.readyReplicas}}{{.status.readyReplicas}}{{else}}0{{end}}
PYOS_STATUS_TEMPLATE += {{if .status.availableReplicas}}{{.status.availableReplicas}}{{else}}0{{end}}

MONGODB_STATUS_SCRIPT := $(RUN_DIR)/src/main/modules/abcdesktop/scripts/mongodb-status.sh

endif # End of multiple inclusion protection
