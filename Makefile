# eikonal.wiki — independent package tests.
#
# The core is headless (only UIOP), so `make test` runs the ASDF test-op without
# loading the editor or CLIM.  UI integration, when it lands, gets its own target.
SBCL ?= sbcl

.PHONY: test clean

test:
	$(SBCL) --no-userinit --non-interactive --disable-debugger \
	  --load tests/run-tests.lisp

clean:
	rm -rf _fasl _test-tmp
