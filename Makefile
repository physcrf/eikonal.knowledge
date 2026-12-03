# eikonal.knowledge — run the headless suites of both projects.
#
# Each subproject keeps its own Makefile; these targets only forward to it, so
# `make test` from the monorepo root runs exactly what the two repositories ran
# before they were merged.

SBCL ?= sbcl

.PHONY: test test-wiki test-rag test-tei docs clean

test: test-wiki test-rag

test-wiki:
	$(MAKE) -C eikonal.wiki test SBCL=$(SBCL)

test-rag:
	$(MAKE) -C eikonal.rag test SBCL=$(SBCL)

test-tei:
	$(MAKE) -C eikonal.rag tei-test SBCL=$(SBCL)

docs:
	python3 tools/check-doc-links.py

clean:
	$(MAKE) -C eikonal.wiki clean
	$(MAKE) -C eikonal.rag clean
