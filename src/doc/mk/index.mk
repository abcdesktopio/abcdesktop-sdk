ifeq ($(origin DOCS_PACKAGE_MK), undefined)
DOCS_PACKAGE_MK := $(DOCS_MK_PACKAGE)/index.mk
DOCS_PACKAGE := $(DOCS_MK_PACKAGE)

$(foreach module,config targets,\
	$(call include_if_exists,$(DOCS_PACKAGE)/$(module).mk))

endif
