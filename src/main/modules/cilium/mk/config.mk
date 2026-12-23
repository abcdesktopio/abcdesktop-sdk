ifeq ($(origin CILIUM_CONFIG_MK), undefined)
CILIUM_CONFIG_MK := 1

CILIUM_VERSION ?= 1.19.3
CILIUM_TIMEOUT ?= 5m
CILIUM_SCRIPT := $(RUN_DIR)/src/main/modules/cilium/scripts/cilium.sh
CILIUM_VALUES := $(RUN_DIR)/src/main/modules/cilium/resources/values.yaml
CILIUM_OBSERVABILITY_VALUES := $(RUN_DIR)/src/main/modules/cilium/resources/observability-values.json
HUBBLE_PORT ?= 12000

export CILIUM_VERSION CILIUM_TIMEOUT CILIUM_VALUES
export CILIUM_OBSERVABILITY_VALUES PROMETHEUS_RESOURCE

endif
