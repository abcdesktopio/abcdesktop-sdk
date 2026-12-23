# DOC_BEGIN
# Shared network/port-forward primitives for Makefiles.

# Fine-grained building blocks (tool checks, port validation, ss/ps listener
# inspection, terminal launch verification) used by the core and monitoring
# packages. Success/failure snippets are passed by VARIABLE NAME ($3 of
# wait_for_listener) to avoid commas splitting $(call) arguments.

# Usage:
#   $(call require_cmds,ss ps kubectl gnome-terminal)
#   $(call require_graphical_session)
#   $(call validate_port,$(GRAFANA_PORT),GRAFANA_PORT)
#   $(call check_port_free,$(PROMETHEUS_PORT))
#   $(call stop_listeners_on_port,$(LOCAL_PORT))
#   $(call wait_for_listener,$(LOCAL_PORT),$(ROUTER_WAIT_PATTERN),ROUTER_FORWARD_SUCCESS)
#   $(call stop_matching_listeners,$(LOCAL_PORT),$(ROUTER_STOP_PATTERNS))
# DOC_END

ifeq ($(origin NET_MK), undefined)
NET_MK := $(COMMON_PACKAGE)/net.mk

# Check that every command exists; $1: space-separated commands.
define require_cmds
	for cmd in $1; do \
		command -v "$$cmd" >/dev/null || { echo "$$cmd is required" >&2; exit 1; }; \
	done
endef

define require_graphical_session
	if [ -z "$$DISPLAY$$WAYLAND_DISPLAY" ]; then \
		echo "A graphical session is required for gnome-terminal" >&2; exit 1; \
	fi
endef

# Open "kubectl port-forward" in a new terminal.
# $1 namespace; $2 bind address; $3 service; $4 local port; $5 remote port.
# $6 optional kubectl global options; existing callers retain their context.
define open_terminal_forward
	gnome-terminal -- \
		kubectl $6 --namespace "$1" port-forward \
		--address "$2" \
		"service/$3" "$4:$5" \
		|| { echo "Unable to open gnome-terminal" >&2; exit 1; }
endef

# $1: port value; $2: port variable name (used in error messages).
define validate_port
	case "$1" in \
		''|*[!0-9]*) echo "$2 must be a port number" >&2; exit 1 ;; \
	esac; \
	if [ "$1" -lt 1 ] || [ "$1" -gt 65535 ]; then \
		echo "$2 must be between 1 and 65535" >&2; exit 1; \
	fi
endef

# Fail when something already listens on $1 (no process is stopped).
define check_port_free
	listeners=$$(ss -H -ltn 'sport = :$1') || { echo "Unable to inspect port $1" >&2; exit 1; }; \
	if [ -n "$$listeners" ]; then \
		echo "Port $1 is already in use; no process was stopped" >&2; exit 1; \
	fi
endef

# Stop every listener on $1, then wait until the port is free.
define stop_listeners_on_port
	listeners=$$(ss -H -ltnp 'sport = :$1') || { echo "Unable to inspect port $1" >&2; exit 1; }; \
	if [ -n "$$listeners" ]; then \
		if ! printf '%s\n' "$$listeners" | awk 'index($$0, "pid=") == 0 { exit 1 }'; then \
			echo "Cannot identify every listener on port $1; no process was stopped" >&2; exit 1; \
		fi; \
		pids=$$(printf '%s\n' "$$listeners" | grep -oE 'pid=[0-9]+' | cut -d= -f2 | sort -u); \
		for pid in $$pids; do \
			$(call log_info,"Stopping port $1 listener PID $$pid"); \
			kill -TERM "$$pid" || { echo "Unable to stop PID $$pid" >&2; exit 1; }; \
		done; \
	fi; \
	for attempt in 1 2 3 4 5; do \
		listeners=$$(ss -H -ltnp 'sport = :$1') || { echo "Unable to inspect port $1" >&2; exit 1; }; \
		[ -z "$$listeners" ] && break; \
		sleep 1; \
	done; \
	if [ -n "$$listeners" ]; then \
		echo "Port $1 is still occupied; port-forward was not started" >&2; exit 1; \
	fi
endef

# Poll up to 10 times for a listener on $1 whose command line matches the
# case pattern $2; on match run the variable $($3) and exit 0.
define wait_for_listener
	for attempt in 1 2 3 4 5 6 7 8 9 10; do \
		listeners=$$(ss -H -ltnp 'sport = :$1') || { echo "Unable to inspect port $1" >&2; exit 1; }; \
		pids=$$(printf '%s\n' "$$listeners" | grep -oE 'pid=[0-9]+' | cut -d= -f2 | sort -u); \
		for pid in $$pids; do \
			args=$$(ps -p "$$pid" -o args=) || continue; \
			case "$$args" in \
				$2) \
					$($3); exit 0 ;; \
			esac; \
		done; \
		sleep 1; \
	done
endef

# Stop listeners on $1 whose command line matches the case patterns $2;
# listeners from other processes are left alone.
define stop_matching_listeners
	listeners=$$(ss -H -ltnp 'sport = :$1') || { echo "Unable to inspect port $1" >&2; exit 1; }; \
	if [ -n "$$listeners" ] && ! printf '%s\n' "$$listeners" | awk 'index($$0, "pid=") == 0 { exit 1 }'; then \
		echo "Cannot identify every listener on port $1; no process was stopped" >&2; exit 1; \
	fi; \
	pids=$$(printf '%s\n' "$$listeners" | grep -oE 'pid=[0-9]+' | cut -d= -f2 | sort -u); \
	for pid in $$pids; do \
		args=$$(ps -p "$$pid" -o args=) || { echo "Unable to inspect PID $$pid" >&2; exit 1; }; \
		case "$$args" in \
			$2) \
				$(call log_info,"Stopping router port-forward on port $1 (PID $$pid)"); \
				kill -TERM "$$pid" || { echo "Unable to stop PID $$pid" >&2; exit 1; }; \
				for attempt in 1 2 3 4 5; do \
					listeners=$$(ss -H -ltnp 'sport = :$1') || { echo "Unable to inspect port $1" >&2; exit 1; }; \
					case "$$listeners" in *"pid=$$pid,"*) sleep 1 ;; *) break ;; esac; \
				done; \
				case "$$listeners" in *"pid=$$pid,"*) echo "PID $$pid is still listening on port $1" >&2; exit 1 ;; esac ;; \
		esac; \
	done
endef

endif # End of multiple inclusion protection
