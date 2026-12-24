# k6 targets: single scenario run, shortcuts, sequential campaign, replica campaigns.

ifeq ($(origin K6_TARGETS_MK), undefined)
K6_TARGETS_MK := 1

### ABCDesktop performance tests (k6)

.PHONY: k6-build
k6-build: ## Build the pinned k6 load test image
	docker build --pull \
		--build-arg "K6_VERSION=$(K6_VERSION)" \
		--tag "$(K6_IMAGE)" \
		--file "$(K6_DOCKERFILE)" "$(K6_DOCKER_CONTEXT)"

.PHONY: k6-browser-build
k6-browser-build: ## Build the separate Chromium-enabled k6 image
	docker build --pull \
		--build-arg "K6_VERSION=$(K6_VERSION)" \
		--tag "$(K6_BROWSER_IMAGE)" \
		--file "$(K6_BROWSER_DOCKERFILE)" "$(K6_DOCKER_CONTEXT)"

.PHONY: k6-prerequisites
k6-prerequisites: ## Enable Prometheus remote write and import the k6 Grafana dashboard
	@PROMETHEUS_NAMESPACE="$(PROMETHEUS_NAMESPACE)" PROMETHEUS_RESOURCE="$(PROMETHEUS_RESOURCE)" \
		PROMETHEUS_RELEASE="$(PROMETHEUS_RELEASE)" PROMETHEUS_CHART="$(PROMETHEUS_CHART)" \
		PROMETHEUS_TIMEOUT="$(PROMETHEUS_TIMEOUT)" GRAFANA_NAMESPACE="$(GRAFANA_NAMESPACE)" \
		GRAFANA_SERVICE="$(GRAFANA_SERVICE)" GRAFANA_SECRET="$(GRAFANA_SECRET)" \
		K6_DASHBOARD_JSON="$(K6_DASHBOARD_JSON_PATH)" bash "$(K6_MONITORING_PREREQUISITES)"

