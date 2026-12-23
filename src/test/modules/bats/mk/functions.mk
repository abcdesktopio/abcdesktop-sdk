# Argument: image tag.
define fn_bats_image_build
$(DOCKER_CLI) build --tag "$(1)" \
	--file "$(BATS_TEST_DOCKERFILE)" "$(BATS_TEST_DIR)"
endef

# Arguments: image, extra Docker options, command.
define fn_bats_run
$(DOCKER_CLI) run --rm --network none --user "$$(id -u):$$(id -g)" \
	--volume "$(RUN_DIR):/workspace/project:ro" \
	--workdir /workspace/project $(2) \
	"$(1)" $(3)
endef

# Arguments: module name, Allure parent suite, optional Bats test directory.
define fn_bats_report_command
sh -c 'mkdir -p "/tmp/$(1)-bats" || exit $$?; \
	bats --formatter tap --report-formatter junit --output "/tmp/$(1)-bats" "$(if $(strip $(3)),$(3),src/test/modules/$(1)/bats)"; \
	status=$$?; \
	node "$(BATS_TEST_CONVERTER)" "/tmp/$(1)-bats/report.xml" /results "$(2)" || exit $$?; \
	exit $$status'
endef

# Arguments: module, Bats image, Allure report directory.
define fn_module_bats
	@test -n "$(strip $(3))" && test "$(abspath $(3))" != / || \
		{ echo "Invalid $(1) Bats Allure report directory" >&2; exit 1; }
	@mkdir -p "$(abspath $(3))"
	@rm -rf -- "$(abspath $(3))/allure-results"
	@$(call fn_bats_image_build,$(2))
	@mkdir -p "$(abspath $(3))/allure-results"
	@$(call fn_bats_run,$(2),--volume "$(abspath $(3))/allure-results:/results",\
		$(call fn_bats_report_command,$(1),$(1)))
endef

# Arguments: module, Allure report directory.
define fn_module_bats_report
	+@if [ -n "$(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))" ]; then \
		echo "Would run $(1) Bats tests and generate Allure reports"; exit 0; \
	fi; \
	set -eu; \
	test -n "$(strip $(2))" && test "$(abspath $(2))" != / || \
		{ echo "Invalid $(1) Allure report directory" >&2; exit 1; }; \
	mkdir -p "$(abspath $(2))"; \
	rm -rf -- "$(abspath $(2))/allure-results"; \
	test_status=0; report_status=0; \
	$(MAKE) --no-print-directory test-$(1)-bats || test_status=$$?; \
	set -- "$(abspath $(2))/allure-results/"*-result.json; \
	if [ -f "$$1" ]; then \
		$(MAKE) --no-print-directory -k test-allure-report ALLURE_REPORT_DIR="$(abspath $(2))" || report_status=$$?; \
	else \
		echo "$(1) tests produced no Allure results; reports were not generated" >&2; \
		report_status=1; \
	fi; \
	if [ $$test_status -ne 0 ] || [ $$report_status -ne 0 ]; then \
		echo "$(1) tests or Allure reports failed" >&2; exit 1; \
	fi
endef

# Delete only the module's default report directory; never follow its parents.
define fn_module_test_clean
	@set -eu; \
	for path in "$(RUN_DIR)/target" "$(RUN_DIR)/target/test" "$(RUN_DIR)/target/test/$(1)"; do \
		if [ -L "$$path" ]; then \
			echo "Refusing to clean through symlink: $$path" >&2; exit 1; \
		fi; \
	done; \
	rm -rf -- "$(RUN_DIR)/target/test/$(1)"
endef
