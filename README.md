# eikonal.ebib

BibTeX/BibLaTeX 文献数据库管理包，提供原生 `.ebib` 库、UI、导入器与 v1 `.bib` 桥。
版本 2.0.0 / API 14。

## 系统

- `eikonal.ebib` — 数据层：`.ebib` 模型/查询/存储、v1 `.bib` 桥与 citation 后端
- `eikonal.ebib.bib` — 可选 `.bib` 导入/导出/迁移
- `eikonal.ebib.page` — citation 行内对象、页面构造器与 document 命令
- `eikonal.ebib.ui` — 数据库列表/编辑模式（`ebib-mode`、`ebib-entry-mode`、`bibtex-mode`）与命令

依赖：`eikonal.latex` → `eikonal.ebib`；page→数据层+editor runtime；ui→page/core；
数据层不依赖 editor/CLIM。

## 常用命令

`M-x ebib` 打开 `*Ebib*`；`ebib-open` 打开另一个 `.ebib`（或导入 `.bib`）；
`ebib-insert-citation` 以当前 buffer/`.eikon` 页为插入目标；`.eikon` 页另有
`citation-insert`、`citation-edit`、`C-c C-o`。列表键：`RET` 编辑、`c` 插入引用、
`a` 新增、`d` 删除、`s`/`S` 保存、`g` 重载、`/` 按 native query 过滤（`tag:`、
`author:`、`year:`、`-tag:` 等）。

## 测试

仓库根 `make test`；离屏 UI 检查 `make test-ui`。
