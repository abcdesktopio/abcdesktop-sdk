# k6 configuration: image, scripts, reports, scenarios, Prometheus export.

ifeq ($(origin K6_CONFIG_MK), undefined)
K6_CONFIG_MK := 1

K6_VERSION_DEFAULT := 2.4.0
K6_VERSION ?= $(K6_VERSION_DEFAULT)
K6_IMAGE_DEFAULT := $(PROJECT_NAME)-k6:$(K6_VERSION)
K6_IMAGE ?= $(K6_IMAGE_DEFAULT)
K6_BROWSER_IMAGE_DEFAULT := $(PROJECT_NAME)-k6-browser:$(K6_VERSION)
K6_BROWSER_IMAGE ?= $(K6_BROWSER_IMAGE_DEFAULT)
K6_DOCKERFILE := $(RUN_DIR)/src/main/modules/k6/docker/Dockerfile
K6_BROWSER_DOCKERFILE := $(RUN_DIR)/src/main/modules/k6/docker/Dockerfile.browser
K6_DOCKER_CONTEXT := $(RUN_DIR)/src/main/modules/k6/docker
K6_DIR := $(RUN_DIR)/src/main/modules/k6
K6_SRC_DIR := $(K6_DIR)/src
K6_RESOURCES_DIR := $(K6_DIR)/resources
K6_RUN_STAMP := $(shell date +%Y%m%d-%H%M%S)
K6_REPORTS_DIR_DEFAULT = target/abcdesktop/$(VERSION)/k6/reports-$(K6_RUN_STAMP)
K6_REPORTS_DIR ?= $(K6_REPORTS_DIR_DEFAULT)
K6_REPORTS_PATH = $(if $(filter /%,$(K6_REPORTS_DIR)),$(K6_REPORTS_DIR),$(RUN_DIR)/$(K6_REPORTS_DIR))
K6_SCRIPT_DEFAULT := k6-api-pyos.js
K6_SCRIPT ?= $(K6_SCRIPT_DEFAULT)
K6_SCRIPT_NAME = $(basename $(notdir $(K6_SCRIPT)))
K6_BASE_URL_DEFAULT := http://localhost:30443
K6_BASE_URL ?= $(K6_BASE_URL_DEFAULT)
K6_SCENARIO_DEFAULT := smoke
K6_SCENARIO ?= $(K6_SCENARIO_DEFAULT)
K6_TARGET_DEFAULT := k6-api-pyos
K6_TARGET ?= $(K6_TARGET_DEFAULT)
K6_SCENARIOS_DEFAULT := smoke load stress spike
K6_SCENARIOS ?= $(K6_SCENARIOS_DEFAULT)
# Load multiplier applied to the VU targets of a scenario (1 = the profile as
# written, 0.25 = a quarter of the VUs). It scales VUs only, never durations, so a
# scaled-down soak is still a soak. Use it to fit a scenario on one workstation:
# `make k6-api-pyos K6_SCENARIO=stress K6_SCALE=0.25`. Use a decimal rather
# than 1/4.
K6_SCALE_DEFAULT := 1
K6_SCALE ?= $(K6_SCALE_DEFAULT)
# Empty uses the selected script's default; true/false overrides it for k6 HTTP requests.
K6_NO_CONNECTION_REUSE ?=
# Generated CSV path inside the k6 container. Override to use another mounted CSV.
K6_ACCOUNTS_CSV_DEFAULT := /accounts.csv
K6_ACCOUNTS_CSV ?= $(K6_ACCOUNTS_CSV_DEFAULT)
K6_ACCOUNTS_VOLUME = $(if $(filter $(K6_ACCOUNTS_CSV_DEFAULT),$(K6_ACCOUNTS_CSV)),--volume "$(ACCOUNTS_OUTPUT):/accounts.csv:ro")
# Application started inside the desktop after launchdesktop: firefox | libreoffice |
# gimp | console | none. The image comes from the deployment's own app catalog, so
# the value only names the app (its WM class). 'none' skips application steps.
K6_APP_DEFAULT := firefox
K6_APP ?= $(K6_APP_DEFAULT)
# Disable desktop creation for API-only tests; requires K6_APP=none.
K6_LAUNCH_DESKTOP_DEFAULT := true
K6_LAUNCH_DESKTOP ?= $(K6_LAUNCH_DESKTOP_DEFAULT)
K6_WS_HOLD_MS_DEFAULT := 10000
K6_WS_HOLD_MS ?= $(K6_WS_HOLD_MS_DEFAULT)
K6_WS_LEVEL_DEFAULT := transport
K6_WS_LEVEL ?= $(K6_WS_LEVEL_DEFAULT)
K6_WEBSOCKIFY_TIMEOUT_MS_DEFAULT := 10000
K6_WEBSOCKIFY_TIMEOUT_MS ?= $(K6_WEBSOCKIFY_TIMEOUT_MS_DEFAULT)
K6_BROWSER_VNC_WAIT_MS_DEFAULT := 180000
K6_BROWSER_VNC_WAIT_MS ?= $(K6_BROWSER_VNC_WAIT_MS_DEFAULT)
# URL passed to the application on its command line (empty: its default page).
K6_APP_URL_DEFAULT :=
K6_APP_URL ?= $(K6_APP_URL_DEFAULT)
# How long one iteration waits for the application to reach Running (ocrun is
# asynchronous; measured ~8s once the image is cached on the node).
K6_APP_WAIT_MS_DEFAULT := 30000
K6_APP_WAIT_MS ?= $(K6_APP_WAIT_MS_DEFAULT)
# Global budget shared by all teardown authentication and logout requests.
K6_CLEANUP_TIMEOUT_MS_DEFAULT := 300000
K6_CLEANUP_TIMEOUT_MS ?= $(K6_CLEANUP_TIMEOUT_MS_DEFAULT)
# true: force export (fails when Prometheus is unreachable), 
# false: never export,
# auto: probe K6_PROMETHEUS_HEALTH_URL at run time and log the decision.
K6_PROMETHEUS_DEFAULT := auto
K6_PROMETHEUS ?= $(K6_PROMETHEUS_DEFAULT)
K6_PROMETHEUS_URL_DEFAULT = http://127.0.0.1:$(PROMETHEUS_PORT)/api/v1/write
K6_PROMETHEUS_URL ?= $(K6_PROMETHEUS_URL_DEFAULT)
K6_PROMETHEUS_HEALTH_URL_DEFAULT = http://127.0.0.1:$(PROMETHEUS_PORT)/-/healthy
K6_PROMETHEUS_HEALTH_URL ?= $(K6_PROMETHEUS_HEALTH_URL_DEFAULT)
K6_PROMETHEUS_TREND_STATS_DEFAULT := p(95),p(99),min,max
K6_PROMETHEUS_TREND_STATS ?= $(K6_PROMETHEUS_TREND_STATS_DEFAULT)
# Prefix for Prometheus test IDs; replica campaigns add the deployment mode and replica count.
K6_TEST_CONTEXT_DEFAULT := standalone
K6_TEST_CONTEXT ?= $(K6_TEST_CONTEXT_DEFAULT)

