ifeq ($(origin METRICS_SERVER_TARGETS_MK), undefined)
METRICS_SERVER_TARGETS_MK := 1

.PHONY: metrics-server-install metrics-server-status
metrics-server-install: ## Install Metrics Server with verified TLS and wait for node/pod metrics
	@bash "$(METRICS_SERVER_SCRIPT)" install

metrics-server-status: ## Check Metrics Server and display node/pod resource usage without changes
	@bash "$(METRICS_SERVER_SCRIPT)" status

endif
