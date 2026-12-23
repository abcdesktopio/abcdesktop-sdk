ifeq ($(origin KIND_TARGETS_MK), undefined)
KIND_TARGETS_MK := 1

.PHONY: kind-config kind-install kind-status kind-uninstall
kind-config: ## Generate the Cilium-ready Kind configuration without creating a cluster
	@bash "$(KIND_SCRIPT)" config

kind-install: ## Create the managed Kind cluster without changing the current context
	@bash "$(KIND_SCRIPT)" install

kind-status: ## Show nodes of the managed Kind cluster (NotReady until Cilium is installed)
	@bash "$(KIND_SCRIPT)" status

kind-uninstall: ## Confirm and delete only the managed Kind cluster and its workloads
	@bash "$(KIND_SCRIPT)" uninstall

.PHONY: kind-registry-install kind-registry-status
kind-registry-install: ## Connect the running local registry to containerd on every managed Kind node
	@bash "$(KIND_SCRIPT)" registry-install

kind-registry-status: ## Verify registry connectivity, node configuration and discovery without changes
	@bash "$(KIND_SCRIPT)" registry-status

endif