.PHONY: k6-env
k6-env: ## Show k6 variables, defaults, and accepted values
	@printf '%-28s | %-40s | %-38s | %s\n' "VARIABLE" "DEFAULT" "VALUES" "PURPOSE"
	@printf '%-28s | %-40s | %-38s | %s\n' \
		"K6_BASE_URL" "$(K6_BASE_URL_DEFAULT)" "URL" "abcdesktop http-router endpoint" \
		"K6_SCENARIO" "$(K6_SCENARIO_DEFAULT)" "smoke|load|stress|spike|soak" "Profile for one k6 run" \
		"K6_SCENARIOS" "$(K6_SCENARIOS_DEFAULT)" "space-separated profile names" "Profiles run by k6-campaign" \
		"K6_TARGET" "$(K6_TARGET_DEFAULT)" "k6-api-pyos|k6-ws-*|k6-browser-novnc" "Journey target for k6-campaign" \
		"K6_SCALE" "$(K6_SCALE_DEFAULT)" "positive decimal" "VU multiplier; durations are unchanged" \
		"K6_NO_CONNECTION_REUSE" "script default" "true|false" "Disable or enable HTTP connection reuse" \
		"K6_ACCOUNTS_CSV" "$(K6_ACCOUNTS_CSV_DEFAULT)" "container path" "Account CSV mounted for k6" \
		"ACCOUNT_TYPE" "$(ACCOUNT_TYPE_DEFAULT)" "OpenLDAP|Test|all" "Account population to generate and use" \
		"K6_APP" "$(K6_APP_DEFAULT)" "firefox|libreoffice|gimp|console|none" "Application launched in the desktop" \
		"K6_LAUNCH_DESKTOP" "$(K6_LAUNCH_DESKTOP_DEFAULT)" "true|false" "Create desktop; false requires K6_APP=none" \
		"K6_WS_HOLD_MS" "$(K6_WS_HOLD_MS_DEFAULT)" "positive integer (ms)" "Broadcast connection hold time" \
		"K6_WS_LEVEL" "$(K6_WS_LEVEL_DEFAULT)" "transport|functional (not implemented)" "Desktop WebSocket test level" \
		"K6_WEBSOCKIFY_TIMEOUT_MS" "$(K6_WEBSOCKIFY_TIMEOUT_MS_DEFAULT)" "positive integer (ms)" "Websockify RFB negotiation wait" \
		"K6_BROWSER_VNC_WAIT_MS" "$(K6_BROWSER_VNC_WAIT_MS_DEFAULT)" "positive integer (ms)" "Browser noVNC initialization wait" \
		"K6_APP_URL" "$(K6_APP_URL_DEFAULT)" "URL or empty" "Optional URL passed to the application" \
		"K6_APP_WAIT_MS" "$(K6_APP_WAIT_MS_DEFAULT)" "positive integer (ms)" "Maximum wait for app startup or stop" \
		"K6_CLEANUP_TIMEOUT_MS" "$(K6_CLEANUP_TIMEOUT_MS_DEFAULT)" "positive integer (ms)" "Global teardown cleanup budget" \
		"K6_PROMETHEUS" "$(K6_PROMETHEUS_DEFAULT)" "auto|true|false" "Enable, disable, or probe Prometheus export" \
		"K6_PROMETHEUS_URL" "$(K6_PROMETHEUS_URL_DEFAULT)" "URL" "Prometheus remote-write endpoint" \
		"K6_PROMETHEUS_HEALTH_URL" "$(K6_PROMETHEUS_HEALTH_URL_DEFAULT)" "URL" "Endpoint probed in auto mode" \
		"K6_PROMETHEUS_TREND_STATS" "$(K6_PROMETHEUS_TREND_STATS_DEFAULT)" "k6 trend stats" "Trend statistics sent to Prometheus" \
		"K6_REPORTS_DIR" "$(K6_REPORTS_DIR_DEFAULT)" "relative or absolute path" "Destination for reports and logs" \
		"K6_TEST_CONTEXT" "$(K6_TEST_CONTEXT_DEFAULT)" "text prefix" "Distinguish Prometheus test IDs across runs" \
		"K6_SCRIPT" "$(K6_SCRIPT_DEFAULT)" "JavaScript file" "k6 entry point under src/main/modules/k6/src" \
		"K6_VERSION" "$(K6_VERSION_DEFAULT)" "k6 image version" "Version of the Grafana k6 engine" \
		"K6_IMAGE" "$(K6_IMAGE_DEFAULT)" "Docker image" "Image used to run k6" \
		"K6_BROWSER_IMAGE" "$(K6_BROWSER_IMAGE_DEFAULT)" "Docker image" "Separate Chromium-enabled k6 image" \
		"K6_DASHBOARD_JSON" "$(K6_DASHBOARD_JSON_DEFAULT)" "relative or absolute path" "Grafana dashboard imported by k6-prerequisites"

