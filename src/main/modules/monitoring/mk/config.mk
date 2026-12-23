# Monitoring installation and access through the common cluster contract.

ifeq ($(origin MONITORING_CONFIG_MK), undefined)
MONITORING_CONFIG_MK := 1

GRAFANA_NAMESPACE ?= monitoring
GRAFANA_SERVICE ?= kube-prometheus-stack-grafana
GRAFANA_SECRET ?= $(GRAFANA_SERVICE)
GRAFANA_PORT ?= 3000

PROMETHEUS_NAMESPACE ?= monitoring
PROMETHEUS_SERVICE ?= kube-prometheus-stack-prometheus
PROMETHEUS_PORT ?= 9090
PROMETHEUS_RESOURCE ?= $(PROMETHEUS_SERVICE)
PROMETHEUS_RELEASE ?= kube-prometheus-stack
PROMETHEUS_CHART ?= prometheus-community/kube-prometheus-stack
PROMETHEUS_TIMEOUT ?= 10m

MONITORING_VERSION ?= 85.0.2
MONITORING_SCRIPT := $(RUN_DIR)/src/main/modules/monitoring/scripts/monitoring.sh
MONITORING_VALUES := $(RUN_DIR)/src/main/modules/monitoring/resources/values.yaml
export MONITORING_VERSION MONITORING_VALUES
export PROMETHEUS_RELEASE PROMETHEUS_NAMESPACE PROMETHEUS_TIMEOUT

endif # End of multiple inclusion protection
