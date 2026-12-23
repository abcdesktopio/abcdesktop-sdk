ifeq ($(origin CILIUM_TARGETS_MK), undefined)
CILIUM_TARGETS_MK := 1

.PHONY: cilium-install cilium-status cilium-observability-install hubble
cilium-install: ## Bootstrap Cilium in the selected managed cluster and wait for networking
	@bash "$(CILIUM_SCRIPT)" install

cilium-status: ## Show Cilium and node status using the explicit cluster context
	@bash "$(CILIUM_SCRIPT)" status

cilium-observability-install: ## Enable Cilium metrics and Hubble after monitoring is ready
	@bash "$(CILIUM_SCRIPT)" observability

# Reuse the monitoring module's scoped terminal and port-conflict checks.
hubble: HUBBLE_SUCCESS = printf 'Hubble UI: http://localhost:%s/\nKeep the port-forward terminal open.\n' "$(HUBBLE_PORT)"
hubble: cluster-status ## Open Hubble UI through a loopback-only port-forward
	@$(call monitoring-port-forward,$(HUBBLE_PORT),HUBBLE_PORT,kube-system,hubble-ui,80,,Hubble UI,HUBBLE_SUCCESS,)

endif
