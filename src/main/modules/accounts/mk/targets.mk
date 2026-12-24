ifeq ($(origin ACCOUNTS_TARGETS_MK), undefined)
ACCOUNTS_TARGETS_MK := 1

.PHONY: accounts-build
accounts-build: ## Build the Python image with Accounts dependencies
	@$(call log_start,"Building Accounts Python image $(ACCOUNTS_IMAGE)..."); \
	if docker build --pull \
		--build-arg "PYTHON_VERSION=$(PYTHON_VERSION)" \
		--tag "$(ACCOUNTS_IMAGE)" \
		--file "$(ACCOUNTS_DOCKERFILE)" "$(ACCOUNTS_DOCKER_CONTEXT)"; then \
		$(call log_success,"Accounts Python image built: $(ACCOUNTS_IMAGE)"); \
	else \
		status=$$?; \
		{ $(call log_error,"Failed to build Accounts Python image $(ACCOUNTS_IMAGE)"); } >&2; \
		exit $$status; \
	fi

.PHONY: accounts
accounts: ## Generate target/accounts.csv for ACCOUNT_TYPE
	@set -e; \
	$(call log_start,"Generating Accounts CSV..."); \
	output="$(ACCOUNTS_OUTPUT)"; \
	output_dir=$$(dirname "$$output"); \
	mkdir -p "$$output_dir"; \
	output_path=$$(cd "$$output_dir" && pwd)/$$(basename "$$output"); \
	display_dir=$$(realpath --relative-to="$(RUN_DIR)" -- "$$output_dir") || \
		{ $(call log_error,"Unable to resolve Accounts CSV path"); exit 1; } >&2; \
	if ! docker image inspect "$(ACCOUNTS_IMAGE)" >/dev/null 2>&1; then \
		$(call log_info,"Building $(ACCOUNTS_IMAGE) from src/main/modules/accounts/docker/Dockerfile.python"); \
		$(MAKE) --no-print-directory accounts-build || exit $$?; \
	fi; \
	output_tmp="$$output_path.tmp.$$$$"; \
	touch "$$output_tmp"; \
	trap 'rm -f "$$output_tmp"' 0; \
	if docker run --rm \
		--user "$$(id -u):$$(id -g)" \
		--mount "type=bind,src=$(ACCOUNTS_GENERATOR),dst=/workspace/src/main/modules/accounts/generate-accounts.py,readonly" \
		--mount "type=bind,src=$(ACCOUNTS_OPENLDAP_CSV),dst=/input/accounts.csv,readonly" \
		$(ACCOUNTS_TEST_WORKBOOK_MOUNT) \
		--mount "type=bind,src=$$output_tmp,dst=/output/accounts.csv" \
		"$(ACCOUNTS_IMAGE)" /workspace/src/main/modules/accounts/generate-accounts.py \
		--account-type "$(ACCOUNT_TYPE)" \
		--openldap-csv /input/accounts.csv \
		--test-workbook /input/comptes-tests.xlsx \
		--output /output/accounts.csv; then :; \
	else \
		status=$$?; \
		{ $(call log_error,"Accounts CSV generation failed"); } >&2; \
		exit $$status; \
	fi; \
	mv -f "$$output_tmp" "$$output_path"; \
	$(call log_success,"Accounts CSV generated: $$display_dir/$${output_path##*/}")

endif
