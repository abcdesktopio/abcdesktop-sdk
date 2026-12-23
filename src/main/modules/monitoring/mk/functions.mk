# $1 local port; $2 port variable name (error messages); $3 namespace; $4 service;
# $5 remote port; $6 extra required command (e.g. base64); $7 label (messages);
# $8 success snippet VARIABLE NAME; $9 snippet run after the service check.
define monitoring-port-forward
	@$(call require_cmds,ss ps kubectl gnome-terminal $6); \
	$(call require_graphical_session); \
	$(call validate_port,$1,$2); \
	$(call check_port_free,$1); \
	kubectl $(CLUSTER_KUBECTL_OPTIONS) --namespace "$3" get service "$4" -o name >/dev/null || exit $$?; \
	$9 \
	$(call open_terminal_forward,$3,127.0.0.1,$4,$1,$5,$(CLUSTER_KUBECTL_OPTIONS)); \
	$(call wait_for_listener,$1,*"kubectl --kubeconfig $(CLUSTER_KUBECONFIG) --context $(CLUSTER_CONTEXT) --namespace $3 port-forward --address 127.0.0.1 service/$4 $1:$5",$8); \
	echo "$7 port-forward did not start on port $1; check the terminal" >&2; exit 1
endef

PROMETHEUS_SUCCESS := printf 'Prometheus: http://localhost:%s/\nCredentials: none configured by this module; check your Prometheus configuration.\n' "$(PROMETHEUS_PORT)"

# Read and decode the Grafana admin credentials; runs inside monitoring-port-forward.
GRAFANA_CREDENTIALS = encoded_user=$$(kubectl $(CLUSTER_KUBECTL_OPTIONS) --namespace "$(GRAFANA_NAMESPACE)" get secret "$(GRAFANA_SECRET)" -o 'jsonpath={.data.admin-user}') || exit $$?; \
	encoded_password=$$(kubectl $(CLUSTER_KUBECTL_OPTIONS) --namespace "$(GRAFANA_NAMESPACE)" get secret "$(GRAFANA_SECRET)" -o 'jsonpath={.data.admin-password}') || exit $$?; \
	user=$$(printf '%s' "$$encoded_user" | base64 --decode) || { echo "Invalid Grafana username encoding" >&2; exit 1; }; \
	password=$$(printf '%s' "$$encoded_password" | base64 --decode) || { echo "Invalid Grafana password encoding" >&2; exit 1; }; \
	if [ -z "$$user" ] || [ -z "$$password" ]; then \
		echo "Grafana secret is missing admin-user or admin-password" >&2; exit 1; \
	fi;

GRAFANA_SUCCESS := printf 'Grafana: http://localhost:%s/\nUsername: %s\nPassword: %s\n' "$(GRAFANA_PORT)" "$$user" "$$password"
