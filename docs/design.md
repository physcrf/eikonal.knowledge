# eikonal.ebib — 基本框架

> 状态：implemented（2026-10-26）；Phase 1–3 已落地，Phase 4 由 eikonal.latex 承担。
> 目标包：`ebib`。
> 核心系统：`eikonal.ebib`；UI 系统：`eikonal.ebib.ui`。
>
> **v2 状态（2026-12-08，NL1.7）**：原生 `.ebib` 已是默认运行时格式（模型/
> 数据库/查询/store/UI/恢复），`.bib` 通过 `eikonal.ebib.bib` 导入导出，v1
> `.bib` API 保留为只读兼容桥；见 [native-library-plan.md](native-library-plan.md)
> 与 [native-api.md](native-api.md)。本文的 v1 `.bib` 描述保留作为迁移来源与
> 兼容路径，不再是 UI 的主数据路径。

## 0. 一句话

**ebib 负责“参考文献数据库”，不负责“生成参考文献格式”。**

它解析和管理 `.bib` 文件，提供条目查询、编辑、键生成和引用插入；LaTeX 的
`\cite` / `\bibliography` 语法由 `eikonal.latex` 解析，条目数据来自 `eikonal.ebib`。

这与 Emacs ebib 的分工一致：ebib 管理 BibTeX 数据库，参考文献表由排版侧生成。
`eikonal.ebib` 不运行 `bibtex` / `biber`，也不写 `.bbl`；`.eikon → LaTeX` 的
`<jobname>.bbl` 由 `eikonal.latex` 从 ebib 条目直接生成（见 latex 包设计 §14.4）。

## 1. 范围

### 1.1 要做

- 解析标准 BibTeX `.bib` 文件：
  - `@article` / `@book` / `@inproceedings` / `@misc` 等条目；
  - 字段、`@string`、`@preamble`、`@comment`；
  - 花括号/引号值、`#` 拼接、数字、宏；
- 保留源格式：未编辑条目逐字节写回；
- 多数据库：同时打开多个 `.bib` 文件；
- 条目查询：按 key、类型、年份、作者、任意字段；
- 条目编辑：字段增删改，key 修改；
- 自动生成 citation key；
- 条目列表：排序、过滤、标记、跳转；
- 插入引用键到编辑器缓冲区；
- 给 LaTeX 包提供条目查询和 citation backend；
- 诊断：重复 key、缺字段、坏条目、未知 `@string`。

### 1.2 明确不做

- 不执行 `bibtex` / `biber`；
- 不生成 `.bbl`、不格式化参考文献表；`.bbl` 由 `eikonal.latex` 从条目生成；
- 不实现 BibTeX 样式（plain/alpha/abbrv 等）；
- 不做 CSL / Zotero / DOI 抓取；
- 不联网；
- 不执行 `.bst`；
- 第一版不做完整 BibLaTeX 数据模型（只做通用字段 + 常见字段别名）。

## 2. 命名与系统拆分

```text
发行名：ebib
核心：eikonal.ebib        ; 纯数据层，不依赖编辑器/CLIM
页面：eikonal.ebib.page   ; citation 作为 `.eikon` 行内对象（CB1）
UI：  eikonal.ebib.ui     ; 依赖 eikonal.api + page
```

为什么拆三个系统：

- `eikonal.latex` 只需要解析 `.bib`、查条目、生成引用键，不应该被迫加载 UI；
- 核心解析器可以在 headless 测试里单独运行；
- UI 命令、缓冲区、renderer 需要 `eikonal.api`，但不属于数据层；
- `eikonal.ebib.page` 只做「citation 对象 + 页面构造器 + 显示」，让
  `eikonal.eikon` 在不依赖 ebib 的前提下认识引用对象；UI 反过来依赖 page，
  page 不依赖 UI（打开条目走 `*CITATION-OPENER*` 钩子）。

依赖方向：

```text
eikonal.latex    ──→ eikonal.ebib
eikonal.ebib.page ──→ eikonal.ebib + eikonal.api + editor runtime
eikonal.ebib.ui  ──→ eikonal.ebib.page + eikonal.ebib + eikonal.api
eikonal.ebib       不依赖 latex，也不依赖 UI/page
```

`eikonal.latex` **不依赖** `eikonal.ebib.ui`。LaTeX 命令可以调用核心 API；
引用插入的 UI 由 ebib UI 提供，或由 latex 自己的命令调用核心。

