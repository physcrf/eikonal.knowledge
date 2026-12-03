# eikonal.rag — independent package tests.
#
# The core is headless (only UIOP), so `make test` runs the ASDF test-op without
# loading the editor or CLIM.
SBCL ?= sbcl

.PHONY: test clean

test:
	../../eikonal/dev/run-package-tests.sh --repo . --sbcl "$(SBCL)" \
	  --sbcl-arg --no-userinit --mode runner --runner tests/run-tests.lisp

clean:
	rm -rf _fasl _test-tmp

tei-test:
	$(SBCL) --no-userinit --non-interactive --disable-debugger \
	  --load tests/run-tei-tests.lisp
