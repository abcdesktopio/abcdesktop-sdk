# ABCDesktop targets: context, port-forward, deployment and administration.

ifeq ($(origin ABCDESKTOP_TARGETS_MK), undefined)
ABCDESKTOP_TARGETS_MK := 1

### ABCDesktop core

.PHONY: context
context: $(CONTEXT_STAMP) ## Prepare the context directory with the Kubernetes configuration for the specified version and namespace

$(CONTEXT_STAMP): $(CONF_K8S)/abcdesktop-$(VERSION).yaml $(CONF_REF)/od.config.$(VERSION)
	mkdir -p $(WORKDIR)
	cp $(CONF_K8S)/abcdesktop-$(VERSION).yaml $(WORKDIR)/abcdesktop.yaml
	cp $(CONF_REF)/od.config.$(VERSION) $(WORKDIR)/od.config
	touch $@

.PHONY: clean
clean: ## Clean the context directory for the specified version
	rm -rf $(WORKDIR)

.PHONY: start-port-forward
start-port-forward: ## Stop listeners on port $(LOCAL_PORT) and open the router port-forward in a terminal on $(LOCAL_HOST)
	@$(call require_cmds,ss ps kubectl gnome-terminal); \
	$(call require_graphical_session); \
	$(call stop_listeners_on_port,$(LOCAL_PORT)); \
	$(call open_terminal_forward,$(NAMESPACE),$(LOCAL_HOST),http-router,$(LOCAL_PORT),80); \
	$(call wait_for_listener,$(LOCAL_PORT),$(ROUTER_WAIT_PATTERN),ROUTER_FORWARD_SUCCESS); \
	echo "Router port-forward did not start on port $(LOCAL_PORT); check the terminal" >&2; exit 1

.PHONY: stop-port-forward
stop-port-forward: ## Stop the router port-forward for the selected namespace and local port
	@$(call require_cmds,ss ps); \
	$(call stop_matching_listeners,$(LOCAL_PORT),$(ROUTER_STOP_PATTERNS))

.PHONY: mongodb-status
mongodb-status: ## Display the MongoDB replica set status
	@bash "$(MONGODB_STATUS_SCRIPT)" "$(NAMESPACE)"

.PHONY: conf-install
conf-install: context ## Install the Kubernetes resources for the specified version and namespace
	cd $(WORKDIR) && \
		$(CONF_K8S)/install-$(VERSION).sh --namespace $(NAMESPACE)
	sleep 5
	@$(MAKE) --no-print-directory start-port-forward

.PHONY: conf-uninstall
conf-uninstall: context ## Uninstall the Kubernetes resources for the specified version and namespace
	@$(MAKE) --no-print-directory stop-port-forward
	cd $(WORKDIR) && \
		$(CONF_K8S)/uninstall-$(VERSION).sh --namespace $(NAMESPACE)

.PHONY: conf-pullapps
conf-pullapps: context ## Pull and install applications into the cluster
	cd $(WORKDIR) && \
		$(CONF_K8S)/pullapps-$(VERSION).sh --namespace $(NAMESPACE)

.PHONY: conf-scale-mongodb
conf-scale-mongodb: context ## Reconcile the MongoDB replica set to MONGODB_REPLICAS members
	cd $(WORKDIR) && \
		$(CONF_K8S)/install-$(VERSION).sh \
			--namespace $(NAMESPACE) \
			--mongodb-replicas $(MONGODB_REPLICAS)

.PHONY: conf-scale-pyos
conf-scale-pyos: ## Scale PyOS and wait for PYOS_REPLICAS replicas to be available
	kubectl scale deployment pyos-od \
		--namespace $(NAMESPACE) \
		--replicas=$(PYOS_REPLICAS)
	$(wait-for-pyos)

.PHONY: helm-install
helm-install: ## Install abcdesktop with Helm and wait for resources and Jobs
	helm install $(HELM_RELEASE) $(HELM_CHART) \
		--namespace $(NAMESPACE) \
		--create-namespace \
		--set mongo.replicaCount=$(MONGODB_REPLICAS) \
		--wait \
		--wait-for-jobs \
		--timeout $(HELM_TIMEOUT)
	@$(MAKE) --no-print-directory start-port-forward

.PHONY: helm-uninstall
helm-uninstall: ## Uninstall the Helm release and delete its namespace
	@$(MAKE) --no-print-directory stop-port-forward
	helm uninstall $(HELM_RELEASE) \
		--namespace $(NAMESPACE) \
		--timeout $(HELM_TIMEOUT)
	kubectl delete namespace "$(NAMESPACE)" \
		--wait=true \
		--timeout="$(HELM_TIMEOUT)"

.PHONY: helm-scale-mongodb
helm-scale-mongodb: ## Reconcile the Helm MongoDB replica set to MONGODB_REPLICAS members
	helm upgrade $(HELM_RELEASE) $(HELM_CHART) \
		--namespace $(NAMESPACE) \
		--reuse-values \
		--set mongo.replicaCount=$(MONGODB_REPLICAS) \
		--timeout $(HELM_TIMEOUT)

.PHONY: helm-scale-pyos
helm-scale-pyos: ## Scale Helm PyOS and wait for PYOS_REPLICAS replicas to be available
	helm upgrade $(HELM_RELEASE) $(HELM_CHART) \
		--namespace $(NAMESPACE) \
		--reuse-values \
		--set pyos.replicaCount=$(PYOS_REPLICAS) \
		--timeout $(HELM_TIMEOUT)
	$(wait-for-pyos)

endif # End of multiple inclusion protection
