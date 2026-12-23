define fn_hadolint_scan
$(DOCKER_CLI) run --rm $(HADOLINT_RUN_OPTIONS) \
	-e BASE_DIR=/project \
	-v "$(strip $(4))":/target \
	-v "$(strip $(1))":/input/Dockerfile:ro \
	$(if $(strip $(2)),-v "$(strip $(2))":/input/hadolint.yaml:ro) \
	-v "$(HADOLINT_COMMON_SHELL_LIB_DIR)":/project/src/test/scripts/shell/common:ro \
	-v "$(HADOLINT_SCAN_SCRIPT)":/scripts/hadolint-scan.sh:ro \
	--entrypoint sh "$(HADOLINT_IMAGE)" \
	/scripts/hadolint-scan.sh /input/Dockerfile "$(if $(strip $(2)),/input/hadolint.yaml)" "/target/$(strip $(3))" "$(if $(strip $(5)),$(strip $(5)),$(HADOLINT_FAILURE_THRESHOLD))"
endef

# Arguments: Dockerfile, optional config, report prefix, report directory,
# artifact name, and optional failure threshold.
define fn_hadolint_reports
	hadolint_status=0; reports_status=0; reports_ready=0; hadolint_workdir=; \
	if rm -f "$(strip $(4))/$(strip $(3))-raw.json" \
		"$(strip $(4))/$(strip $(3)).json" "$(strip $(4))/$(strip $(3)).txt" \
		"$(strip $(4))/$(strip $(3)).html"; then :; \
	else reports_status=2; $(call log_error,"Could not remove previous Hadolint reports"); fi; \
	if [ $$reports_status -eq 0 ]; then \
		if hadolint_workdir=$$(mktemp -d "$(strip $(4))/.$(strip $(3)).XXXXXX"); then :; \
		else reports_status=2; $(call log_error,"Could not create Hadolint report staging directory"); fi; \
	fi; \
	if [ $$reports_status -eq 0 ]; then \
		if $(call fn_hadolint_scan,$(strip $(1)),$(strip $(2)),$(strip $(3))-raw.json,$$hadolint_workdir,$(strip $(6))); then \
			hadolint_status=0; \
		else hadolint_status=$$?; fi; \
		$(call log_info,"Hadolint scan exit code $$hadolint_status"); \
		case $$hadolint_status in \
			0|1) ;; \
			*) reports_status=2; $(call log_error,"Hadolint scan execution failed with exit code $$hadolint_status");; \
		esac; \
	fi; \
	if [ $$reports_status -eq 0 ] && [ ! -s "$$hadolint_workdir/$(strip $(3))-raw.json" ]; then \
		reports_status=2; $(call log_error,"Hadolint raw JSON is missing or empty"); \
	fi; \
	if [ $$reports_status -eq 0 ]; then \
		if $(DOCKER_CLI) run --rm $(HADOLINT_RUN_OPTIONS) \
			-v "$$hadolint_workdir":/target \
			-v "$(HADOLINT_FILTER)":/filters/to-trivy.jq:ro \
			"$(HADOLINT_JQ_IMAGE)" --exit-status \
			--arg target "$(strip $(5))" \
			-f /filters/to-trivy.jq "/target/$(strip $(3))-raw.json" \
			> "$$hadolint_workdir/$(strip $(3)).json"; then :; \
		else conversion_status=$$?; reports_status=2; $(call log_error,"Hadolint JSON conversion failed with exit code $$conversion_status"); fi; \
	fi; \
	if [ $$reports_status -eq 0 ]; then \
		if $(call fn_trivy_render,$$hadolint_workdir,$(strip $(3)),misconfig); then :; \
		else conversion_status=$$?; reports_status=2; $(call log_error,"Hadolint report rendering failed with exit code $$conversion_status"); fi; \
	fi; \
	if [ $$reports_status -eq 0 ]; then \
		if [ -s "$$hadolint_workdir/$(strip $(3)).json" ] && \
			[ -s "$$hadolint_workdir/$(strip $(3)).txt" ] && \
			[ -s "$$hadolint_workdir/$(strip $(3)).html" ]; then \
			if mv "$$hadolint_workdir/$(strip $(3)).json" \
				"$$hadolint_workdir/$(strip $(3)).txt" \
				"$$hadolint_workdir/$(strip $(3)).html" "$(strip $(4))/"; then \
				reports_ready=1; \
			else reports_status=2; $(call log_error,"Could not publish Hadolint reports"); fi; \
		else reports_status=2; $(call log_error,"Hadolint conversion produced incomplete reports"); fi; \
	fi; \
	if [ -n "$$hadolint_workdir" ]; then \
		if [ -f "$$hadolint_workdir/$(strip $(3))-raw.json" ]; then \
			if mv "$$hadolint_workdir/$(strip $(3))-raw.json" "$(strip $(4))/"; then \
				$(call log_info,"Raw Hadolint output retained: $(strip $(4))/$(strip $(3))-raw.json"); \
			else reports_status=2; $(call log_error,"Could not retain raw Hadolint output"); fi; \
		fi; \
		if rm -rf "$$hadolint_workdir"; then :; \
		else reports_status=2; $(call log_error,"Could not clean Hadolint staging directory"); fi; \
	fi; \
	status=$$hadolint_status; \
	if [ $$reports_status -ne 0 ]; then \
		status=2; reports_ready=0; \
		if rm -f "$(strip $(4))/$(strip $(3)).json" "$(strip $(4))/$(strip $(3)).txt" "$(strip $(4))/$(strip $(3)).html"; then :; \
		else $(call log_error,"Could not remove incomplete Hadolint reports"); fi; \
	fi
endef

define fn_hadolint_report_summary
	if [ "$${reports_ready:-0}" -eq 1 ]; then \
		$(call log_info,"Reports saved to:"); \
		$(foreach extension,txt json html,$(call log_info,"  - $(patsubst $(RUN_DIR)/%,%,$(strip $(1)))/$(strip $(2)).$(extension)"); ) \
	fi;
endef

define fn_hadolint_report_result
	if [ $$status -eq 0 ]; then \
		$(call log_success,"$(1): no issues above threshold"); \
	elif [ $$status -eq 1 ]; then \
		$(call log_error,"$(1): issues found"); \
	else \
		$(call log_error,"$(1): scan or report generation error (exit code $$status)"); \
	fi;
endef

# Callers initialize overall_status and create the report directory.
define fn_module_image_lint
	$(call fn_hadolint_reports,$(1),,$(2),$(3),$(4),$(HADOLINT_FAILURE_THRESHOLD)); \
	$(call fn_hadolint_report_summary,$(3),$(2)) \
	$(call fn_hadolint_report_result,$(2) Dockerfile Hadolint) \
	if [ $$status -ne 0 ]; then overall_status=1; fi;
endef