### 2.1 目录

```text
eikonal.ebib/
  eikonal.ebib.asd          ; 核心系统
  eikonal.ebib.page.asd     ; citation 页面对象系统
  eikonal.ebib.ui.asd       ; UI 系统
  packages.lisp
  bib-ast.lisp              ; 数据结构、字段、诊断
  bib-reader.lisp           ; .bib 解析
  bib-writer.lisp           ; .bib 写出
  bib-database.lisp         ; 多文件、索引、查询、保存
  bib-entry.lisp            ; 字段访问、crossref、校验
  bib-key.lisp              ; citation key 生成
  citation.lisp             ; 引用请求与 backend 协议
  page/
    objects.lisp            ; citation 数据 + page operator + kind
    render.lisp             ; author-year 显示、度量/绘制、插入
    commands.lisp           ; citation-insert / citation-edit / 扫描
  ui/
    ebib-mode.lisp          ; 条目列表
    entry-mode.lisp         ; 条目编辑
    ebib-commands.lisp      ; M-x ebib / ebib-open / ebib-insert-citation
    render.lisp             ; 需要时给 citation 对象画摘要
  eikonal-package.sexp
  tests/
    fixtures/
    check-ebib.lisp
    check-ebib-page.lisp    ; 页面对象/往返（headless，需 ../eikonal）
    check-ebib-ui.lisp      ; 离屏 frame 检查
  README.md
  docs/design.md
```

包清单：

```lisp
(:name "ebib"
 :version "1.0.0"
 :api-version 13
 :kind :runtime
 :description "BibTeX/BibLaTeX database manager for eikonal"
 :systems ("eikonal.ebib" "eikonal.ebib.page" "eikonal.ebib.ui")
 :entry-system "eikonal.ebib.ui"
 :requires ()
 :provides (:modes ("ebib-mode" "ebib-entry-mode" "bibtex-mode")
            :file-types ("bib")))
```

`entry-system` 指 UI；加载 `eikonal.ebib.ui` 会自动加载核心系统。

## 3. 数据模型

### 3.1 文件

```lisp
(defstruct bib-file
  path
  source              ; 原始 UTF-8 文本
  entries             ; bib-entry 列表，保持文件顺序
  strings             ; @string 宏表
  preamble            ; @preamble 原样
  comments            ; 条目之间的注释/空白
  diagnostics
  dirty-p)
```

- 一个 `.bib` 文件一份 `bib-file`；
- 文件顺序是显示/写回的默认顺序；
- 未编辑的条目保存 `raw`，写回时优先使用。

### 3.2 条目

```lisp
(defstruct bib-entry
  key                 ; citation key，原样大小写
  type                ; "article" / "book" / ...
  fields              ; 有序 bib-field 列表
  raw                 ; 整个 @... 块的原始文本
  start end
  dirty-p
  crossref)           ; crossref 解析结果/缓存

(defstruct bib-field
  name                ; 小写字段名
  value               ; 展开 @string 后的值（显示/查询用）
  raw                 ; 字段的原始文本
  style               ; :braced :quoted :number :macro :concat
  start end
  dirty-p)
```

约定：

- 字段名大小写不敏感；写回保留原大小写（未编辑时用 raw）。
- `value` 是给 UI/查询用的解析值；`raw` 是写回依据。
- 未编辑字段不改写；编辑过的字段用 canonical writer。
- 条目可以带未知字段，不丢弃。

### 3.3 `@string` / `@preamble` / `@comment`

- `@string`：宏名大小写不敏感；展开用于 `value`；写回保留原声明。
- `@preamble`：原样保存。
- `@comment`：原样保存；条目之间的普通文本/注释也保留。
- 未定义宏：诊断 `:undefined-string`，`value` 保留宏名或空字符串。

### 3.4 诊断

```lisp
(defstruct bib-diagnostic
  severity        ; :warning :error
  code            ; :duplicate-key :malformed-entry :undefined-string ...
  message
  file
  entry-key
  start end
  line column)
```

导入坏文件不直接失败：能恢复多少条目就恢复多少，其余作为 raw/comment 保留，并报告诊断。

## 4. `.bib` 解析

### 4.1 扫描

- 顶层找 `@`；
- `@type{...}` 或 `@type(...)`；
- 条目体：`key, field = value, ...`；
- 值：
  - `{...}` 花括号平衡；
  - `"..."` 引号，支持 `\"` 转义；
  - 数字；
  - 宏名（`@string`）；
  - `a # b # c` 拼接；
