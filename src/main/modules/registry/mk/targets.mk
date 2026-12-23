ifeq ($(origin REGISTRY_TARGETS_MK), undefined)
REGISTRY_TARGETS_MK := 1

### Local registry

.PHONY: registry-build registry-install registry-status registry-stop registry-uninstall registry-purge registry-replace
registry-build: ## Build the pinned local registry and UI images
	@bash "$(REGISTRY_SCRIPT)" build

registry-install: ## Start the local registry and UI
	@bash "$(REGISTRY_SCRIPT)" install

registry-status: ## Show local registry and UI status
	@bash "$(REGISTRY_SCRIPT)" status

registry-stop: ## Stop the registry and UI, preserving images
	@bash "$(REGISTRY_SCRIPT)" stop

registry-uninstall: ## Remove registry containers, preserving images
	@bash "$(REGISTRY_SCRIPT)" uninstall

registry-purge: ## Confirm and delete the stopped registry's image volume
	@bash "$(REGISTRY_SCRIPT)" purge

registry-replace: ## Confirm and replace the workshop registry, deleting its images
	@bash "$(REGISTRY_SCRIPT)" replace

endif
