# eikonal.knowledge — run the headless suites of the subprojects.
#
# Each subproject keeps its own Makefile; these targets only forward to it, so
# `make test` from the monorepo root runs the headless suites each repository
# ran before they were merged.

SBCL ?= sbcl

.PHONY: test test-wiki test-rag test-ebib test-ebib-ui test-tei clean

test: test-wiki test-rag test-ebib

test-wiki:
	$(MAKE) -C eikonal.wiki test SBCL=$(SBCL)

test-rag:
	$(MAKE) -C eikonal.rag test SBCL=$(SBCL)

test-ebib:
	$(MAKE) -C eikonal.ebib test SBCL=$(SBCL)

# Optional; needs the editor checkout (../../eikonal) and SDL3.
test-ebib-ui:
	$(MAKE) -C eikonal.ebib test-ui SBCL=$(SBCL)

test-tei:
	$(MAKE) -C eikonal.rag tei-test SBCL=$(SBCL)

clean:
	$(MAKE) -C eikonal.wiki clean
	$(MAKE) -C eikonal.rag clean
	$(MAKE) -C eikonal.ebib clean
