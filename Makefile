# eikonal.ebib — 独立包测试入口。
#
# 统一契约（2026-12-01）：每个包仓库的 `make test` 是探针调用的名字。
# 本包的 core 是 headless 的（只依赖 uiop），所以 `make test` 跑 ASDF
# test-op，不碰 CLIM；page/ui 的离屏检查需要同级 eikonal checkout，放在
# 单独的 test-ui 目标里，不拖累默认测试。
SBCL ?= sbcl
NAME := ebib
VERSION := 1.0.0
SDL_VIDEODRIVER ?= offscreen
EIKONAL_CHAT ?= 0
export SDL_VIDEODRIVER EIKONAL_CHAT
UI_TESTS := $(sort $(wildcard tests/check-ebib-page.lisp tests/check-ebib-ui.lisp))

.PHONY: test test-ui docs clean

test:
	$(SBCL) --non-interactive --disable-debugger \
	  --load ../eikonal/dev/bootstrap.lisp \
	  --eval '(asdf:test-system "eikonal.ebib")'

test-ui:
	@status=0; \
	for test in $(UI_TESTS); do \
	  printf '==> %s\n' "$$test"; \
	  $(SBCL) --non-interactive --disable-debugger --load "$$test" || status=1; \
	done; \
	exit $$status

docs:
	python3 tools/check-doc-links.py

clean:
	rm -rf dist _fasl _test-tmp _test-state