- 字段之间逗号可选/尾逗号容忍；
- 括号嵌套、字符串里的 `@`、注释里的 `@` 不误判。

### 4.2 顶层特殊条目

```text
@string{ name = "value" }
@preamble{ "..." }
@comment{ ... }
```

不认识的 `@type` 按普通条目解析，不报错。

### 4.3 保留策略

- `bib-entry-raw` 是条目从 `@` 到匹配 `}`/`)` 的原文；
- 条目间空白/注释保存到 `bib-file-comments` 或文件 tail；
- 未修改 → 写 `raw`；
- 修改 → canonical writer 只重建这个条目，上下文原样。

### 4.4 crossref

- `crossref = {parent-key}`；
- 查询字段时先找本条目，再找 parent；循环检测；
- 继承字段不写回子条目；
- 缺失 parent → 诊断，不阻断。

## 5. 数据库与查询

```lisp
(defstruct bib-database
  files               ; bib-file 列表
  index               ; key → entry 列表（重复 key 保留多个）
  file-index)         ; path → bib-file
```

API：

```lisp
ebib:load-file
ebib:reload-file
ebib:save-file
ebib:save-all
ebib:close-file
ebib:all-entries
ebib:find-entry
ebib:find-entries
ebib:entry-field
ebib:set-entry-field
ebib:entry-summary
ebib:entry-keys
```

多数据库规则：

- 同名 key 可以存在于多个文件；`find-entry` 返回列表或带 `:all`；
- 引用查找默认按文件加载顺序取第一个，并给 `:duplicate-key` 诊断；
- 删除/修改明确指定文件，不做隐式全局合并；
- `\bibliography{a,b}` 的顺序可以作为 LaTeX 侧的查找顺序。

## 6. 条目编辑与 key

### 6.1 编辑

- 条目编辑缓冲区显示 key/type/字段；
- `C-c C-c` 提交，`C-c C-k` 取消；
- 字段顺序保持；新字段追加；
- 删除字段写回时移除；
- 修改 key 检查冲突，冲突时要求确认或自动后缀。

### 6.2 自动 key

默认：

```text
<first-author-last-name><year><first-title-word>
```

例如 `knuth1984literate`。

规则：

- 作者为空 → `anon`；
- 年份为空 → `nd`；
- 只保留 ASCII 字母数字；
- 冲突追加 `a` / `b` / `c`；
- 生成逻辑可配置，但第一版固定默认 + 简单模板。

## 7. UI

### 7.1 `M-x ebib`

打开 `*Ebib*` 条目列表。没有数据库时先提示打开 `.bib`。

列表列：

```text
Key        Type       Year  Author           Title
```

按键：

```text
RET   编辑当前条目
c     插入引用
a     新建条目
d     删除条目（确认）
s     保存当前文件
S     保存全部
g     重新加载
/     过滤
s     排序切换
q     关闭
```

第一版可以先不做标记批量操作；按当前条目操作即可。

### 7.2 `ebib-entry-mode`

```text
Key: knuth1984
Type: article
author: Knuth, Donald E.
title: Literate Programming
journal: The Computer Journal
year: 1984
```

- `C-c C-c` 提交；
- `C-c C-k` 取消；
- `TAB` 在字段间移动；
- 保留原始多行值（花括号值可跨行）。

### 7.3 `.bib` 文件本身

`.bib` 原文仍应有独立的 `bibtex-mode`（基础文本视图/高亮后续再做）。
ebib 的条目列表是数据库视图，不替代原文编辑。

## 8. 引用插入

### 8.1 通用协议

核心只定义“引用请求”和 backend，不知道 LaTeX：

```lisp
(defstruct citation-request
  keys
  command
  pre
  post)

(defgeneric format-citation (backend request))
```

UI 命令：

```text
M-x ebib-insert-citation
  选条目（可多选）→ 选 backend/命令 → 在 point 插入
```

默认 backend 是纯文本：插入 `key1,key2`。LaTeX 包注册 `:latex` backend 后，插入：

```latex
\cite{key1,key2}
\citep[pre][post]{key1,key2}
```

### 8.2 LaTeX backend

`eikonal.latex` 注册：

```lisp
(ebib:register-citation-backend
 :latex
 :commands '(("cite" . "\\cite")
             ("citep" . "\\citep")
             ("citet" . "\\citet")
             ("autocite" . "\\autocite")
             ("parencite" . "\\parencite")
             ("textcite" . "\\textcite")
             ("nocite" . "\\nocite")))
```

