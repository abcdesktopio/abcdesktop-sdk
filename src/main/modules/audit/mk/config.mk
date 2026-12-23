AUDIT_MODULES ?= auto
AUDIT_MODULE ?=
AUDIT_KNOWN_MODULES = $(TEST_MK_MODULES)
AUDIT_REPORT_DIR ?= $(RUN_DIR)/target/test/audit
AUDIT_PORT ?= 8765
AUDIT_REPORT_PORT ?= 8766
AUDIT_NO_EXEC_FLAGS = $(findstring n,$(filter-out -%,$(firstword $(MAKEFLAGS))))$(findstring q,$(filter-out -%,$(firstword $(MAKEFLAGS))))$(findstring t,$(filter-out -%,$(firstword $(MAKEFLAGS))))