# Used by the monitoring module (k6-prerequisites).
K6_MONITORING_PREREQUISITES := $(K6_DIR)/scripts/k6-monitoring-prerequisites.sh
K6_DASHBOARD_JSON_DEFAULT := src/main/modules/k6/resources/k6-prometheus-abcdesktop.json
K6_DASHBOARD_JSON ?= $(K6_DASHBOARD_JSON_DEFAULT)
K6_DASHBOARD_JSON_PATH = $(if $(filter /%,$(K6_DASHBOARD_JSON)),$(K6_DASHBOARD_JSON),$(RUN_DIR)/$(K6_DASHBOARD_JSON))
K6_CAMPAIGN_PREFLIGHT := $(K6_DIR)/scripts/k6-campaign-preflight.sh

K6_BASE = docker run --rm -i \
	--user "$$(id -u):$$(id -g)" \
	--network host \
	--volume "$(K6_SRC_DIR):/scripts:ro" \
	--volume "$(K6_RESOURCES_DIR):/resources:ro" \
	$(K6_ACCOUNTS_VOLUME) \
	--volume "$(K6_REPORTS_PATH):/reports" \
	--env "BASE_URL=$(K6_BASE_URL)" \
	--env "SCENARIO=$(K6_SCENARIO)" \
	--env "SCALE=$(K6_SCALE)" \
	$(if $(strip $(K6_NO_CONNECTION_REUSE)),--env "K6_NO_CONNECTION_REUSE=$(K6_NO_CONNECTION_REUSE)") \
	--env "ACCOUNTS_CSV=$(K6_ACCOUNTS_CSV)" \
	--env "ACCOUNT_TYPE=$(ACCOUNT_TYPE)" \
	--env "APP=$(K6_APP)" \
	--env "LAUNCH_DESKTOP=$(K6_LAUNCH_DESKTOP)" \
	--env "WS_HOLD_MS=$(K6_WS_HOLD_MS)" \
	--env "WS_LEVEL=$(K6_WS_LEVEL)" \
	--env "WEBSOCKIFY_TIMEOUT_MS=$(K6_WEBSOCKIFY_TIMEOUT_MS)" \
	--env "BROWSER_VNC_WAIT_MS=$(K6_BROWSER_VNC_WAIT_MS)" \
	--env "APP_URL=$(K6_APP_URL)" \
	--env "APP_WAIT_MS=$(K6_APP_WAIT_MS)" \
	--env "CLEANUP_TIMEOUT_MS=$(K6_CLEANUP_TIMEOUT_MS)"

K6 = $(K6_BASE) \
	$(K6_IMAGE)

K6_WITH_PROM = $(K6_BASE) \
	--env "K6_PROMETHEUS_RW_SERVER_URL=$(K6_PROMETHEUS_URL)" \
	--env "K6_PROMETHEUS_RW_TREND_STATS=$(K6_PROMETHEUS_TREND_STATS)" \
	$(K6_IMAGE)

# Arguments shared by both k6 run branches; $$STAMP is the recipe's shell stamp.
K6_RUN_ARGS = --summary-export "/reports/summary-$(K6_SCRIPT_NAME)-$(K6_SCENARIO)-$$STAMP.json" \
	"/scripts/$(K6_SCRIPT)"

endif # End of multiple inclusion protection
