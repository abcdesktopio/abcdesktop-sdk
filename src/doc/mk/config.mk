# Documentation image and output configuration.
ifeq ($(origin DOCS_CONFIG_MK), undefined)
DOCS_CONFIG_MK := 1

DOCS_TOOL ?= zensical
MKDOCS_MATERIAL_VERSION ?= 9.8.3
MKDOCS_AWESOME_NAV_VERSION ?= 3.3.0
ZENSICAL_VERSION ?= 0.1.7
DOCS_IMAGE ?= $(PROJECT_NAME)-docs-$(DOCS_TOOL):local
DOCS_SRC := $(RUN_DIR)/src/doc
DOCS_OUT ?= $(RUN_DIR)/target/doc/$(DOCS_TOOL)
DOCS_OUT_PATH = $(if $(filter /%,$(DOCS_OUT)),$(DOCS_OUT),$(RUN_DIR)/$(DOCS_OUT))
DOCS_PORT ?= 8000
DOCS_PULL ?= 0

DOCS_BUILD_ARGS = $(if $(filter mkdocs,$(DOCS_TOOL)),\
	--build-arg "MKDOCS_MATERIAL_VERSION=$(MKDOCS_MATERIAL_VERSION)" \
	--build-arg "MKDOCS_AWESOME_NAV_VERSION=$(MKDOCS_AWESOME_NAV_VERSION)",\
	--build-arg "ZENSICAL_VERSION=$(ZENSICAL_VERSION)")

DOCS_RUN = docker run --rm \
	--user "$$(id -u):$$(id -g)" \
	--read-only --tmpfs /tmp \
	--env HOME=/tmp \
	--volume "$(DOCS_SRC)/docs:/docs/docs:ro" \
	--volume "$(DOCS_SRC)/mkdocs.yml:/docs/mkdocs.yml:ro" \
	--volume "$(DOCS_OUT_PATH)/.cache:/docs/.cache" \
	--volume "$(DOCS_OUT_PATH)/site:/docs/site" \
	--workdir /docs

endif
