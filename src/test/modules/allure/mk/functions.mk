define ALLURE_RENDER
	@test -n "$(strip $(ALLURE_REPORT_DIR))" && test -d "$(ALLURE_REPORT_DIR)/allure-results" || \
		{ echo "ALLURE_REPORT_DIR must contain an allure-results directory" >&2; exit 1; }
	@if ! docker image inspect "$(1)" >/dev/null 2>&1; then \
		docker build \
			$(3) \
			--tag "$(1)" \
			--file "$(ALLURE_DOCKER_DIR)/Dockerfile.allure$(2)" \
			"$(ALLURE_DOCKER_DIR)" || exit 1; \
	fi
	docker run --rm \
		--user "$$(id -u):$$(id -g)" \
		--network none \
		$(4) \
		--volume "$(abspath $(ALLURE_REPORT_DIR)):/allure" \
		"$(1)"
endef
