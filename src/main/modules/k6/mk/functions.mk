define validate-k6-prometheus
	@case "$(K6_PROMETHEUS)" in \
		true|false|auto) ;; \
		*) { $(call log_error,"K6_PROMETHEUS must be true/false/auto"); } >&2; exit 1 ;; \
	esac
endef

define validate-k6-ws-level
	@case "$(notdir $(K6_SCRIPT))" in \
		k6-ws-terminals.js|k6-ws-sound.js|k6-ws-microphone.js|k6-ws-gamepad.js) \
			case "$(K6_WS_LEVEL)" in \
				transport) ;; \
				functional) { $(call log_error,"K6_WS_LEVEL=functional is not implemented"); } >&2; exit 1 ;; \
				*) { $(call log_error,"K6_WS_LEVEL must be transport or functional"); } >&2; exit 1 ;; \
			esac ;; \
	esac
endef

# Shell snippet resolving the shell variable `prometheus` to true or false,
# from K6_PROMETHEUS (auto probes the health endpoint and logs the decision).
define resolve-k6-prometheus
	prometheus=false; \
	if [ "$(K6_PROMETHEUS)" != false ]; then \
		if curl -fsS -m 3 "$(K6_PROMETHEUS_HEALTH_URL)" >/dev/null 2>&1; then \
			prometheus=true; \
			$(call log_info,"Prometheus reachable at $(K6_PROMETHEUS_HEALTH_URL): export enabled"); \
		elif [ "$(K6_PROMETHEUS)" = true ]; then \
			{ $(call log_error,"K6_PROMETHEUS=true but Prometheus is not reachable at $(K6_PROMETHEUS_HEALTH_URL)"); } >&2; exit 1; \
		else \
			{ $(call log_warn,"Prometheus not reachable at $(K6_PROMETHEUS_HEALTH_URL): export disabled"); } >&2; \
		fi; \
	fi
endef
