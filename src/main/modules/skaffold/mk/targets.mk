ifeq ($(origin SKAFFOLD_TARGETS_MK), undefined)
SKAFFOLD_TARGETS_MK := 1

### ABCDesktop Skaffold development

.PHONY: skaffold-image
skaffold-image: ## Build the Skaffold development runtime image
	@$(call log_start,"Building Skaffold image $(SKAFFOLD_IMAGE)...")
	@docker build \
		--pull \
		--build-arg "SKAFFOLD_VERSION=$(SKAFFOLD_VERSION)" \
		--tag "$(SKAFFOLD_IMAGE)" \
		--file "$(SKAFFOLD_DOCKERFILE)" \
		"$(SKAFFOLD_DOCKER_CONTEXT)" || \
		{ status=$$?; $(call log_fatal,"Failed to build Skaffold image $(SKAFFOLD_IMAGE)"); exit $$status; } >&2
	@$(call log_success,"Skaffold image built: $(SKAFFOLD_IMAGE)")

.PHONY: skaffold-check
skaffold-check:
	@$(call log_start,"Checking Skaffold prerequisites...")
	@test -f "$(SKAFFOLD_CONFIG)" || \
		{ $(call log_fatal,"Missing Skaffold configuration: $(SKAFFOLD_CONFIG)"); exit 1; } >&2
	@case "$(SKAFFOLD_TAIL)" in true|false) ;; \
		*) { $(call log_fatal,"SKAFFOLD_TAIL must be true or false"); exit 1; } >&2 ;; esac
	@bash "$(CLUSTER_SCRIPT)" validate || \
		{ status=$$?; $(call log_fatal,"Skaffold cluster validation failed"); exit $$status; } >&2
	@for file in "$(RUN_DIR)/src/main/modules/skaffold/resources/config.yaml" \
		"$(CLUSTER_KUBECONFIG)"; do \
		test -f "$$file" || { $(call log_fatal,"Missing development prerequisite: $$file"); exit 1; } >&2; \
	done
	@$(call log_success,"Skaffold prerequisites checked")

.PHONY: skaffold-image-ensure
skaffold-image-ensure: skaffold-check
	@$(call log_start,"Checking Skaffold runtime images...")
	+@$(MAKE) --no-print-directory util-yq-image-ensure || \
		{ status=$$?; $(call log_fatal,"Failed to prepare YAML utility image"); exit $$status; } >&2
	@if ! docker image inspect "$(SKAFFOLD_IMAGE)" >/dev/null 2>&1; then \
		$(MAKE) --no-print-directory skaffold-image || exit $$?; \
	fi
	@$(call log_success,"Skaffold runtime images ready")

.PHONY: skaffold-build
skaffold-build: skaffold-image-ensure ## Build development artifact images with Skaffold
	@$(call log_start,"Building Skaffold development artifacts...")
	@$(SKAFFOLD_COMMAND) build build || \
		{ status=$$?; $(call log_fatal,"Skaffold artifact build failed"); exit $$status; } >&2
	@$(call log_success,"Skaffold development artifacts built")

.PHONY: skaffold-conf
skaffold-conf: skaffold-image-ensure ## Develop with Skaffold and Kubernetes manifests
	@$(call log_start,"Starting Skaffold development with Kubernetes manifests...")
	@$(SKAFFOLD_COMMAND) conf dev \
		--profile conf \
		--namespace "$(call SKAFFOLD_NAMESPACE,conf)" \
		--port-forward \
		--cleanup=false \
		--tail="$(SKAFFOLD_TAIL)" || \
		{ status=$$?; $(call log_fatal,"Skaffold manifest development failed"); exit $$status; } >&2
	@$(call log_success,"Skaffold manifest development finished")

.PHONY: skaffold-helm
skaffold-helm: skaffold-image-ensure ## Develop with Skaffold and the local Helm chart
	@$(call log_start,"Starting Skaffold development with Helm...")
	@$(SKAFFOLD_COMMAND) helm dev \
		--profile helm \
		--namespace "$(call SKAFFOLD_NAMESPACE,helm)" \
		--port-forward \
		--cleanup=false \
		--tail="$(SKAFFOLD_TAIL)" || \
		{ status=$$?; $(call log_fatal,"Skaffold Helm development failed"); exit $$status; } >&2
	@$(call log_success,"Skaffold Helm development finished")

endif