.PHONY: k6
k6: SHELL := /bin/bash
k6: .SHELLFLAGS := -o pipefail -c
k6: ## Run K6_SCRIPT with the selected K6_SCENARIO profile
	$(validate-k6-ws-level)
	$(validate-k6-prometheus)
	@bash "$(K6_DIR)/scripts/k6-health.sh" "$(K6_BASE_URL)"
	@if [ "$(K6_ACCOUNTS_CSV)" = "$(K6_ACCOUNTS_CSV_DEFAULT)" ]; then \
		$(MAKE) --no-print-directory accounts ACCOUNT_TYPE="$(ACCOUNT_TYPE)" || exit $$?; \
	fi
	@if [ "$(K6_ACCOUNTS_CSV)" = "$(K6_ACCOUNTS_CSV_DEFAULT)" ] && [ ! -f "$(ACCOUNTS_OUTPUT)" ]; then \
		{ $(call log_error,"Accounts CSV is missing; generate it with: make accounts ACCOUNT_TYPE=$(ACCOUNT_TYPE)"); } >&2; \
		exit 1; \
	fi
	@if ! docker image inspect "$(K6_IMAGE)" >/dev/null 2>&1; then \
		$(call log_info,"Building $(K6_IMAGE) from src/main/modules/k6/docker/Dockerfile"); \
		$(MAKE) --no-print-directory k6-build; \
	fi
	@mkdir -p "$(K6_REPORTS_PATH)"
	@STAMP=$$(date +%Y%m%d-%H%M%S); \
	LOG="$(K6_REPORTS_PATH)/$(K6_SCRIPT_NAME)-$(K6_SCENARIO)-$$STAMP.log"; \
	LOG_DIR_DISPLAY=$$(realpath --relative-to="$(RUN_DIR)" -- "$(K6_REPORTS_PATH)") || \
		{ $(call log_error,"Unable to resolve k6 log path"); exit 1; } >&2; \
	$(call log_info,"Running k6 script=$(K6_SCRIPT) scenario=$(K6_SCENARIO) version=$(VERSION) namespace=$(NAMESPACE) on $(K6_BASE_URL)..."); \
	printf 'Log file: %s/%s\n' "$$LOG_DIR_DISPLAY" "$${LOG##*/}"; \
	$(resolve-k6-prometheus); \
	{ \
		if [ "$$prometheus" = true ]; then \
			IFS= read -r run_id < /proc/sys/kernel/random/uuid || { { $(call log_error,"Unable to generate a k6 test ID"); } >&2; exit 1; }; \
			test_id="$(K6_TEST_CONTEXT)-$(K6_SCENARIO)-$$run_id"; \
			printf 'Prometheus testid: %s\n' "$$test_id"; \
			$(K6_WITH_PROM) run --out experimental-prometheus-rw \
				--tag "testid=$$test_id" --tag "profile=$(K6_SCENARIO)" \
				--tag "journey=$(K6_SCRIPT_NAME)" \
				--tag "scale=$(K6_SCALE)" --tag "desktop=$(K6_LAUNCH_DESKTOP)" \
				--tag "app=$(K6_APP)" $(K6_RUN_ARGS); \
		else \
			$(K6) run $(K6_RUN_ARGS); \
		fi; \
	} 2>&1 | tee "$$LOG"

K6_JOURNEY_TARGETS := k6-api-pyos k6-ws-broadcast k6-ws-websockify-rfb \
	k6-ws-terminals k6-ws-sound k6-ws-microphone k6-ws-gamepad k6-browser-novnc

.PHONY: $(K6_JOURNEY_TARGETS)
k6-api-pyos: ## Run the PyOS API journey using the selected profile
k6-ws-broadcast: ## Run the separate broadcast WebSocket journey
k6-ws-websockify-rfb: ## Check websockify and initial RFB negotiation using the selected profile
k6-ws-terminals: ## Run the terminal WebSocket transport journey
k6-ws-sound: ## Run the sound WebSocket transport journey
k6-ws-microphone: ## Run the microphone WebSocket transport journey
k6-ws-gamepad: ## Run the gamepad WebSocket transport journey
k6-browser-novnc: ## Check browser login and noVNC initialization using the selected profile
$(K6_JOURNEY_TARGETS):
	@set --; \
	case "$@" in \
		k6-browser-novnc) \
			if ! docker image inspect "$(K6_BROWSER_IMAGE)" >/dev/null 2>&1; then \
				$(MAKE) --no-print-directory k6-browser-build || exit $$?; \
			fi; \
			set -- "K6_IMAGE=$(K6_BROWSER_IMAGE)" K6_APP=none K6_LAUNCH_DESKTOP=true ;; \
		k6-ws-*) set -- K6_APP=none K6_LAUNCH_DESKTOP=true ;; \
	esac; \
	$(MAKE) --no-print-directory k6 K6_SCRIPT=$@.js "$$@"

