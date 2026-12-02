# eikonal.wiki — independent package tests and corpus snapshots.
#
# The core is headless (only UIOP), so `make test` runs the ASDF test-op without
# loading the editor or CLIM.  `make ocr-index` reads the two OCR READMEs and
# writes the catalog snapshot; the paths can be overridden by environment vars.
SBCL ?= sbcl

.PHONY: test ocr-index clean

test:
	$(SBCL) --no-userinit --non-interactive --disable-debugger \
	  --load tests/run-tests.lisp

ocr-index:
	$(SBCL) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-ocr-index.lisp

clean:
	rm -rf _fasl _test-tmp

wiki:
	$(SBCL) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-wiki.lisp

quality:
	$(SBCL) --no-userinit --non-interactive --disable-debugger \
	  --load tools/check-quality.lisp

dedupe:
	$(SBCL) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-dedup.lisp

rag-index:
	$(SBCL) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-rag-index.lisp