- 命令列表可扩展；
- pre/post 可选参数由 backend 格式化；
- ebib 不依赖 latex，只调用注册的 backend；
- latex 不依赖 ebib UI，只依赖核心。

## 9. LaTeX 集成

### 9.1 依赖

- `eikonal.latex` 依赖 `eikonal.ebib` **核心**，不依赖 UI；
- latex 包清单 `:requires (("ebib" ">=0.1"))`；
- 如果用户只导入不含引用的 `.tex`，ebib 仍作为包依赖安装，但不加载 UI。

### 9.2 解析

`eikonal.latex` 在自己的 AST 中识别：

- `\cite`、`\citep`、`\citet`、`\citealp`、`\citeauthor`、`\citeyear`；
- `\nocite`；
- biblatex：`\autocite`、`\parencite`、`\textcite`、`\footcite`、`\supercite`；
- `\bibliography{a,b}`；
- `\addbibresource{file.bib}`；
- `\bibliographystyle{...}`；
- `thebibliography` / `\bibitem{key}`。

这些在 `.eikon` 中变成 latex 侧对象：

```lisp
(latex:make-latex-citation
 :command "cite"
 :keys '("knuth1984")
 :pre nil :post nil
 :raw "\\cite{knuth1984}")

(latex:make-latex-bibliography
 :kind :bibtex
 :resources '("refs")
 :raw "\\bibliography{refs}")
```

- 对象归 `eikonal.latex` 管，因为 `\cite` 是 LaTeX 语法，不是 ebib 的数据库格式；
- ebib 只提供条目查询/backend；
- `.eikon` 文件头需要加载 `eikonal.latex`（它再依赖 ebib 核心）。

### 9.3 显示与诊断

- 有 ebib 数据库时，citation 可显示 `Author Year` 或 key；
- 找不到 key → 诊断 `:missing-citation-key`，但仍保留 raw；
- `.eikon` 里不复制完整条目，只存 key/命令/raw，避免文献数据过期；
- 导出时未编辑的 citation 直接写 raw；编辑过的用 canonical backend。

### 9.4 不做

- ebib 不生成 `.bbl`；`.bbl` 由 `eikonal.latex` 的导出器生成；
- 不解析 `.bst`；
- 不执行 `bibtex` / `biber`；
- 不负责参考文献表排版；
- 不把 bibliography 样式嵌入 `.eikon`。

## 10. `.bib` 写回与往返

- 未编辑条目：写 `raw`；
- 未编辑 `@string` / `@preamble` / 注释：原样；
- 编辑条目：canonical writer，保留字段顺序、未知字段；
- 新增条目：按当前文件风格写（默认花括号）；
- 删除条目：移除对应 raw 区间，保留周围注释；
- 保存：临时文件 + rename；保存失败不破坏原文件；
- 换行统一 LF；编码 UTF-8。

验收：

```text
simple.bib     → load → save → 字节一致
strings.bib    → load → save → 字节一致
crossref.bib   → load → save → 字节一致
comments.bib   → load → save → 字节一致
edited.bib     → 只改一个字段，其余条目字节一致
```

## 11. 测试

fixtures：

```text
simple.bib        ; article/book/misc
strings.bib       ; @string + 宏拼接
crossref.bib      ; crossref 继承
comments.bib      ; 顶层注释/空行
biblatex.bib      ; journaltitle/date/location 等通用字段
duplicates.bib    ; 跨文件重复 key
malformed.bib     ; 未闭合/坏字段
empty.bib
```

断言：

- 解析条目数、key、type、字段值；
- `@string` 展开；
- crossref 继承与循环诊断；
- 未编辑保存逐字节一致；
- 编辑字段只改目标条目；
- 重复 key 诊断；
- 自动 key 与冲突后缀；
- citation backend 输出 `\cite{...}` / `\citep[pre][post]{...}`；
- latex AST 能识别 cite/bibliography 命令；
- `.eikon` citation 对象 `make-load-form` 可读回。

```sh
sbcl --non-interactive --load tests/run-tests.lisp
```

包已独立成仓，入口是 `make test`。

## 12. 里程碑

### Phase 0：本设计

- 定数据模型、核心/UI 拆分、citation backend、latex 边界。

### Phase 1：核心解析/写回

