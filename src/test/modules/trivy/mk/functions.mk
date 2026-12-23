define fn_trivy_render
	$(DOCKER_CLI) run --rm $(TRIVY_RUN_OPTIONS) \
		-e TRIVY_CACHE_DIR=/cache \
		-v "$(TRIVY_CACHE_DIR)":/cache \
		-v "$(strip $(1))":/target \
		-v "$(TRIVY_REPORT_TEMPLATE)":/template/custom-html.tpl:ro \
		--entrypoint sh "$(TRIVY_IMAGE)" -c '\
			prefix=$$1; scanners=$$2; \
			for format in table template; do \
				case "$$format" in \
					table) trivy convert -f table --scanners "$$scanners" -o "/target/$$prefix.txt" "/target/$$prefix.json" ;; \
					template) trivy convert -f template -t @/template/custom-html.tpl -o "/target/$$prefix.html" "/target/$$prefix.json" ;; \
				esac || exit $$?; \
			done' sh "$(strip $(2))" "$(strip $(3))"
endef

# Arguments: extra Docker options, scan mode, target, report prefix, report
# directory, and optional scanners, severity, and full-scan exit code.
define fn_trivy_scan
	$(DOCKER_CLI) run --rm $(TRIVY_SCAN_RUN_OPTIONS) $(strip $(1)) \
		-e BASE_DIR=/project \
		-e TRIVY_CACHE_DIR=/cache \
		-e TRIVY_SKIP_DB_UPDATE=true \
		-e TRIVY_SCANNERS="$(if $(strip $(6)),$(strip $(6)),$(TRIVY_SCANNERS))" \
		-e TRIVY_SEVERITY="$(if $(strip $(7)),$(strip $(7)),$(TRIVY_SEVERITY))" \
		-e TRIVY_FULL_SCAN_EXIT_CODE="$(if $(strip $(8)),$(strip $(8)),$(TRIVY_FULL_SCAN_EXIT_CODE))" \
		-v "$(TRIVY_CACHE_DIR)":/cache \
		-v "$(strip $(5))":/target \
		-v "$(TRIVY_REPORT_TEMPLATE)":/template/custom-html.tpl:ro \
		-v "$(TRIVY_COMMON_SHELL_LIB_DIR)":/project/src/test/scripts/shell/common:ro \
		-v "$(TRIVY_SCAN_SCRIPT)":/scripts/trivy-scan.sh:ro \
		--entrypoint sh "$(TRIVY_IMAGE)" /scripts/trivy-scan.sh \
		$(strip $(2)) "$(strip $(3))" "$(strip $(4))"
endef

define fn_trivy_report_summary
	$(call log_info,"Reports saved to:"); \
	$(foreach report,$(strip $(2)),$(foreach extension,txt json html,$(call log_info,"  - $(patsubst $(RUN_DIR)/%,%,$(strip $(1)))/$(report).$(extension)"); ))
endef

define fn_trivy_report_result
	if [ $$status -eq 0 ]; then \
		$(call log_success,"$(strip $(1)): no vulnerabilities found"); \
	elif [ $$status -eq 1 ]; then \
		$(call log_error,"$(strip $(1)): vulnerabilities found"); \
	else \
		$(call log_error,"$(strip $(1)): scan error (exit code $$status)"); \
	fi;
endef

# Arguments: report prefix, report directory.
define fn_module_image_clear_reports
	for suffix in json txt html; do \
		rm -f -- "$(2)/$(1).$$suffix" "$(2)/$(1)-ignore-unfixed.$$suffix"; \
	done;
endef

# Arguments: image, report prefix, report directory.
define fn_module_image_scan
	$(call fn_module_image_clear_reports,$(2),$(3)) \
	if $(DOCKER_CLI) image save --output "$$image_archive" "$(1)"; then \
		if $(call fn_trivy_scan,-v "$$image_archive":/image/image.tar:ro,image-archive,/image/image.tar,$(2),$(3)); then \
			status=0; \
		else status=$$?; fi; \
		reports_ready=1; \
		for suffix in json txt html; do \
			if [ ! -s "$(3)/$(2).$$suffix" ] || [ ! -s "$(3)/$(2)-ignore-unfixed.$$suffix" ]; then \
				reports_ready=0; \
			fi; \
		done; \
		if [ $$reports_ready -eq 1 ]; then \
			$(call fn_trivy_report_summary,$(3),$(2) $(2)-ignore-unfixed) \
		else \
			$(call log_error,"Incomplete Trivy reports for $(2)"); status=2; \
		fi; \
	else \
		$(call log_error,"Could not save image $(1)"); status=2; \
	fi; \
	$(call fn_trivy_report_result,$(2) Trivy scan) \
	if [ $$status -ne 0 ]; then overall_status=1; fi;
endef
