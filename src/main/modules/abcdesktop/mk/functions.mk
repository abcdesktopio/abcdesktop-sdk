define wait-for-pyos
	kubectl rollout status deployment/pyos-od --namespace "$(NAMESPACE)" --timeout="$(PYOS_SCALE_TIMEOUT)"
	@status=$$(kubectl get deployment pyos-od --namespace "$(NAMESPACE)" \
		-o 'go-template=$(PYOS_STATUS_TEMPLATE)') || exit $$?; \
	set -- $$status; \
	generation=$${1-}; observed_generation=$${2-}; desired=$${3-}; ready=$${4-}; available=$${5-}; \
	if [ "$$#" -ne 5 ] || \
		[ "$$generation" != "$$observed_generation" ] || \
		[ "$$desired" != "$(PYOS_REPLICAS)" ] || \
		[ "$$ready" != "$(PYOS_REPLICAS)" ] || \
		[ "$$available" != "$(PYOS_REPLICAS)" ]; then \
		echo "PyOS deployment not ready: expected $(PYOS_REPLICAS) replicas; generation observed desired ready available: $$status" >&2; \
		exit 1; \
	fi; \
	echo "PyOS deployment ready: $$ready replicas available."
endef