- `.bib` scanner/reader/writer；
- `@string`、`@preamble`、`@comment`；
- 条目/字段 raw 保持；
- 多文件数据库与查询；
- fixtures 精确往返。

### Phase 2：条目编辑 UI

- `M-x ebib` 列表；
- `ebib-entry-mode` 编辑；
- 保存/重载/过滤/排序。

### Phase 3：引用插入

- citation backend 协议；
- 默认纯文本 backend；
- latex backend 注册；
- `M-x ebib-insert-citation`。

### Phase 4：LaTeX 集成

- latex 解析 cite/bibliography；
- `.eikon` citation/bibliography 对象；
- 缺 key 诊断；
- 可选：从 latex 缓冲区打开对应 `.bib`。

## 13. 最终做到什么程度

建议停在：

> **一个可靠的 BibTeX/BibLaTeX 数据库管理器 + 引用键插入器，不做参考文献排版。**

最终保证：

1. 标准 `.bib` 可解析、可编辑、可无损写回；
2. 多数据库、重复 key、未知字段、未知条目类型都不丢；
3. 条目列表和编辑可用；
4. 引用键能插入 LaTeX 和普通文本；
5. LaTeX 只解析引用语法，条目数据来自 ebib；
6. 不运行 BibTeX/BibLaTeX；`.bbl` 由 `eikonal.latex` 从 ebib 条目生成。

不做：

- BibTeX 样式引擎；
- `.bbl` 生成（由 latex 侧做）；
- CSL / Zotero / DOI；
- 完整 BibLaTeX 数据模型；
- 文献表排版。

如果以后需要“生成参考文献表”，那是 `eikonal.latex` 的导出层，不应该塞进 ebib。

## 14. 已确认决策（2026-10-26）

以下按建议锁定；**暂不开动实现**，等 Phase 1 启动时按这份契约落代码。

1. **包名用 `ebib`**，与仓库 `eikonal.ebib` 一致；不另设 `bib` 别名。
2. **`.bib` 原文用 `bibtex-mode`**；ebib 的 `ebib-mode` 是数据库条目视图，不是原文模式。
3. **latex 对 ebib 核心是硬依赖**：`eikonal.latex` 依赖 `eikonal.ebib`；
   **不依赖 `eikonal.ebib.ui`**。
4. **BibLaTeX 的 `@xdata` / `@set` 第一版按普通条目处理**，只保留字段和 raw，
   不做特殊继承/展开。
5. **字段顺序/大小写**：未编辑条目原样保留；编辑后保持字段顺序，字段名统一小写。

### 14.1 当前状态

- Phase 0（设计）完成；
- Phase 1（核心解析/写回）完成；
- Phase 2（条目编辑 UI）完成；
- Phase 3（citation backend / 插入引用）完成；
- Phase 4（LaTeX 集成）属于 `eikonal.latex`，本包只提供核心 API 与 UI 命令。

实现细节与设计契约的差异记录在 §15。


## 15. 实现记录（2026-10-26）

### 15.1 系统与包

```text
eikonal.ebib.asd
eikonal.ebib.ui.asd
packages.lisp
bib-ast.lisp
bib-reader.lisp
bib-writer.lisp
bib-key.lisp
bib-entry.lisp
bib-database.lisp
citation.lisp
ui/
  packages.lisp
  ebib-mode.lisp
  entry-mode.lisp
  commands.lisp
  bibtex-mode.lisp
tests/
  fixtures/
  check-ebib.lisp
  run-tests.lisp
  check-ebib-ui.lisp
  run-tests.lisp
  check-ebib-ui.lisp
eikonal-package.sexp
README.md
```

- 核心系统不依赖编辑器；UI 系统依赖 `eikonal.ebib` + `eikonal.api`。
- `eikonal-package.sexp` 已按 §2.1 写入；`entry-system` 是 `eikonal.ebib.ui`。

### 15.2 源码保留

实现用「顶层 item + 源区间」保留全文：`bib-source-item` 覆盖文本、`@comment`、
`@preamble`、`@string`、条目；未编辑 item 直接写 `raw`，条目只在 dirty 时走
canonical writer。这样：

- `simple.bib` / `strings.bib` / `crossref.bib` / `comments.bib` /
  `biblatex.bib` / `empty.bib` 均通过逐字节往返；
- 编辑一个字段只重建该条目，其它条目和注释原样；
- 新增条目追加到文件末尾，删除条目跳过对应 item、保留周围注释；
- 保存后重新解析写入的文本并把新 raw/offset 收回原对象，因此连续保存不会重复追加。

