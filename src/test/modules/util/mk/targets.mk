ifeq ($(origin UTIL_TEST_TARGETS_MK), undefined)
UTIL_TEST_TARGETS_MK := 1

UTIL_HADOLINT_REPORT_DIR ?= $(RUN_DIR)/target/test/util/hadolint
UTIL_TRIVY_REPORT_DIR ?= $(RUN_DIR)/target/test/util/trivy
UTIL_BATS_IMAGE ?= $(BATS_TEST_IMAGE)
UTIL_BATS_ALLURE_REPORT_DIR ?= $(RUN_DIR)/target/test/util/allure/bats

$(eval $(call fn_audit_allure,util,bats,Bats,$$(UTIL_BATS_ALLURE_REPORT_DIR)))
$(eval $(call fn_audit_checks,util,$$(UTIL_HADOLINT_REPORT_DIR),$$(UTIL_TRIVY_REPORT_DIR)))

.PHONY: test-util-all
test-util-all: ## Run utility reports, image lint and vulnerability scan
	+@$(MAKE) --no-print-directory -k test-util-report test-util-lint test-util-scan

.PHONY: test-util-bats
test-util-bats: ## Run utility Bats tests and produce Allure results
	$(call fn_module_bats,util,$(UTIL_BATS_IMAGE),$(UTIL_BATS_ALLURE_REPORT_DIR))

.PHONY: test-util-report
test-util-report: ## Run utility Bats tests and generate Allure reports
	$(call fn_module_bats_report,util,$(UTIL_BATS_ALLURE_REPORT_DIR))

.PHONY: test-util-clean
test-util-clean: ## Remove default utility test reports
	$(call fn_module_test_clean,util)

.PHONY: test-util-lint
test-util-lint: test-hadolint-image test-trivy-image ## Lint the YAML and Node utility Dockerfiles
	@test -n "$(strip $(UTIL_HADOLINT_REPORT_DIR))" && test "$(abspath $(UTIL_HADOLINT_REPORT_DIR))" != / || \
		{ echo "Invalid utility Hadolint report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(UTIL_HADOLINT_REPORT_DIR))" "$(TRIVY_CACHE_DIR)"
	@overall_status=0; \
	$(call fn_module_image_lint,$(YQ_DOCKERFILE),util-yq,$(abspath $(UTIL_HADOLINT_REPORT_DIR)),src/main/modules/util/docker/Dockerfile.yq) \
	$(call fn_module_image_lint,$(NODE_DOCKERFILE),util-node,$(abspath $(UTIL_HADOLINT_REPORT_DIR)),src/main/modules/util/docker/Dockerfile.node) \
	exit $$overall_status

.PHONY: test-util-scan
test-util-scan: test-trivy-image $(TRIVY_DB_DEPS) ## Scan the YAML and Node utility images
	@test -n "$(strip $(UTIL_TRIVY_REPORT_DIR))" && test "$(abspath $(UTIL_TRIVY_REPORT_DIR))" != / || \
		{ echo "Invalid utility Trivy report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(UTIL_TRIVY_REPORT_DIR))"
	+@if [ -n "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		echo "Would build and scan the utility images"; exit 0; \
	fi; \
	set -eu; \
	$(call fn_module_image_clear_reports,util-yq,$(abspath $(UTIL_TRIVY_REPORT_DIR))) \
	$(call fn_module_image_clear_reports,util-node,$(abspath $(UTIL_TRIVY_REPORT_DIR))) \
	image_archive=$$(mktemp "$(abspath $(UTIL_TRIVY_REPORT_DIR))/.image.XXXXXX"); \
	trap 'rm -f -- "$$image_archive"' EXIT; overall_status=0; \
	for tool in yq node; do \
		case "$$tool" in \
			yq) image="$(YQ_IMAGE)" ;; \
			node) image="$(NODE_IMAGE)" ;; \
		esac; \
		prefix="util-$$tool"; \
		if ! $(MAKE) --no-print-directory "util-$$tool-image"; then \
			echo "Could not build utility image: $$image" >&2; overall_status=1; continue; \
		fi; \
		$(call fn_module_image_scan,$$image,$$prefix,$(abspath $(UTIL_TRIVY_REPORT_DIR))) \
	done; \
	exit $$overall_status
endif
