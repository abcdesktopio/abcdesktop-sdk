# Monitoring lifecycle and read-only, explicitly scoped port-forwards.

ifeq ($(origin MONITORING_TARGETS_MK), undefined)
MONITORING_TARGETS_MK := 1

### Monitoring

.PHONY: monitoring-install monitoring-status
monitoring-install: ## Install kube-prometheus-stack in the selected managed cluster
	@bash "$(MONITORING_SCRIPT)" install

monitoring-status: ## Show monitoring release and workloads in the explicit cluster context
	@bash "$(MONITORING_SCRIPT)" status

.PHONY: prometheus
prometheus: cluster-status ## Open a Prometheus port-forward in the selected managed cluster
	@$(call monitoring-port-forward,$(PROMETHEUS_PORT),PROMETHEUS_PORT,$(PROMETHEUS_NAMESPACE),$(PROMETHEUS_SERVICE),9090,,Prometheus,PROMETHEUS_SUCCESS,)

.PHONY: grafana
grafana: cluster-status ## Open Grafana in the selected managed cluster and display login credentials
	@$(call monitoring-port-forward,$(GRAFANA_PORT),GRAFANA_PORT,$(GRAFANA_NAMESPACE),$(GRAFANA_SERVICE),80,base64,Grafana,GRAFANA_SUCCESS,$(GRAFANA_CREDENTIALS))

endif # End of multiple inclusion protection