.PHONY: k6-campaign
k6-campaign: ## Run K6_TARGET with the selected profiles sequentially
	@found=false; \
	for target in $(K6_JOURNEY_TARGETS); do \
		if [ "$$target" = "$(K6_TARGET)" ]; then found=true; break; fi; \
	done; \
	if [ "$$found" != true ]; then \
		{ $(call log_error,"K6_TARGET must select a supported k6 journey target"); } >&2; exit 1; \
	fi
	$(validate-k6-prometheus)
	@status=0; \
	$(resolve-k6-prometheus); \
	for scenario in $(K6_SCENARIOS); do \
		$(call log_info,"Starting k6 campaign target=$(K6_TARGET) scenario=$$scenario"); \
		if $(MAKE) --no-print-directory "$(K6_TARGET)" \
			K6_SCENARIO=$$scenario \
			K6_PROMETHEUS=$$prometheus \
			K6_REPORTS_DIR="$(K6_REPORTS_DIR)"; then \
			:; \
		else \
			{ $(call log_error,"$(K6_TARGET) scenario=$$scenario failed; continuing with the next scenario."); } >&2; \
			status=1; \
		fi; \
	done; \
	exit $$status

.PHONY: k6-campaign-all
k6-campaign-all: ## Run the selected profiles for all k6 journeys sequentially
	$(validate-k6-prometheus)
	@status=0; \
	$(resolve-k6-prometheus); \
	for target in $(K6_JOURNEY_TARGETS); do \
		$(call log_info,"Starting k6 campaign for $$target"); \
		if $(MAKE) --no-print-directory k6-campaign \
			K6_TARGET="$$target" \
			K6_PROMETHEUS="$$prometheus" \
			K6_REPORTS_DIR="$(K6_REPORTS_DIR)/$$target"; then \
			:; \
		else \
			{ $(call log_error,"k6 campaign for $$target failed; continuing with the next journey."); } >&2; \
			status=1; \
		fi; \
	done; \
	exit $$status

.PHONY: k6-api-replica-campaigns
k6-api-replica-campaigns: ## Detect deployment mode and run k6 campaigns at 1 then 3 replicas
	$(validate-k6-prometheus)
	@selection=$$(bash "$(K6_CAMPAIGN_PREFLIGHT)" "$(NAMESPACE)" "$(K6_BASE_URL)") || exit $$?; \
	set -- $$selection; \
	mode=$$1; \
	case "$$mode" in \
		conf) mongo_target=conf-scale-mongodb; pyos_target=conf-scale-pyos; release="$(HELM_RELEASE)" ;; \
		helm) mongo_target=helm-scale-mongodb; pyos_target=helm-scale-pyos; release=$$2 ;; \
		*) { $(call log_error,"Unexpected deployment mode: $$mode"); } >&2; exit 1 ;; \
	esac; \
	status=0; \
	for replicas in 1 3; do \
		$(call log_info,"Starting test with $$replicas MongoDB and PyOS replicas"); \
		$(MAKE) --no-print-directory "$$mongo_target" MONGODB_REPLICAS=$$replicas HELM_RELEASE="$$release" || exit $$?; \
		$(MAKE) --no-print-directory "$$pyos_target" PYOS_REPLICAS=$$replicas HELM_RELEASE="$$release" || exit $$?; \
		if $(MAKE) --no-print-directory k6-campaign \
			K6_TARGET=k6-api-pyos \
			K6_TEST_CONTEXT="$$mode-replicas-$$replicas" \
			K6_REPORTS_DIR="$(K6_REPORTS_DIR)/$$mode-replicas-$$replicas"; then \
			:; \
		else \
			{ $(call log_error,"k6 campaign with $$replicas replicas failed; continuing."); } >&2; \
			status=1; \
		fi; \
	done; \
	exit $$status

.PHONY: k6-clean
k6-clean: ## Remove the k6 reports directory for the selected version
	rm -rf "$(RUN_DIR)/target/abcdesktop/$(VERSION)/k6"
endif # End of multiple inclusion protection
