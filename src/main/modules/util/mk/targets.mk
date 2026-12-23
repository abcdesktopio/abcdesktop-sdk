ifeq ($(origin UTIL_TARGETS_MK), undefined)
UTIL_TARGETS_MK := 1

### Shared utility images
.PHONY: util-node-image
util-node-image: ## Build the pinned Node.js utility image
	docker build \
		--build-arg "NODE_BASE_IMAGE=$(NODE_BASE_IMAGE)" \
		--build-arg "NODE_VERSION=$(NODE_VERSION)" \
		--tag "$(NODE_IMAGE)" \
		--file "$(NODE_DOCKERFILE)" \
		"$(NODE_DOCKER_CONTEXT)"

.PHONY: util-yq-image
util-yq-image: ## Build the YAML and JSON utility image
	docker build \
		--pull \
		--build-arg "YQ_VERSION=$(YQ_VERSION)" \
		--build-arg "JQ_VERSION=$(JQ_VERSION)" \
		--tag "$(YQ_IMAGE)" \
		--file "$(YQ_DOCKERFILE)" \
		"$(YQ_DOCKER_CONTEXT)"

.PHONY: util-yq-image-ensure
util-yq-image-ensure:
	@if ! docker image inspect "$(YQ_IMAGE)" >/dev/null 2>&1; then \
		$(call log_info,"Building YAML utility image $(YQ_IMAGE)..."); \
		$(MAKE) --no-print-directory util-yq-image; \
	fi
endif