### 15.3 数据模型的实际字段

`bib-file` 额外有 `items`（按文件顺序的 `bib-source-item` 列表）和 `database`
反指；`bib-entry` 额外有 `file` 与 `deleted-p`；`bib-field`/`bib-string` 额外保留
解析期的 `terms`，用于 `@string` 展开，展开完成后清空。

`bib-file-comments` 是文本与 `@comment` item 的列表；`bib-file-preamble` 是
`@preamble` 原文串列表。它们主要用于查询/诊断，写回始终走 `items`。

### 15.4 API 增补

设计 §5 的 API 已实现，另加：

- `parse-bib-text` / `read-bib-file` / `bib-file-text` / `write-bib-file`
- `set-entry-fields`（按给定顺序整体替换字段，供 entry UI 使用）
- `remove-entry-field` / `set-entry-type` / `rename-entry-key`
- `entry-fields` / `entry-has-field-p` / `entry-field-object`
- `entry-authors` / `entry-author` / `entry-year` / `entry-title`
- `entry-crossref` / `entry-crossref-key`
- `unique-key` / `*bib-key-template*`
- `list-citation-backends` / `remove-citation-backend` /
  `make-command-citation-formatter`
- `current-database` / `ensure-database` / `close-database`
- `database-dirty-p` / `database-diagnostics`

`entry-field` 默认 `:inherit t`，第二个返回值为实际提供值的 `bib-field`；
`set-entry-field` 接受 `:database` 参数只是为了与前者对称，实际从 entry 反查。

### 15.5 UI 的实际键位

列表：

```text
RET    编辑        c  插入引用     a  新建        d  删除
s      保存当前    S  保存全部    g  重读        /  过滤
o      排序        n/p 下一条/上一条            q  关闭
```

设计 §7.1 里 `s` 同时表示保存和排序；实现把排序放在 `o`，保存保留在 `s`。
条目编辑：

```text
C-c C-c  提交      C-c C-k  取消
```

字段编辑格式是 `name: value` 一行一个；续行以空白开头，会拼回上一个字段的值。
保留字段顺序；新字段按用户输入的位置重建，因而能插入到已有字段之间。
`M-x ebib-insert-citation` 会记住发起命令的缓冲区，列表里按 `c` 后插入到该缓冲区
的 point；`:plain` 是默认 backend，`:latex` 由 LaTeX 包注册。

`.bib` 文件本身仍由 `bibtex-mode` 打开（基础文本视图），条目列表不替代源文件编辑。

### 15.6 测试

```sh
sbcl --non-interactive --load tests/run-tests.lisp
# 或
(asdf:test-system "eikonal.ebib")
```

覆盖：解析/字段值、`@string` 展开与未定义宏、crossref 继承/缺失/循环、重复 key、
malformed 恢复、逐字节保存、单字段编辑、增删条目、连续保存、key 生成/冲突后缀、
citation backend、诊断行列。

UI 另有可选离屏检查（不属于核心测试）：

```sh
SDL_VIDEODRIVER=offscreen EIKONAL_CHAT=0 \
  sbcl --non-interactive --load tests/check-ebib-ui.lisp
```

### 15.7 明确未做

- `bibtex` / `biber` 执行与 `.bst`；
- `.bbl` / 参考文献表排版（`eikonal.latex`）；
- 标记批量操作、多选引用；
- CSL / Zotero / DOI / 网络；
- 完整 BibLaTeX 数据模型（`@xdata` / `@set` 按普通条目保留）。

### 15.8 UI 与编辑器 API 的边界

`eikonal.ebib.ui` 的 ASDF 依赖是 `eikonal.ebib` + `eikonal.api`；「列表/编辑缓冲区
+ 切换」需要展示/关闭缓冲区、设置模式、唯一缓冲区名、清空缓冲区正文。

- **2026-11-14 核对（当前 API 15）**：`show-buffer` / `close-buffer` /
  `set-buffer-mode` / `unique-buffer-name` 已从 `eikonal.api` 导出，UI 仍用
  `editor::` 旧别名调用；
- `erase-buffer-document` 仍只在 `eikonal.editor.base`，这是已知边界；
- 这是 UI 系统独有的依赖，核心仍然完全 headless。原设计写的是“API v3 尚未导出、
  计划在 v4 补”，现按当前 API 面改写。
