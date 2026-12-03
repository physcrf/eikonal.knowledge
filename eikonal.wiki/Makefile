# eikonal.wiki — independent package tests and corpus snapshots.
#
# The core is headless (only UIOP), so `make test` runs the ASDF test-op without
# loading the editor or CLIM.  `make ocr-index` reads the two OCR READMEs and
# writes the catalog snapshot; the paths can be overridden by environment vars.
SBCL ?= sbcl
SBCL_FLAGS ?=

.PHONY: test ocr-index clean

test:
	../../eikonal/dev/run-package-tests.sh --repo . --sbcl "$(SBCL)" \
	  --sbcl-arg --no-userinit --mode runner --runner tests/run-tests.lisp

ocr-index:
	$(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-ocr-index.lisp

clean:
	rm -rf _fasl _test-tmp

wiki:
	$(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-wiki.lisp

quality:
	$(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/check-quality.lisp

dedupe:
	$(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-dedup.lisp

rag-index:
	$(SBCL) $(SBCL_FLAGS) --no-userinit --non-interactive --disable-debugger \
	  --load tools/build-rag-index.lisp

clean-wiki:
	rm -rf corpus/books corpus/topics corpus/authors corpus/concepts corpus/index.eikon
