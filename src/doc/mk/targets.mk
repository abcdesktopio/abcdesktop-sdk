# Documentation build and preview targets.
ifeq ($(origin DOCS_TARGETS_MK), undefined)
DOCS_TARGETS_MK := 1

.PHONY: docs-check
docs-check:
ifneq ($(words $(DOCS_TOOL)),1)
	@{ $(call log_error,"DOCS_TOOL must be zensical or mkdocs"); } >&2; exit 1
else ifeq ($(filter zensical mkdocs,$(DOCS_TOOL)),)
	@{ $(call log_error,"DOCS_TOOL must be zensical or mkdocs"); } >&2; exit 1
endif
ifneq ($(words $(DOCS_PULL)),1)
	@{ $(call log_error,"DOCS_PULL must be 0 or 1"); } >&2; exit 1
else ifeq ($(filter 0 1,$(DOCS_PULL)),)
	@{ $(call log_error,"DOCS_PULL must be 0 or 1"); } >&2; exit 1
endif

.PHONY: docs-image
docs-image: docs-check ## Build the selected documentation image
	@$(call log_start,"Building $(DOCS_TOOL) documentation image..."); \
	if docker build $(if $(filter 1,$(DOCS_PULL)),--pull) $(DOCS_BUILD_ARGS) --tag "$(DOCS_IMAGE)" \
		--file "$(DOCS_SRC)/docker/Dockerfile.$(DOCS_TOOL)" "$(DOCS_SRC)/docker"; then \
		$(call log_success,"Documentation image built: $(DOCS_IMAGE)"); \
	else \
		status=$$?; \
		{ $(call log_error,"Failed to build $(DOCS_TOOL) documentation image"); } >&2; \
		exit $$status; \
	fi

.PHONY: docs-stage
docs-stage: docs-check
	@set -e; \
	if [ -z "$(strip $(DOCS_OUT))" ]; then \
		{ $(call log_error,"DOCS_OUT must not be empty or resolve to /"); } >&2; exit 1; \
	fi; \
	out=$$(realpath -m -- "$(DOCS_OUT_PATH)") || \
		{ $(call log_error,"Unable to resolve DOCS_OUT"); exit 1; } >&2; \
	if [ "$$out" = / ]; then \
		{ $(call log_error,"DOCS_OUT must not be empty or resolve to /"); } >&2; exit 1; \
	fi; \
	mkdir -p "$(DOCS_OUT_PATH)/.cache" "$(DOCS_OUT_PATH)/site"

.PHONY: docs-build
docs-build: docs-image docs-stage ## Build the documentation site with strict validation
	@$(call log_start,"Building documentation with $(DOCS_TOOL)..."); \
	if $(DOCS_RUN) --network none "$(DOCS_IMAGE)" build --strict -f mkdocs.yml; then \
		$(call log_success,"Documentation site: $(DOCS_OUT_PATH)/site/index.html"); \
	else \
		status=$$?; \
		{ $(call log_error,"Documentation build failed with $(DOCS_TOOL)"); } >&2; \
		exit $$status; \
	fi

.PHONY: docs-serve
docs-serve: docs-image docs-stage ## Serve the documentation in a terminal
	@$(call require_cmds,ss curl docker gnome-terminal); \
	$(call require_graphical_session); \
	port="$(DOCS_PORT)"; \
	case "$$port" in \
		''|*[!0-9]*) { $(call log_error,"DOCS_PORT must be a port number between 1 and 65535"); } >&2; exit 1 ;; \
	esac; \
	port=$$(printf '%s' "$$port" | sed 's/^0*//'); \
	if [ -z "$$port" ] || [ $${#port} -gt 5 ] || [ "$$port" -gt 65535 ]; then \
		{ $(call log_error,"DOCS_PORT must be a port number between 1 and 65535"); } >&2; exit 1; \
	fi; \
	while :; do \
		listeners=$$(ss -H -ltn "sport = :$$port") || \
			{ $(call log_error,"Unable to inspect port $$port"); exit 1; } >&2; \
		if [ -z "$$listeners" ]; then break; fi; \
		if [ "$$port" -eq 65535 ]; then \
			{ $(call log_error,"No available documentation port at or above $(DOCS_PORT)"); } >&2; exit 1; \
		fi; \
		port=$$((port + 1)); \
	done; \
	container="abcdesktop-docs-$$port-$$$$"; \
	$(call log_start,"Starting documentation server on port $$port..."); \
	gnome-terminal --title "abcdesktop-sdk documentation ($$port)" -- \
		$(DOCS_RUN) --name "$$container" --publish "127.0.0.1:$$port:8000" \
		"$(DOCS_IMAGE)" serve --dev-addr=0.0.0.0:8000 -f mkdocs.yml || \
		{ $(call log_error,"Unable to open documentation terminal"); exit 1; } >&2; \
	for attempt in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do \
		running=$$(docker inspect --format '{{.State.Running}}' "$$container" 2>/dev/null) || running=false; \
		if [ "$$running" = true ] && \
			curl --noproxy '*' --fail --silent --max-time 1 "http://127.0.0.1:$$port/" >/dev/null 2>&1; then \
			$(call log_success,"Documentation server: http://127.0.0.1:$$port/"); \
			exit 0; \
		fi; \
		sleep 1; \
	done; \
	if running=$$(docker inspect --format '{{.State.Running}}' "$$container" 2>/dev/null); then \
		if [ "$$running" = true ]; then \
			if docker stop "$$container" >/dev/null; then \
				$(call log_info,"Stopped documentation container $$container after startup timeout"); \
			else \
				{ $(call log_error,"Failed to stop documentation container $$container"); } >&2; \
			fi; \
		fi; \
	else \
		{ $(call log_warn,"Could not inspect documentation container $$container; it may not have started or may have exited"); } >&2; \
	fi; \
	{ $(call log_error,"Documentation server did not start on port $$port; check the terminal"); } >&2; \
	exit 1

.PHONY: docs-clean
docs-clean: ## Remove the default generated documentation and caches
	@set -eu; \
	for path in "$(RUN_DIR)/target" "$(RUN_DIR)/target/doc"; do \
		if [ -L "$$path" ]; then \
			{ $(call log_error,"Refusing to clean through symlink: $$path"); } >&2; exit 1; \
		fi; \
	done; \
	rm -rf -- "$(RUN_DIR)/target/doc"; \
	$(call log_success,"Generated documentation cleaned")

endif
