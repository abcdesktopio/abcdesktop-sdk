ifeq ($(origin CLUSTER_TARGETS_MK), undefined)
CLUSTER_TARGETS_MK := 1

.PHONY: cluster-install cluster-uninstall cluster-status
# Validate the backend before recursive recipes; keep ordering even with make -j.
cluster-install: ## Install the backend, registry integration, Cilium, Metrics Server, monitoring and Hubble
	@bash "$(CLUSTER_SCRIPT)" validate
	+@$(MAKE) --no-print-directory "$(CLUSTER_PROVIDER)-install"
	+@$(MAKE) --no-print-directory cluster-registry-install
	+@$(MAKE) --no-print-directory cilium-install
	+@$(MAKE) --no-print-directory metrics-server-install
	+@$(MAKE) --no-print-directory monitoring-install
	+@$(MAKE) --no-print-directory cilium-observability-install

cluster-uninstall: ## Confirm and delete the selected managed cluster, keeping the registry
	@bash "$(CLUSTER_SCRIPT)" validate
	+@$(MAKE) --no-print-directory "$(CLUSTER_PROVIDER)-uninstall"

cluster-status: ## Check the selected backend's ownership and show its nodes
	@bash "$(CLUSTER_SCRIPT)" check

.PHONY: cluster-registry-install cluster-registry-status
cluster-registry-install: ## Integrate the running local registry with the selected managed backend
	@bash "$(CLUSTER_SCRIPT)" registry-install

cluster-registry-status: ## Verify the selected backend's local registry integration without changes
	@bash "$(CLUSTER_SCRIPT)" registry-status

endif
