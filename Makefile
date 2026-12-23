# abcdesktop-sdk Makefile (refactor in progress: see Makefile.bak)

# Include relative to this file, so `make -C elsewhere -f /path/Makefile` works.
include $(dir $(lastword $(MAKEFILE_LIST)))src/main/mk/index.mk
include $(dir $(firstword $(MAKEFILE_LIST)))src/test/mk/index.mk

ifneq ($(HELP_MODULE_MODE),)
HELP_MODULE_GOALS := $(filter $(MK_MODULES) $(TEST_MK_MODULES),$(filter-out help -m,$(MAKECMDGOALS)))
ifneq ($(words $(filter-out help -m,$(MAKECMDGOALS))),1)
$(error Usage: make help -- -m <module>. Available modules: $(sort $(MK_MODULES) $(TEST_MK_MODULES)))
endif
ifeq ($(HELP_MODULE_GOALS),)
$(error Usage: make help -- -m <module>. Available modules: $(sort $(MK_MODULES) $(TEST_MK_MODULES)))
endif
.PHONY: -m
.PHONY: $(HELP_MODULE_GOALS)
-m $(HELP_MODULE_GOALS): ; @:
endif
