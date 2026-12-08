# eikonal.ebib 原生文献库规划（v2）

> 状态：**design**（2026-12-08），未开工。§14 的决策 1–5 已于 2026-12-08
> 按建议确认；6–10 按建议默认执行。本文只定方向、格式、边界与阶段，不代表已经实现。
>
> 目标一句话：**把 ebib 从「.bib 文件管理器」改成「论文与书籍的文献管理系统」，
> 使用自己的数据库格式；`.bib` 降级为导入/导出格式，交互逻辑继续参考 Emacs ebib。**
>
> 相关文档：[README](../README.md)、[当前设计（v1）](design.md)、
> [eikonal.latex 设计](../../eikonal.latex/docs/design.md)、
> [eikon 的文献引用](../../eikonal/documentation/eikon-mode.md)、
> [任务窗口 NL1](../../eikonal/documentation/tasks/NL1-native-library.md)。
>
> 术语：下文 **旧版** = 当前 1.0 的 `.bib` 实现；**新版** = 本规划的 2.x 原生实现；
> **第一版** = 新版第一个可用版本（除非明确写“旧 API”）。格式版本单独用
> `:format 1` 表示，避免和产品版本混淆。

---

## 0. 摘要

- **格式**：第一版采用单文件 S-expression 库 `*.ebib`（UTF-8、原子保存、版本号、
  稳定条目 id）；目录式存储（一条目一文件）留作后续可插拔实现，不进入第一版。
- **现成库调研**：cl-naive-store/documents 最接近（可读 plist + 索引），但目录/
  分片存储与“单文件”冲突；cl-prevalence 是 LLGPL + 目录 snapshot/log；
  SQLite 要 C 库；cl-reldb 太新；pagetree 只是 KV。第一版自写最小 store，
  保留 `library-store` 协议（见 §4.9）。
- **模型**：`library`（一个 `.ebib` 文件）→ `entry`（论文/书/章节…）→
  有序 `field`；条目另有原生元数据：标签、集合、阅读状态、评分、附件、笔记、
  关系、别名、导入来源。`id` 永久稳定，`key` 是对外的引用键。
- **交互**：保留 ebib 的三段式运行逻辑——索引缓冲区（条目列表）、条目缓冲区
  （字段编辑）、字符串/日志辅助缓冲区；支持标记、批量操作、排序、过滤、
  “虚拟库”（保存的查询，只读视图）、多库切换、引用插入。
- **兼容**：`.bib` 只读导入 + 导出；打开旧 `.bib` 时自动导入为临时只读库，
  保存必须另存为 `.ebib`。现有 `ebib:make-bib-database` / `ebib:load-file` /
  `entry-field` 等 API 保留一个主版本的兼容别名，`eikonal.latex` 与
  `eikonal.eikon` 不必立刻重写。
- **边界不变**：ebib 继续只管“文献数据”，不生成参考文献表；`.bbl` 仍归
  `eikonal.latex`，引用对象仍归 `eikonal.ebib.page`。
- **量级**：约 40 个理想人日（单人；M4/M5 可并行），预计 6–8 周业余或
  4–5 周全职。详见 §12。

---

## 1. 现状

### 1.1 代码结构

| 文件 | 职责 |
| :--- | :--- |
| `bib-ast.lisp` | `bib-file` / `bib-entry` / `bib-field` / `bib-string` / 诊断 / 源区间 |
| `bib-reader.lisp` | `.bib` 扫描与解析（含 `@string` / `@preamble` / `@comment` / crossref） |
| `bib-writer.lisp` | `.bib` 写回；未编辑条目写 raw，编辑过的走 canonical writer |
| `bib-entry.lisp` | 字段访问、crossref 继承、编辑、key 改名、作者/年份/标题投影 |
| `bib-database.lisp` | 多文件数据库、索引、查询、保存/重载、重复 key 诊断 |
| `bib-key.lisp` | citation key 生成与冲突后缀 |
| `citation.lisp` | 引用请求与 backend 协议（`:plain` / `:latex`） |
| `ui/ebib-mode.lisp` | `*Ebib*` 条目列表 |
| `ui/entry-mode.lisp` | `*Ebib Entry: key*` 字段编辑器 |
| `ui/commands.lisp` | 列表/编辑命令、引用插入、打开引用对象 |
| `page/*` | citation 作为 `.eikon` 行内对象；显示、打开、插入 |
| `tests/*` | 解析/往返/编辑/诊断/UI/页面检查 |

当前包版本 1.0.0，API 13；三个系统分别是核心、页面、UI。

### 1.2 `.bib` 在哪些地方是硬耦合

1. **数据模型绑死源文本**：`bib-file` 保存 `source`、`items`、`start/end`，
   `bib-entry` / `bib-field` 保存 `raw` / `style` / `start/end`；
   “未编辑写 raw、编辑后重建”是当前保证。
2. **保存语义是“写回 .bib 文件”**：`save-file` 写完后重新解析文件、
   把新 raw/offset 收回对象（`%adopt-parsed-file`）；`save-all` 按文件保存。
3. **数据库以“多个 .bib 文件”为单位**：`bib-database` 有 `files` /
   `file-index`，重复 key 跨文件保留，查找按加载顺序。
4. **UI 命中 .bib**：`o` 打开 `.bib`、`s` 保存当前 `.bib`、`g` 重读文件，
   编辑器标题/消息都是 `.bib`；`bibtex-mode` 直接编辑源文件。
5. **上游按 `.bib` 路径加载**：`eikonal.latex` 的 `load-bibliography-database`
   把 `\bibliography{refs}` 解析成 `refs.bib` 再 `ebib:load-file`；
   `eikonal.eikon` 的页头 `eikonal-bibliography` 也是 `.bib`，通过运行时
   `MAKE-BIB-DATABASE` + `LOAD-FILE` 建书级库。
6. **测试以字节往返为验收**：未编辑文件必须逐字节一致；这是旧版的核心承诺。
7. **包元数据**：`:file-types ("bib")`，描述是“BibTeX/BibLaTeX database manager”。

### 1.3 为什么现在要换

- **数据模型太窄**：`.bib` 只有“key + type + 字段”，装不下阅读状态、评分、
  标签、集合、附件、笔记、稳定 id、条目间关系、导入来源。
- **raw/offset 机制占了核心一半复杂度**：所有编辑都要维护“原文 + 解析值”两份，
  保存后还要重解析、收回对象；原生格式可以直接“模型即文件”，删掉这一层。
- **`.bib` 语法反噬 UI**：花括号、引号、`#` 拼接、`@string` 宏、字段大小写、
  crossref 的隐式继承，都会泄漏到编辑器和诊断里；原生格式的字段就是普通字符串。
- **多文件语义尴尬**：同名 key 跨文件、按加载顺序查找、每文件单独保存；
  个人文献库更适合“一个库一个文件”，跨库用明确的库切换。
- **“管理论文和书籍”不是“管理引用键”**：需要条目级的阅读/整理/附件/笔记，
  这些在 `.bib` 里只能塞进 `annote` / `file` / `keywords` 之类的旁门字段。
- **上游也在迁就 .bib**：latex 和 eikon 都在解析 `.bib` 路径；原生库可以让
  上游按“库文件”加载，`.bib` 只在旧项目兼容时出现。

### 1.4 继续保留的东西

- 核心 headless：只依赖 UIOP，能在普通 SBCL 里跑测试。
- citation backend 协议、`:plain` / `:latex`、page 的 citation 对象与
  `*citation-opener*` / `*citation-database-provider*` / `*citation-text-provider*`。
- key 生成规则（作者姓 + 年份 + 标题词）与冲突后缀。
- 诊断模型、`*Ebib*` 列表/条目编辑器的命令习惯、离屏 UI 检查方式。
- “ebib 不管参考文献排版”的边界；`.bbl` 仍由 latex 侧生成。

---

## 2. 目标与非目标

### 2.1 目标

1. **一个原生文献库**：一个 `.ebib` 文件装下一个库的全部条目、集合、标签、
   设置和（可选的）附件引用；打开/保存/关闭是库级操作。
2. **论文与书籍都放得下**：article / book / chapter / proceedings / thesis /
   report / webpage / software / dataset 等类型；书籍可以有章节关系、
   版本、丛书、出版社等字段。
3. **比 .bib 多的管理能力**：标签、集合、阅读状态、评分、附件（PDF 链接）、
   笔记、条目关系、稳定 id、别名、导入来源。
4. **交互继续像 ebib**：索引缓冲区 + 条目缓冲区 + 字符串/日志缓冲区；
   标记、批量、过滤、排序、虚拟库、多库切换、引用插入。
5. **`.bib` 不再是运行时格式**：提供导入/导出与一次性迁移；旧 `.bib` 只读打开。
6. **可靠**：原子保存、备份、外部修改检测、诊断、损坏恢复；原生往返幂等。
7. **可演进**：格式带版本号；未知键保留；模型/存储分层，将来可换目录式存储。
8. **不破坏上游**：`eikonal.latex` 能直接从 `.ebib` 生成 `.bbl`；
   `eikonal.eikon` 的页头可以指向 `.ebib`；page 层不需要知道存储细节。

### 2.2 非目标（v1 明确不做）

- 参考文献表排版、`.bst`、运行 `bibtex` / `biber`；仍由 `eikonal.latex` 负责。
- CSL / Zotero / Mendeley 同步、DOI/arXiv 在线抓取、网络访问。
- PDF 全文索引、PDF 批注、OCR、引用网络分析。
- 多用户并发编辑、云同步、数据库服务器。
- 完整 BibLaTeX 数据模型（`@xdata` / `@set` 等仍按普通条目导入）。
- 结构化作者姓名的长期存储（v1 仍以 BibTeX 风格字符串为准，见 §14）。
- 目录式“一条目一文件”存储（v1 只留协议接口，不实现）。

---

## 3. 领域模型

### 3.1 术语

| 术语 | 含义 |
| :--- | :--- |
| **library（文献库）** | 一个 `.ebib` 文件，是保存单位；有名字、id、设置、条目。 |
| **database（数据库）** | 运行时打开的一组 library；有默认库，供引用/查询跨库查找。 |
| **entry（条目）** | 一篇论文、一本书、一个章节……有稳定 `id` 和对外 `key`。 |
| **field（字段）** | 条目的书目字段，如 `author` / `title` / `year`；有序、值为字符串。 |
| **metadata（元数据）** | 不属于书目字段的管理数据：标签、集合、状态、评分、附件、笔记、关系。 |
| **collection（集合）** | 库内的树状分类，类似文件夹；一个条目可属于多个集合。 |
| **tag（标签）** | 扁平的字符串标记，可多个；用于过滤和批量操作。 |
| **virtual library（虚拟库）** | 保存的查询结果视图，只读；对应 ebib 的 virtual database。 |

### 3.2 条目（entry）

```lisp
entry
  id            ; 稳定 id（ULID 风格，26 字符），创建后不变
  key           ; citation key，库内唯一，可改；对外引用用它
  type          ; "article" / "book" / ...，小写字符串
  fields        ; 有序 alist：("author" . "Knuth, Donald E.") ...
  tags          ; 字符串列表
  collections   ; 集合 id 列表
  status        ; "unread" / "reading" / "read" / "reference" / "abandoned"
  rating        ; 0–5 整数，0 = 未评分
  added         ; ISO-8601 字符串
  modified      ; ISO-8601 字符串
  read-at       ; 读完时间，可空
  attachments   ; attachment 列表
  notes         ; 短笔记，多行字符串；长笔记后续用 note-file
  note-file     ; 可选：外部长笔记路径
  relations     ; relation 列表（crossref / in-book / translation-of / related）
  aliases       ; 旧 key 列表，改名后仍可解析
  provenance    ; 导入来源：source / source-key / imported / batch
  extra         ; 本版本不认识的键，原样保留
```

约定：

- `id` 是内部身份，关系、附件、引用对象将来都可以用它；`key` 是 BibTeX/LaTeX
  的对外句柄。v1 的 citation 仍存 `key`（见 §14），改名时旧 key 进 `aliases`。
- `fields` 有序；字段名统一小写；值一律字符串（可多行）；未知字段不丢。
- `author` / `editor` 仍是 BibTeX 风格字符串（`"Knuth, Donald E. and ..."`），
  显示/排序/生成 key 时按顶层 ` and ` 拆分；结构化作者姓名留到后续版本（§14）。
- 条目类型和字段的“必填”只是警告，不阻止保存；与 ebib 的 required fields 一致。

### 3.3 字段（field）

```lisp
field
  name    ; 小写字符串
  value   ; 字符串，可含换行
```

不再有 `raw` / `style` / `start` / `end` / `dirty-p`。原生格式写的就是 canonical
值；导入 `.bib` 时把花括号/引号/`#` 拼接/`@string` 全部展开成普通字符串。

### 3.4 集合与标签

```lisp
collection
  id      ; 稳定 id
  name    ; 显示名；v1 要求同级唯一
  parent  ; 父集合 id 或 NIL
  order   ; 同级排序号
```

- 集合是树；条目的 `collections` 存集合 id，不存路径。
- 删除集合不删除条目；变成“未分类”。
- 标签是扁平字符串，大小写不敏感比较、保留原大小写显示；v1 不做标签层级。
- 条目可以没有标签/集合。

### 3.5 附件（attachment）

```lisp
attachment
  id      ; 稳定 id
  kind    ; "pdf" / "ps" / "html" / "file" / "url"
  path    ; 相对 library 文件目录的路径（优先），或绝对路径 / URL
  label   ; 显示名，如 "preprint" / "published"
  sha256  ; 可选；用于重复检测/迁移校验
  added
```

- v1 只存链接，不把二进制塞进 `.ebib`；可选“复制进库目录 `files/`”作为
  导入选项（默认关闭）。
- 打开附件走 `f`：优先系统查看器；若 `eikonal.pdf` 可用，`.pdf` 可进内置查看器。
- 文件不存在时标红/诊断，但不阻止打开库。

### 3.6 笔记

- `notes`：条目内的短笔记，多行字符串；在 `*Ebib Note: key*` 里编辑。
- `note-file`：可选的外部长笔记（`.md` / `.eikon`），只存路径；v1 可以先不做
  编辑器，只提供“打开/创建笔记文件”命令。
- 不把笔记塞进 `annote` 字段；导入时 `annote` → `notes`（§9）。

### 3.7 关系（relation）

```lisp
relation
  type    ; "crossref" / "in-book" / "translation-of" / "related"
  target  ; 目标条目 id
```

- `crossref`：字段继承，替代 `.bib` 的 `crossref` 字段；循环检测。
- `in-book`：章节 → 书；不影响字段继承，可用于“打开所属书”。
- `translation-of` / `related`：展示/跳转用，v1 不做复杂语义。
- 导入时 `crossref = {key}` 变成 `:crossref` 关系；导出时反向生成字段。

### 3.8 库与数据库

```lisp
library
  path / name / id / format-version / revision
  entries / entry-index / key-index / tag-index / collection-index
  collections / strings / settings / saved-searches
  diagnostics / dirty-p / read-only-p / transient-p
```

```lisp
database
  libraries          ; 打开的库，按加载顺序
  library-index      ; path -> library
  default-library    ; 引用/命令默认作用域
```

- 一个 `.ebib` 文件 = 一个 library；一个 database 可以打开多个 library。
- 跨库查找：先默认库，再按加载顺序；重复 key 保留并诊断，不静默合并。
- `read-only-p`：`.bib` 自动导入的临时库、虚拟库、只读文件。
- `transient-p`：来自 `.bib` 的临时库；保存时必须另存为 `.ebib`。

### 3.9 类型与字段 schema

v1 内置类型（字符串，大小写不敏感）：

| 类型 | 必填（警告） | 常用可选 |
| :--- | :--- | :--- |
| `article` | author, title, journal, year | volume, number, pages, doi, issn |
| `book` | author/editor, title, publisher, year | edition, series, volume, isbn, address |
| `inbook` | author, title, booktitle, year | editor, pages, publisher, chapter, edition |
| `incollection` | author, title, booktitle, year | editor, pages, publisher, chapter |
| `inproceedings` | author, title, booktitle, year | editor, pages, organization, publisher |
| `phdthesis` / `mastersthesis` | author, title, school, year | address, type |
| `techreport` | author, title, institution, year | number, type, address |
| `unpublished` / `preprint` | author, title, year | note, url, eprint, howpublished |
| `online` / `webpage` | title, url | author, year, urldate |
| `software` / `dataset` | title, year | author, version, url, doi |
| `misc` | title | author, year, note, url |

- 未知类型允许存在，只给 `:unknown-type` 警告；字段不丢。
- 字段表可配置（名称、标签、是否多行、是否 name-list）；第一版用内置表 +
  `:extra` 字段，不做用户自定义 schema 的 UI。
- `type` 用字符串而不是 keyword，避免导入任意类型时污染 keyword 包。

### 3.10 id / key 规则

- `id`：26 字符 Crockford Base32（时间戳 + 随机），创建时生成；
  条目改名、换库都不变；导出 `.ebib` 子集时保留 id，重新导入可复用。
- `key`：库内唯一；建议 `[A-Za-z0-9:._-]+`；不能含空格、逗号、花括号。
  重名策略 `:error` / `:suffix`；导入时另有 `:skip`（保留已有条目）。
- 改 key：旧 key 自动进 `aliases`；`find-entry` 先查 key 再查 aliases；
  导出 `.bib` 时只写当前 key，旧 `.tex` 的 `\cite{old}` 不自动改，
  由用户决定是否更新（原生 `.eikon` 里的 citation 对象可以后续做批量改写）。
  别名冲突（两个条目声明同一个旧 key）时当前 key 优先，并给 `:duplicate-alias`
  诊断；不让别名解析变成隐式覆盖。
- 关系/附件一律用 id，不用 key；这样改 key 不会断关系。

### 3.11 论文与书籍怎么落

- **期刊论文**：`article`；`journal` / `volume` / `number` / `pages` / `doi`。
- **会议论文**：`inproceedings`；`booktitle` / `pages` / `organization`。
- **预印本**：`unpublished` 或 `online`；`eprint` / `url` / `note` 放版本信息。
- **书**：`book`；`publisher` / `edition` / `series` / `isbn`；物理书可加
  `location` / `shelf` 等额外字段（不内置 schema，不阻止）。
- **书的章节**：单独一条 `incollection` / `inbook`，用 `:crossref` 指向书
  （继承 `booktitle` / `publisher` / `year`），或 `:in-book` 做展示跳转；
  **不把章节塞进书条目的字段里**，这样章节有自己的页码、作者、阅读状态。
- 书和章节是两条 entry；列表里 `F` 跟 crossref，`in-book` 可以做成
  “打开所属书”的命令（v1 可只做 `F`）。
- 阅读状态/评分/标签/集合属于条目元数据，不写进 `note` 字段；一本书读完和
  一章读完互不影响（各自 status）。

---

## 4. 数据库格式

### 4.1 文件与扩展名

- 扩展名 **`.ebib`**；一个文件一个库。
- UTF-8、LF；文件末尾一个换行。
- 第一行是生成的注释头（reader 忽略），便于编辑器识别：
  `;;; -*- mode: lisp; coding: utf-8; -*-`
- 顶层只有一个 form：`(ebib-library ...)`。
- 附件默认放在库文件同目录的 `files/` 下（可选），也可以指向任意路径。

### 4.2 顶层结构

```lisp
(ebib-library
 :format 1
 :id "01JC3ZK8V7Q9M2T4R6X8B0N1P5"
 :name "Math"
 :created "2026-12-08T10:00:00+08:00"
 :modified "2026-12-08T10:12:31+08:00"
 :revision 7
 :settings
 (:default-type "article"
  :key-template "<author><year><title>"
  :sort ("author" "year" "title")
  :columns ("mark" "key" "type" "year" "author" "title" "status"))
 :strings
 (("jcp" . "Journal of Chemical Physics"))
 :preamble nil
 :collections
 ((:id "01JC3ZK8V7Q9M2T4R6X8B0N1P6"
   :name "Reading"
   :parent nil
   :order 0)
  (:id "01JC3ZK8V7Q9M2T4R6X8B0N1P7"
   :name "NLP"
   :parent "01JC3ZK8V7Q9M2T4R6X8B0N1P6"
   :order 0))
 :saved-searches
 ((:name "Unread NLP"
   :query "tag:nlp -status:read"
   :sort ("year" "author")))
 :entries
 (...))
```

- `:format` 必填；缺失/不认识 → 明确错误，提示迁移。
- `:strings` 只服务于导入/导出和“插入缩写”命令；原生字段值不写宏语法。
- `:preamble` 只为回写 `.bib` 保留；原生 UI 不编辑，最多只读查看。
- `:saved-searches` 是虚拟库的定义；查询语法见 §5。
- 未知顶层键进 `:extra`，写回时原样保留。

### 4.3 条目结构

```lisp
(:id "01JC3ZK8V7Q9M2T4R6X8B0N1P8"
 :key "knuth1984"
 :type "article"
 :fields
 (("author" . "Knuth, Donald E.")
  ("title" . "Literate Programming")
  ("journal" . "The Computer Journal")
  ("year" . "1984")
  ("volume" . "27")
  ("number" . "2")
  ("pages" . "97--111"))
 :tags ("programming" "classic")
 :collections ("01JC3ZK8V7Q9M2T4R6X8B0N1P6")
 :status "read"
 :rating 5
 :added "2026-12-08T10:00:00+08:00"
 :modified "2026-12-08T10:00:00+08:00"
 :read-at "2026-12-07T22:10:00+08:00"
 :attachments
 ((:id "01JC3ZK8V7Q9M2T4R6X8B0N1P9"
   :kind "pdf"
   :path "files/knuth1984.pdf"
   :label "paper"
   :sha256 "…"
   :added "2026-12-08T10:00:00+08:00"))
 :notes "重读第 3 章；key 生成规则可再简化。"
 :relations
 ((:type "crossref" :target "01JC3ZK8V7Q9M2T4R6X8B0N1PA"))
 :aliases ("knuth84")
 :provenance
 (:source "refs.bib"
  :source-key "knuth1984"
  :imported "2026-12-08T10:00:00+08:00"
  :batch "migrate-2026-12-08"))
```

省略规则：空列表/`nil` 可以省略；读入时补默认值；写出时省略空值，保持文件紧凑。
但**不要**为了紧凑把字段合并成一行——一个字段一行，便于 diff 和手工修补。

### 4.4 编码规则

| 项 | 规则 |
| :--- | :--- |
| 字符串 | 双引号；`\"`、`\\`、`\n`、`\t` 转义；其余字符原样（UTF-8） |
| 关键字 | 只允许固定结构键（`:format` `:entries` `:fields` …）；用户数据用字符串 |
| 字段名 | 小写字符串；导入时保留原顺序，名称统一小写 |
| 类型/状态 | 小写字符串；比较大小写不敏感 |
| 日期 | ISO-8601 字符串，带时区；只读投影解析 |
| 整数 | 十进制；`rating` 0–5 |
| 布尔 | `t` / `nil`，避免 `:true` 之类的方言 |
| 路径 | 优先相对库文件目录；写回不强制改写，运行时解析 |
| 注释 | 只支持 `;` 行注释；写入器不保留用户注释（文档明确） |
| 未知键 | 读入 `:extra`（键名存字符串），写回追加；不因未知键拒绝整个文件 |

### 4.5 Reader / Writer

**Reader** 走 eikonal 的 data-read 风格（参考 `eikonal/code/package/descriptor.lisp`
的 `read-sexp-data`，但不依赖 eikonal）：

- `with-open-file`，UTF-8；绑定 `*read-eval* nil`、`*read-circle* nil`、
  `*read-base* 10`，`*package*` 用 CL-USER（让 `nil` / `t` 读成 CL 符号）；
- 只读一个顶层 form；空文件或多于一个 form 报错；
- 读完后走 `validate-library-form`：只允许列表、字符串、整数、`t`/`nil`、
  固定结构 keyword、点对（仅 `:strings`）；已知结构键白名单，未知键转成
  `:extra` 里的字符串；拒绝 `#S` 结构、路径名、数组、循环等非数据对象；
- 限制文件大小、嵌套深度、字符串长度；用 `file-position` 反算行/列；
- 自定义 tokenizer 不作为第一版要求；如果以后 `.ebib` 要处理不可信输入，
  再在 `read-library-data` 后面加，不改变上层 API。

**为什么不用裸 `read`**：裸 `read` 在 `*read-eval*` 为 T 时会执行 `#.`，也能
构造任意对象；我们只把它当 tokenizer，读完立刻走白名单 validator，并保持
`*read-eval* nil` / `*read-circle* nil`。这比自写 tokenizer 少一个实现，又保持
eikonal 的数据读取风格。

**Writer**：

- `prin1` + `*print-pretty* t` / `*print-case* :downcase` / `*print-circle* nil`，
  固定顶层/条目/字段顺序；同一实现下输出稳定，便于测试和 diff；
- 顶层顺序固定；条目按库内顺序；字段按存储顺序；
- 目标布局：2 空格缩进、一个字段一行；先用 `prin1` pretty 验证，若布局不够
  可读/diff 友好，NL1.1 再加一个小的显式 writer，输出仍走同一 `write-library-data`；
- 先写临时文件，`finish-output`，再 rename（§4.6）；不做“直接覆盖原文件”。

### 4.6 保存与一致性

```text
save-library:
  1. 校验（key 唯一、id 唯一、关系目标存在、集合父存在……）
  2. 若目标已存在且磁盘 revision/mtime 与内存不一致 → 询问/报错（:force 覆盖）
  3. 写 <file>.tmp（同目录）
  4. finish-output + fsync（平台支持时）
  5. rename <file>.tmp → <file>（原子）
  6. 更新内存 revision/modified；清 dirty
```

- **备份**：覆盖前把旧文件复制为 `<file>.bak`（只保留一份）；可选
  `backups/<timestamp>.ebib`，v1 先做 `.bak`。
- **保存失败**：临时文件不 rename，原文件不动；报错保留 dirty。
- **外部修改**：内存保存 `:revision` 和读入时 mtime；保存前比对；不一致时
  提示“磁盘上的库已变化”，让用户选择重读/覆盖/另存。
- **只读库**：`.bib` 临时库、虚拟库、文件权限不足时 `read-only-p`；保存命令
  给出明确替代（另存 `.ebib` / 物化虚拟库）。
- **自动保存**：v1 不做；崩溃恢复靠 `.bak` 和编辑器自身的 autosave（后续）。

### 4.7 为什么 v1 用单文件

| 维度 | 单文件 `.ebib` | 目录（一条目一文件） |
| :--- | :--- | :--- |
| 打开/保存 | 一次读/一次写，简单 | 多次 I/O，需要 manifest |
| 原子性 | 临时文件 + rename 即可 | 多文件事务，较难 |
| diff | 条目内字段级；条目顺序变了会放大 | 最好，按条目 |
| 分享/备份 | 一个文件 | 目录/压缩包 |
| 附件 | 同目录 `files/` | 可放库内 |
| 大库（1 万条） | 约 5–10 MB，重写可接受 | 文件数多，扫描慢 |
| 并发编辑 | 整文件冲突 | 条目级冲突 |

结论：个人库、单人编辑、以“库”为单位保存，单文件更简单可靠；`id` 已经稳定，
将来要拆目录只改 store，不动模型/UI。目录式存储作为 `library-store` 协议的
第二个实现，等第一版稳定后再评估。

不用 SQLite / JSON 的理由：

- SQLite 要外部 C 库/二进制依赖，破坏“核心只依赖 UIOP、普通 SBCL 可跑”的约束；
  数据库文件也不能直接 diff/手工修。
- JSON 表达不了 Lisp 的列表/符号/alist，读进来还要做一层形状映射；S-expression
  本来就是 Lisp 的语法，`print`/自写 reader 都能直接工作。
- 文本 + git + 原子替换符合 eikonal 其它包（`.eikon` / `.md`）的工作流；
  出问题时可以用编辑器打开看，不需要专门工具。
- 代价是“大库全量重写”和“没有 SQL 查询”；前者在 1 万条量级可接受，后者用
  内存索引 + 查询 AST 补。

### 4.8 版本与迁移

- `:format 1` 是本规划的第一版格式（不是旧 `.bib` 产品）；以后加字段只做
  “向后兼容的增量”，读旧格式时补默认值。
- 破坏性变化升 `:format`，提供 `migrate-library`：
  - 读旧格式 → 在内存升级 → 写新格式（先备份）；
  - 迁移是幂等的；重复运行不重复改；
  - 未知 `:extra` 原样带过去。
- 文件里保留 `:revision`；每次保存 +1；用于外部修改检测和诊断，不作为业务 id。

### 4.9 现有 Lisp 持久化/数据库调研（2026-12-08）

> 结论先说：没有找到同时满足“单文件 + 文本 S-expression + 自有 schema +
> headless 纯 CL”的现成库；第一版仍按 §4 自写最小存储层。调研过的方案与取舍如下。

| 方案 | 形态/格式 | 可用之处 | 不适合第一版的点 |
| :--- | :--- | :--- | :--- |
| [cl-naive-store](https://gitlab.com/naive-x/cl-naive-store) / [cl-naive-documents](https://gitlab.com/naive-x/experimental/cl-naive-documents) | plist 文档库；人类可读文件、分片、内存索引、lazy；MIT | 最接近“可读文本 + 索引 + 文档”；store 稳定（商用）、2019 年进过 Quicklisp，documents 是后继实验版 | 目录/分片存储，不是单文件；自带 multiverse/universe/store/collection 层级与查询/版本模型；依赖较重（cl-fad/uuid/local-time/ironclad/lparallel/cl-naive-ptrees 等）；当前 Quicklisp dist 未收录，需手工依赖 |
| [cl-prevalence](https://github.com/40ants/cl-prevalence) | 对象 prevalence；CLOS 对象 + snapshot/transaction log；sexp 或 XML；LLGPL | 成熟 fork、Quicklisp、`index-on`、事务/备份 | 目录 + snapshot/log，不是单文件；对象模型/序列化与我们的格式不同；sexp 反序列化按 reader 语义读入，需信任文件；LLGPL |
| [cl-reldb](https://git.sr.ht/~hajovonta/cl-reldb) | 纯 CL 嵌入式关系库；SQL/SQLite 兼容、B+tree、二级索引；MIT | 无 FFI、单 ASDF、索引/查询规划完整 | 非常新（仓库仅数周）；SQL schema/二进制页，不是文本 S-expression；成熟度未验证 |
| [pagetree](https://github.com/modus-lisp/pagetree) | 纯 CL KV；COW B+tree、页缓存、崩溃原子提交；MIT | 无依赖、原子提交、可做底层 KV | 只是 KV，没有文档/字段/查询；自述 research/educational，版本 0.0.1 |
| [SQLite](https://repo.or.cz/cl-sqlite.git) + [Mito](https://github.com/fukamachi/mito) | C/SQLite 单文件；ORM/迁移 | 最成熟、ACID、索引、1 万条轻松 | C FFI/二进制；SQL schema 而不是自有文本格式；违背“核心只依赖 UIOP” |
| [bknr.datastore](https://github.com/bknr-datastore/bknr-datastore) | CLOS 对象库；事务日志/snapshot、索引、blob | 功能全、生产用过 | 目录 + 二进制 snapshot/log；单 datastore/进程；依赖重、年代久；不是文本格式 |
| [Elephant](http://common-lisp.net/project/elephant/) | 对象数据库（BDB/SQL 后端） | 曾经的标准方案 | 已不维护；依赖重；格式/模型都不合 |

Quicklisp 2026-01-01 dist 里可直接装的是 **cl-prevalence / bknr.datastore /
cl-sqlite / Mito**；cl-naive-store 虽在 2019 年进过 dist，但当前 dist 未收录；
cl-naive-documents / cl-reldb / pagetree 需要手工从 GitLab / SourceHut / GitHub
取。这一点也影响“引一个库是否真的省事”的判断。另外 `cl-store` / `cl-conspack`
只是序列化库，不提供索引/查询/事务，不能当数据库用。

为什么第一版不直接采用：

1. **格式是产品的一部分**：需求明确要“自己的数据库格式”，可读、可 diff、可手工修；
   上面只有 cl-naive-store/documents 接近，但它把库变成目录/分片，和已确认的
   “单文件 `.ebib`”冲突。
2. **我们要的“数据库”很小**：文档模型 + 主键/标签/集合/年份索引 + 查询 AST +
   原子保存；M1–M2 约 10 人日。引入通用库的学习、适配、锁定成本不一定更低。
3. **依赖/许可/安全**：cl-prevalence 是 LLGPL 且 sexp 反序列化依赖 reader；
   SQLite/BDB 要 C 库；bknr/Elephant 重且旧；cl-reldb 太新。
4. **上游约束**：`eikonal.ebib` 核心要 headless、只依赖 UIOP；SQLite/BDB 会破坏这一点。

保留的接口：`library-store` 协议（`load` / `save-entry` / `delete-entry` /
`save-library`）。第一版只实现 `:sexp-file`；如果将来：
- 需要目录/分片/更大库 → 评估 `:cl-naive-store` 后端；
- 需要 ACID/多进程/SQL → 评估 `:sqlite`（cl-sqlite）或 `:cl-reldb` 后端。

模型/API/UI 不变，`.ebib` 仍是交换/导出格式。

可选的 1–2 天 spike（不进关键路径）：用 cl-naive-store 的 collection 存 1 万条
entry plist，测加载/查询/保存；若通过且愿意把第 1 条改成目录式，再改 §4/§12。
否则按本文继续。实施切片、拥有文件与验收清单见
[NL1](../../eikonal/documentation/tasks/NL1-native-library.md)。

---


## 5. 查询、索引与虚拟库

### 5.1 内存索引

打开库时构建，编辑时增量更新：

- `entry-index`：id → entry
- `key-index`：key → entry（含 aliases 的单独表）
- `type-index`：type → entries
- `year-index`：year → entries（从 `year` 或 `date` 投影）
- `tag-index`：tag → entries
- `collection-index`：collection id → entries
- `status-index`：status → entries
- `text-cache`：entry id → 小写拼接文本（字段 + 笔记 + 标签），编辑时失效

索引是缓存，不是真相；任何写操作后按需重建受影响项，打开/导入时全量构建。

### 5.2 查询语法

面向用户是“过滤条”，内部是 AST：

```text
query   := or
or      := and ("|" and)*
and     := unary (("&" | 空白) unary)*
unary   := "-" unary | "(" query ")" | term
term    := field ":" value | bare
field   := author | editor | title | year | type | tag | collection
         | status | rating | notes | key | any
value   := quoted | bare
```

- 裸词 = 在所有字段 + 笔记 + 标签里做大小写不敏感子串匹配。
- `field:value` 默认子串匹配；支持 `=` / `!=` / `~` / `>=` / `<=` / `>` / `<`：
  - `year:>=1980`、`rating:>=4`、`status:read`、`tag:nlp`。
- `-term` 取反；`|` 或；空白或 `&` 与；括号分组。
- 示例：

```text
author:knuth year:>=1980
"literate programming" -status:read
tag:nlp | tag:classic
collection:Reading -type:book
```

- 虚拟库 = `(name, query, sort)`；只读视图，可“物化”为新集合/新库；
  对应 ebib 的 virtual database（`&` / `|` / `~` / `V`）。
- 保存的搜索存在 `:saved-searches`，跨会话保留；ebib 的过滤器是临时的，
  这里是有意增强。

### 5.3 排序与列

- 排序：多键（`author`, `year`, `title`, `added`, `modified`, `key`, `rating`），
  每键可升降；空值排最后；稳定排序。
- 列表列可配置：`mark`, `key`, `type`, `year`, `author`, `title`, `status`,
  `tags`, `rating`, `added`；默认 7 列，宽度截断。
- 过滤/排序是视图状态，不写入条目；默认排序存在 library settings。

### 5.4 性能预算（验收目标）

| 场景 | 目标 |
| :--- | :--- |
| 打开 1 万条库 | < 500 ms（本地 SSD） |
| 保存 1 万条库 | < 500 ms |
| 子串查询 1 万条 | < 50 ms |
| 标签/集合过滤 | < 10 ms |
| 编辑一条并刷新列表 | < 50 ms（不重解析全库） |
| 内存 | 1 万条 < 200 MB |

这些是设计目标，M2 先用生成数据测；达不到就砍功能或换索引，不推迟。

---

## 6. 核心 API

### 6.1 库生命周期

```lisp
(ebib:make-database)                         ; 空 database
(ebib:open-library database path &key if-loaded)
(ebib:create-library database path &key name id)
(ebib:close-library library &key save)
(ebib:save-library library &key path force)
(ebib:save-all database)
(ebib:reload-library library &key force)
(ebib:library-path library)
(ebib:library-name library)
(ebib:library-entries library)
(ebib:database-libraries database)
(ebib:default-library database)
```

`open-library` 按扩展名分派：

- `.ebib` → 原生 reader；
- `.bib` → `eikonal.ebib.bib` 导入为 `transient-p` + `read-only-p` 的临时库，
  给一条“这是兼容视图，请迁移”的消息；如果该可选系统没有加载，给明确错误
  “旧版 .bib 导入器未加载”，而不是静默失败；
- 其他 → 错误。

### 6.2 条目 CRUD

```lisp
(ebib:find-entry database key &key library all)
(ebib:find-entry-by-id database id)
(ebib:all-entries database &key library)
(ebib:add-entry library &key key type fields tags collections)
(ebib:delete-entry entry &key purge)
(ebib:rename-entry-key entry new-key &key if-duplicate)
(ebib:set-entry-field entry name value)
(ebib:set-entry-fields entry fields)
(ebib:remove-entry-field entry name)
(ebib:set-entry-type entry type)
(ebib:entry-field entry name &key inherit database)
(ebib:entry-fields entry)
(ebib:entry-key entry)
(ebib:entry-type entry)
(ebib:entry-authors entry)
(ebib:entry-author entry)
(ebib:entry-year entry)
(ebib:entry-title entry)
```

- `add-entry` 自动生成 `id`；key 为空时按模板生成并保证唯一。
- `delete-entry` 默认软删除（内存里移除，保存时消失）；`purge` 也清掉关系/别名。
- `set-entry-fields` 按给定顺序整体替换，保留未知字段由调用方决定。
- `entry-field` 默认沿 `:crossref` 关系继承；第二返回值是提供值的字段对象
  （保持现有语义）。

### 6.3 元数据

```lisp
(ebib:entry-tags entry)
(ebib:add-entry-tag entry tag)
(ebib:remove-entry-tag entry tag)
(ebib:set-entry-collections entry collection-ids)
(ebib:set-entry-status entry status)
(ebib:set-entry-rating entry rating)
(ebib:set-entry-notes entry text)
(ebib:add-attachment entry path &key kind label copy)
(ebib:remove-attachment entry attachment)
(ebib:open-attachment attachment)
(ebib:add-relation entry type target)
(ebib:remove-relation entry relation)
(ebib:entry-relations entry)
```

### 6.4 查询

```lisp
(ebib:find-entries database &key query tag collection status type year
                              library sort)
(ebib:parse-query string)
(ebib:run-query database query &key sort)
(ebib:saved-searches library)
(ebib:save-search library name query &key sort)
(ebib:delete-search library name)
```

### 6.5 导入/导出/迁移

```lisp
(ebib.bib:import-bibtex database path &key into merge-policy dry-run)
(ebib.bib:import-bibtex-files database paths &key ...)
(ebib.bib:export-bibtex library path &key entries)
(ebib:export-library library path &key entries)
(ebib.bib:migrate-bib-files source-directory target-path &key ...)
```

- `eikonal.ebib.bib` 是独立系统；核心不依赖它。
- `import-bibtex` 返回 report：新增/更新/跳过/重复/诊断/丢弃的注释数。
- `dry-run` 只读源、在内存构建、打印报告，不写目标。

### 6.6 旧 API 兼容层

保留一个主版本（2.x），3.0 再删：

| 旧 API（1.x） | 新 API（2.x）行为 |
| :--- | :--- |
| `make-bib-database` | `make-database` 的别名 |
| `load-file` | 按扩展名分派到 `open-library`（`.bib` → 临时只读库） |
| `save-file` | `save-library`；临时库报错并提示另存 `.ebib` |
| `save-all` | `save-all` |
| `all-entries` / `find-entry` / `find-entries` | 语义不变，跨库 |
| `bib-entry-key` / `bib-entry-type` | `entry-key` / `entry-type` 的别名 |
| `bib-entry-fields` | `entry-fields` 的别名 |
| `entry-field` / `set-entry-field` / `entry-author` / `entry-year` / `entry-title` | 不变 |
| `bib-entry-file` | 返回条目所属 library（类型变了，UI 要改） |
| `bib-file-*` / `bib-source-item` / `bib-field-*` | 不再导出；仅 `eikonal.ebib.bib` 内部使用 |
| `parse-bib-text` / `write-bib-file` | 移到 `eikonal.ebib.bib`，核心不再导出 |

兼容层的目的：`eikonal.latex` 和 `eikonal.eikon` 可以按原符号继续工作，
等两边都切到 `open-library` 后再删。不要为了兼容把原生模型重新塞回
`bib-file` / raw 语义。

**已知不兼容点**：`bib-entry-file` 的返回值从 `bib-file` 变成 `library`，
所有继续对它调用 `bib-file-database` / `bib-file-path` 的 UI 代码必须改；
`bib-file-*` 不再有原生等价物。这个断点放在 M4/M6 一起处理，不靠兼容层硬撑。

---

## 7. UI 与运行逻辑（对照 ebib）

### 7.1 缓冲区

| 缓冲区 | 作用 | 对应 ebib |
| :--- | :--- | :--- |
| `*Ebib*` | 当前库的条目列表；标记、过滤、排序、批量、引用 | index buffer |
| `*Ebib Entry*` | 条目字段编辑（Key/Type/fields） | entry buffer |
| `*Ebib Strings*` | `@string` 缩写表（导入/导出/插入用） | strings buffer |
| `*Ebib Note*` | 条目笔记（长文本） | multiline edit buffer |
| `*Ebib Log*` | 导入/诊断/错误，可跳到条目 | `*Ebib-log*` |
| `*Ebib Libraries*` | 打开/切换/关闭库（可选，先用 `o`/`1-9`） | 多 database 切换 |

v1 继续用“缓冲区 + `show-buffer`”的模型（和当前实现一致），不强行做 ebib 的
上下分屏；如果后续要更像 ebib，再加一个“列表上方 + 只读预览下方”的窗格布局，
不影响数据层。

### 7.2 `*Ebib*` 列表键位

| 键 | 命令 | 说明 | ebib 对照 |
| :--- | :--- | :--- | :--- |
| `RET` / `e` | `ebib-edit-entry` | 编辑当前条目 | `e` |
| `a` | `ebib-add-entry` | 新建（选类型/生成 key） | `a` |
| `d` | `ebib-delete-entry` | 删除（确认） | `d` |
| `E` | `ebib-rename-key` | 改 citation key | `E` |
| `m` | `ebib-toggle-mark` | 标记/取消 | `m` |
| `U` | `ebib-unmark-all` | 取消全部标记 | `;m` |
| `c` | `ebib-cite` | 插入当前条目的引用 | `p`（push） |
| `P` | `ebib-cite-marked` | 插入所有标记条目 | `;p` |
| `x` | `ebib-export` | 导出当前/标记（`.bib` / `.ebib`） | `x` |
| `M` | `ebib-import` | 导入/合并 `.bib` | `M` |
| `o` | `ebib-open-library` | 打开库（`.ebib`，或只读 `.bib`） | `o` |
| `O` | `ebib-sort` | 改排序（多键） | 无（原 `s` 冲突） |
| `C` | `ebib-close-library` | 关闭当前库 | `c` |
| `s` / `S` | `ebib-save` / `ebib-save-all` | 保存当前/全部 | `s` / `S` |
| `w` | `ebib-save-as` | 另存为 | `w` |
| `g` | `ebib-reload` | 从磁盘重读（确认） | `g` 在 ebib 是首条 |
| `G` | `ebib-goto-last` | 末条 | `G` |
| `/` | `ebib-search` | 搜索/过滤条 | `/` |
| `&` / `\|` / `~` | `ebib-filter-and` / `-or` / `-not` | 组合过滤 | `&` / `\|` / `~` |
| `V` | `ebib-show-filter` | 显示当前查询（保存为虚拟库） | `V` |
| `F` | `ebib-follow-crossref` | 跳到 crossref 父条目 | `F` |
| `f` | `ebib-open-attachment` | 打开附件 | `f` |
| `u` | `ebib-open-url` | 打开 URL | `u` |
| `t` | `ebib-edit-strings` | 缩写表 | `t` |
| `r` | `ebib-show-preamble` | 只读；只为导出 | `r` |
| `l` | `ebib-show-log` | 日志/诊断 | `l` |
| `H` | `ebib-toggle-extra-fields` | 显示/隐藏额外字段 | `H` |
| `1`–`9` | `ebib-switch-library` | 切库 | `1`–`9` |
| `n` / `p` | `ebib-next` / `ebib-previous` | 下/上一条 | `Down` / `Up` |
| `q` | `ebib-quit` | 关闭列表（未保存先确认） | `q` |
| `z` | `ebib-leave` | 离开但保留会话 | `z` |
| `?` | `ebib-help` | 键位/命令帮助 | `C`/manual |

说明：

- `c` 在 ebib 是“关闭库”，这里沿用当前实现用 `c` 引用；关闭库放 `C`，并在
  帮助里写明差异。`O` 放排序也是为了避免和 `o` 冲突。
- `g` 保留“重读”语义（当前实现），`Home`/`G` 负责首/末条；不盲抄 ebib 的 `g`。
- `;` 前缀批量操作（ebib 的 `; m` / `; x`）在 eikonal 键位系统里是否可用需要
  确认；若不可用，用 `U`、`P`、`M-x` 批量命令替代。

### 7.3 `*Ebib Entry*` 键位

```text
Key: knuth1984
Type: article

author: Knuth, Donald E.
title: Literate Programming
journal: The Computer Journal
year: 1984
```

这条缓冲区**直接可编辑**（和当前实现一致），所以不能把 `d` / `t` / `s` 之类的
可打印单键绑成命令——那会妨碍正常输入。辅助命令一律走 `C-c` 前缀或 `M-x`：

- `C-c C-c` 提交，`C-c C-k` 取消（沿用当前实现）。
- `C-c t` 标签（逗号分隔，TAB 补全已有标签）
- `C-c c` 集合（多选/树选择）
- `C-c s` 阅读状态（循环或选择）
- `C-c r` 评分（0–5）
- `C-c a` 添加附件（路径/URL，可选复制进 `files/`）
- `C-c n` 编辑笔记（打开 `*Ebib Note*`）
- `C-c f` 打开当前条目的附件；`C-c u` 打开 URL
- `C-c d` 清空当前字段；`C-c i` 插入缩写
- 字段的多行值直接在缓冲区里换行并缩进续行（沿用当前解析规则）；
  不额外绑定 `TAB` 做字段跳转，避免和缩进冲突。
- 条目缓冲区顶部可以用只读一行显示 `Status / Rating / Tags / Collections`，
  但**不作为可编辑语法**；写回只认 Key/Type/field 行。

> 具体键位在 M4 按 eikonal 的键位系统最终确认；上表是意图，不是承诺。
> 如果后续把条目缓冲区改成 ebib 那种“只读 + 单键命令”，再引入 `d`/`e`/`l`
> 等单键，并同步修改本节。

### 7.4 元数据与批量

- 标记后：`P` 引用、`x` 导出、`M-x ebib-batch-tag`、`ebib-batch-collection`、
  `ebib-batch-status`、`ebib-batch-delete`。
- 批量操作是一个事务：全部成功才改内存，失败给报告；保存仍由 `s` 触发。
- 删除是软删除；保存前可以通过重读放弃。v1 不做 undo 栈（编辑器有文档 undo，
  但列表级操作暂不接）。

### 7.5 字符串/缩写

- 显示 `name = value` 列表；`a` 新增，`e` 编辑，`d` 删除，`x` 导出。
- 原生字段值不写宏；`C-c i` 在条目编辑器里插入的是**展开后的值**（或按设置插入
  `name`，但原生格式不解释它）。默认插入展开值，避免制造“看起来像宏”的字符串。
- 保留 `:strings` 的主要理由是回写 `.bib` 和迁移；UI 不把它当核心功能。

### 7.6 日志与诊断

- `*Ebib Log*` 分三类：`:error`（不能保存/关系断）、`:warning`（缺必填、
  附件丢失、未知类型）、`:info`（导入统计）。
- 每条诊断带 library / entry key / 行列（原生格式的 reader 有行列；
  模型级诊断带条目 key）；`RET` 跳到条目。
- 打开库后有诊断时，列表模式行显示计数；`l` 查看。

### 7.7 引用插入

沿用当前两条路径：

1. **文本缓冲区**：`c` → 选 backend/命令 → 插入 `key1,key2` 或
   `\cite[pre][post]{...}`。
2. **`.eikon` 树文档**：`c` → 插入结构化 citation 对象（key/pre/post/form），
   数字/作者-年份显示由 eikon 的 provider 决定。

- 多标记时插入多个 key；citation 对象仍存 key 列表。
- 打开引用（`C-c C-o`）走 `*citation-opener*`，在 `*Ebib*` 里定位条目。
- 缺 key 的诊断、`[key?]` 降级不变。

### 7.8 与 ebib 的差异（要写进帮助）

| 项 | ebib | 本方案 |
| :--- | :--- | :--- |
| 存储 | `.bib` | `.ebib` |
| 多库 | 多个 `.bib` | 多个 `.ebib`；`.bib` 只读临时视图 |
| 虚拟库 | 临时过滤视图 | 保存的查询，可跨会话；可物化 |
| 字段 raw/多行 | raw 开关、multiline buffer | 字段值直接多行；无 raw |
| 条目缓冲区 | 只读 + 单键命令 | 直接编辑文本 + `C-c` 前缀命令（不占用可打印键） |
| `@preamble` | 可编辑 | 只读，只为导出 |
| `@string` | 字段值可用宏 | 只作缩写/导出，不参与字段解析 |
| 条目元数据 | 字段（annote/file/keywords） | 原生标签/集合/状态/评分/附件/笔记 |
| 保存 | 写回 `.bib` | 原子写 `.ebib`；`.bib` 只导出 |
| 改 key | 直接改 | 旧 key 进 aliases；提示外部引用 |
| 删除 | 立即 | 软删除，保存后消失 |
| 批量 | 标记 + 命令 | 同左，另有批量元数据 |

### 7.9 可配置项

- 默认类型、key 模板。
- 列表列与宽度、默认排序。
- 启动时预加载的库列表（`preload`）。
- 额外字段显示（`H`）。
- 新建条目时是否自动加 `added` / `modified`。
- 附件默认“链接”还是“复制进 `files/`”；附件/URL 的打开命令或系统查看器。
- 引用 backend / 默认命令（沿用 citation backend）。
- 备份保留份数（第一版固定 1）。

---

## 8. 与 eikonal 其它包的边界

### 8.1 `eikonal.latex`

- 依赖方向不变：`eikonal.latex → eikonal.ebib`，不依赖 UI/page。
- 为了兼容旧 `.bib`，latex 额外依赖 `eikonal.ebib.bib`（过渡期）；原生路径
  只依赖核心。
- `\bibliography{refs}` / `\addbibresource{refs}` 的解析顺序：
  1. 显式带 `.ebib` → 原生打开；
  2. 无扩展名 → 先找 `refs.ebib`，再找 `refs.bib`；
  3. `.bib` → 走 `eikonal.ebib.bib` 导入，给 deprecation 警告；
  4. 都没有 → 原来的“找不到参考文献数据库”错误。
- `.bbl` 生成逻辑不变：仍然从 `entry-field` / `entry-author` / `entry-year` /
  `entry-title` 取数据；`crossref` 关系对 `entry-field` 透明。
- 多库时：`\bibliography{libs...}` 可以列多个 `.ebib`；按列出顺序合并，
  重复 key 以先出现的为准并警告。

### 8.2 `eikonal.eikon`

- 页头 `eikonal-bibliography: library.ebib` 直接指向原生库；旧的 `.bib` 仍可，
  但会走临时导入并提示迁移。
- `eikon-load-document-bibliography` 现在通过运行时符号调用
  `MAKE-BIB-DATABASE` / `LOAD-FILE`；兼容层保证它继续工作。建议改为调用
  `MAKE-DATABASE` / `OPEN-LIBRARY`（语义更清楚），但可以放到 M6。
- 书级 database 的挂载方式不变：每个文档挂一个 database 对象，citation 绑定到
  该对象；真正的多书并发隔离仍按现状，不在本次改动里扩大范围。
- 如果将来 citation 要跨库，给 citation 对象加 `:library` 字段；v1 不做。

### 8.3 `eikonal.ebib.page`

- citation 对象只存 key/pre/post/form，不存条目副本；显示时查 database。
- 不感知 `.ebib` / `.bib` 差异；`citation-database` 由 eikon 或 UI 设置。
- 原生 id 暂不进入 citation；key 仍是句柄（§14）。

### 8.4 依赖图

```text
eikonal.latex      ──→ eikonal.ebib            (原生)
                   └─→ eikonal.ebib.bib        (仅旧 .bib 导入，过渡)
eikonal.eikon      ──→ (运行时符号) eikonal.ebib
eikonal.ebib.page  ──→ eikonal.ebib
eikonal.ebib.ui    ──→ eikonal.ebib.page + eikonal.ebib
eikonal.ebib       ──→ uiop（保持 headless）
eikonal.ebib.bib   ──→ eikonal.ebib + uiop
```

---

## 9. 迁移方案

### 9.1 命令

```lisp
(ebib.bib:migrate-bib-files "~/refs/" "~/library.ebib"
                            :if-duplicate :suffix
                            :merge-policy :update
                            :dry-run t)
```

- 输入：一个目录或一组 `.bib` 文件。
- 输出：一个 `.ebib`（或每文件一个库，`--per-file`）。
- 默认先 `:dry-run t`，打印：
  - 文件数、条目数、跳过的注释数；
  - 重复 key、缺 crossref、缺必填字段；
  - 将写入的目标路径和预计条目数。
- `:dry-run nil` 才写；写之前若目标存在，先备份。

### 9.2 映射规则

| `.bib` | 原生 |
| :--- | :--- |
| `@article{key, ...}` | entry：type + key + fields（顺序保留） |
| `@string{abbr = "..."}` | `library.strings`；字段值展开后写入 |
| `@preamble{...}` | `library.preamble`（仅导出用） |
| `@comment` / 条目间文本 | 不进入库；报告丢弃数量；源文件不动 |
| `crossref = {key}` | `:crossref` 关系（按 key 解析成 id）；导出时还原 |
| `annote` | `:notes`（并从 fields 移除） |
| `keywords` | `:tags`（按 `,` / `;` 拆分；去空白、去重） |
| `file` | `:attachments`（按 `:` / `;` 拆路径；kind 按扩展名；Windows 盘符不拆） |
| `timestamp` | `:added` / `:modified` 的近似值（保留字段也行，报告说明） |
| `abstract` | 普通字段（保留） |
| `doi` / `url` / `isbn` / `issn` | 普通字段（保留） |
| 未知类型 | 保留 type + 字段，`:unknown-type` 警告 |
| 未知字段 | 保留为 fields |
| 重复 key | `:suffix` / `:skip` / `:error`；默认 suffix + 报告 |
| 缺失 crossref 目标 | 保留 `crossref` 字段 + 诊断；目标存在时才转成关系 |

最后一条要明确：如果 crossref 目标缺失，导入时**保留 `crossref` 字段**（字符串），
同时给诊断；这样导出还能带回去。如果目标存在，才转成关系并移除字段。

导出时反向映射（默认开启，导出选项可关）：

| 原生 | `.bib` |
| :--- | :--- |
| `notes` | `annote` |
| `tags` | `keywords`（用 `, ` 连接） |
| `attachments`（kind 为 pdf/ps/file） | `file`（路径用 `:` 连接，BibTeX 惯例） |
| `:crossref` 关系 | `crossref = {target-key}` |
| `id` / 集合 / 状态 / 评分 | 不导出（无 BibTeX 对应；如需要，可选项写进 `note` 或自定义字段） |

`.bib` 本来表达不了原生元数据；导出是“给 LaTeX/别人用”，不是备份。
原生库自己的备份请用 `.ebib` 或 `x` 导出 `.ebib`。

### 9.3 冲突处理

- **重复 key（同一库）**：默认加 `a` / `b` 后缀，报告原 key；用户可选
  `:skip`（保留第一个）或 `:error`（中止）。
- **重复条目（不同文件、同 DOI/标题）**：v1 只报告，不自动合并；
  `:merge-policy :update` 只在 provenance `(source, source-key)` 相同时更新。
- **重复 id**：原生文件损坏，报错；不从 `.bib` 生成 id 冲突（新 id）。
- **已有目标库**：默认拒绝覆盖；`--merge` 把导入条目并入现有库，按 key 冲突策略；
  `--replace` 需显式确认并备份。

### 9.4 迁移验收

- 现有 fixtures（`simple` / `strings` / `crossref` / `comments` / `biblatex` /
  `duplicates` / `malformed` / `empty`）全部能导入；
- 条目数、key、type、字段值与 `.bib` 解析结果一致（不比较 raw）；
- `crossref` 继承、缺父、循环诊断保持；
- `annote` / `keywords` / `file` 的映射符合 §9.2；
- 导出 `.bib` 后能重新解析，语义等价（字段值、key、crossref）；
- 重复运行 `migrate` 不产生重复条目；
- 源 `.bib` 的 mtime/内容不变。

### 9.5 回滚

- 迁移从不修改源 `.bib`；
- 目标 `.ebib` 写失败不留半成品（临时文件 + rename）；
- 写前备份已有目标为 `.bak`；
- 迁移报告保存为 `migrate-<timestamp>.log`（可选）；
- 用户随时可以重新从 `.bib` 迁移；原生库里的新编辑不会回写 `.bib`，
  回滚意味着放弃这些编辑（文档要写清楚）。

---

## 10. 可靠性与错误处理

### 10.1 原子保存与备份

- 同目录临时文件 + rename；失败不覆盖原文件。
- `.bak` 保留上一版；可选 `backups/` 轮转（v1 不做）。
- 保存前校验；校验失败只警告的项照常写，错误的项阻止写并报具体条目。
- 权限/磁盘满/编码错误：报错，保留 dirty，不写半文件。

### 10.2 校验与诊断

| code | 级别 | 说明 |
| :--- | :--- | :--- |
| `:duplicate-key` | warning | 库内/跨库 key 重复 |
| `:duplicate-id` | error | 原生文件 id 重复（损坏） |
| `:missing-required-field` | warning | 类型必填字段缺失 |
| `:unknown-type` | warning | 未知类型，仍可编辑 |
| `:missing-relation-target` | warning | crossref/in-book 目标不存在 |
| `:relation-cycle` | error | crossref 循环 |
| `:missing-attachment` | warning | 附件路径不存在（打开时检查） |
| `:invalid-key` | warning | 空格/逗号/花括号等 |
| `:invalid-date` | warning | 日期不可解析 |
| `:invalid-rating` | warning | 超出 0–5 |
| `:format-error` | error | reader 无法解析（带行列） |
| `:unsupported-format` | error | 未来版本/未知 `:format` |
| `:dropped-comment` | info | 导入时丢弃的 `.bib` 注释数 |

诊断不阻止普通打开；只有 `:format-error` / `:unsupported-format` / 文件不可读
才拒绝加载。拒绝时给 `.bak`/恢复建议。

### 10.3 损坏与恢复

- reader 报行列；不尝试“猜”半个文件。
- 若 `.bak` 存在且能解析，提供 `M-x ebib-recover-from-backup`。
- 若临时文件残留（`.tmp`），启动时提示“上次保存可能未完成”，让用户选择
  用 `.tmp` 还是原文件；不自动覆盖。
- 只读挂载/权限不足：以 `read-only-p` 打开，保存命令禁用并说明。

### 10.4 外部修改与并发

- 保存前比较磁盘 mtime + `:revision`；不一致时提示：
  `重读` / `覆盖` / `另存`。
- v1 不做文件锁（单人编辑器）；同一文件被两个 eikonal 实例打开时，靠上述检查
  避免静默覆盖。
- 附件是外部文件，不参与库保存；打开时检查存在性。

---

## 11. 测试

### 11.1 单元测试（headless，只依赖 SBCL/UIOP）

- **codec**：print→read→equal；同模型两次 print 字节一致；UTF-8/转义/多行；
  未知键保留；空库/空字段；超长字符串；嵌套限制；`#.` 拒绝，`#S`/循环结构
  被 validator 拒绝；空文件/多顶层 form 报错。
- **模型**：id 生成/唯一；key 冲突；字段顺序；关系解析/循环；别名；标签/集合；
  附件；状态/评分；日期投影。
- **查询**：语法解析（合法/非法）；and/or/not/括号/操作符；裸词；字段名大小写；
  排序稳定性。
- **保存**：原子替换；备份；外部修改检测；只读库拒绝保存；临时库另存。
- **导入/导出**：fixtures 全覆盖；映射规则；重复 key；provenance 幂等；
  导出后重解析语义等价。
- **迁移**：dry-run；目标存在；源不变；重复运行。

### 11.2 集成测试

- `eikonal.latex`：`.ebib` → `.bbl`；`\bibliography{refs}` 优先 `.ebib`；
  旧 `.bib` 兼容；多库；缺 key；crossref 继承。
- `eikonal.eikon`：页头 `.ebib`；citation 显示（author-year/numeric）；
  缺 key；书级 database 挂载；旧 `.bib` 页头仍可。
- `eikonal.ebib.page`：citation 对象往返；打开条目；provider 切换。

### 11.3 UI 离屏检查

沿用 `tests/check-ebib-ui.lisp` 的方式：

- 列表渲染列/截断/标记；
- 编辑提交/取消；key 冲突；字段顺序；
- 过滤/排序/虚拟库；
- 元数据命令（tags/collections/status/rating/attachment）；
- 引用插入到文本缓冲区和 `.eikon` 页面；
- 日志跳转。

### 11.4 性能测试

- 生成 1 万条（每条约 10 字段）库；
- 测量打开/保存/查询/列表刷新；
- 结果写进 `tests/perf.sexp` 或输出，不写死在文档里；
- 超过 §5.4 预算就阻塞合并。

### 11.5 迁移 fixtures

- 复用现有 `tests/fixtures/*.bib`；
- 增加：`biblatex.bib`（date/journaltitle/location）、`duplicates-*.bib`、
  `malformed.bib`、`empty.bib`；
- 增加一个手工 `.ebib` fixture：多集合、标签、附件、关系、别名、未知 `:extra`；
- 增加损坏 fixture：截断、错括号、未知 `:format`、重复 id。

### 11.6 验收清单（v2 完成）

- [ ] 创建/打开/保存/关闭 `.ebib`；原子保存与 `.bak`。
- [ ] 增删改条目；id 稳定；key 冲突/改名/别名。
- [ ] 字段顺序、多行、UTF-8、未知字段保留。
- [ ] 标签/集合/状态/评分/附件/笔记/关系。
- [ ] 查询/过滤/排序/标记/批量/虚拟库。
- [ ] `.bib` 导入（含映射/重复/诊断）与导出。
- [ ] `migrate` 幂等；源文件不变。
- [ ] 列表/编辑/元数据/引用插入 UI。
- [ ] `eikonal.latex` 从 `.ebib` 生成 `.bbl`；旧 `.bib` 兼容。
- [ ] `eikonal.eikon` 页头 `.ebib`，citation 正常。
- [ ] 损坏/恢复/外部修改检测。
- [ ] 1 万条性能预算。
- [ ] 文档/包清单/README 更新。

---

## 12. 里程碑

> 人日是理想值，不含评审/返工；M4 与 M5 可由两人并行。

| 阶段 | 内容 | 出口判据 | 人日 |
| :--- | :--- | :--- | ---: |
| **M0 设计冻结** | 确认 §14 决策；定 schema、格式、API、迁移策略 | 本文更新为 approved；格式示例定稿 | 2 |
| **M1 模型 + codec** | `library` / `entry` / `field` / 元数据结构；安全 reader；确定性 writer；原子保存；不引入外部 DB 依赖 | 单元测试：往返、转义、未知键、损坏、原子写 | 5 |
| **M2 数据库 + 查询 + 索引** | 开/关/存/重载；id/key 索引；标签/集合/状态；查询 AST；排序；性能基线 | 1 万条打开/保存/查询达标；CRUD/关系测试 | 5 |
| **M3 导入/导出/迁移** | `eikonal.ebib.bib`；`.bib` 映射；迁移命令；dry-run；provenance | 全部 fixtures 导入；导出语义等价；迁移幂等 | 5 |
| **M4 UI：列表 + 条目编辑** | 新 `ebib-mode` / `entry-mode`；标记/过滤/排序/保存/重载；引用插入 | 离屏检查全绿；日常“打开→编辑→保存”可用 | 7 |
| **M5 元数据 UI** | 标签/集合/状态/评分/附件/笔记命令；批量操作；虚拟库 | 元数据全链路可用；批量事务测试 | 6 |
| **M6 上游集成 + 兼容层** | latex `.ebib` 解析；eikon 页头；兼容别名；旧 `.bib` 只读 | latex/eikon 集成测试；旧测试仍绿 | 5 |
| **M7 加固/文档/打包** | 恢复、外部修改、性能、文档、包清单、版本 2.0.0 | 验收清单全过；`make test` / `make test-ui` 绿 | 5 |
| **合计** | | | **40** |

**代码落点（预计）**：

| 动作 | 文件 |
| :--- | :--- |
| 新增 | `sexp.lisp`（安全 reader/writer）、`library.lisp`、`entry.lisp`、`query.lisp`、`store.lisp`、`migrate.lisp`、`ui/strings-mode.lisp`、`ui/note-mode.lisp`、`ui/metadata.lisp` |
| 重写 | `bib-ast.lisp` → `library.lisp` + `entry.lisp`；`bib-database.lisp` → 核心 database/index/query；`bib-entry.lisp` → `entry.lisp` |
| 保留并小改 | `bib-key.lisp`（改读新 entry/database）、`page/*`（citation 对象不变） |
| 保留 | `citation.lisp`（backend 协议不变） |
| 迁出 | `bib-reader.lisp` / `bib-writer.lisp` → `eikonal.ebib.bib` 的 `bib-import.lisp` / `bib-export.lisp` |
| 改 | `packages.lisp`、三个 `.asd`、`eikonal-package.sexp`、`ui/ebib-mode.lisp`、`ui/entry-mode.lisp`、`ui/commands.lisp`、`README.md`、`docs/design.md` |
| 测试 | 新 `tests/check-library.lisp`、`check-query.lisp`、`check-migrate.lisp`；保留并改造 `check-ebib*.lisp` |

排期建议：

- 先做 M1–M3（数据层），再做 M4–M5（UI），最后 M6（上游）。M6 的兼容层可以
  在 M2 后先做最小版本（`load-file` 分派、`entry-field` 兼容），降低中途破坏。
- 每个阶段结束都跑 `make test`；涉及 UI 的再跑 `make test-ui`。
- M3 完成后先拿真实 `.bib` 做一次 dry-run，再决定是否继续 M4。
- **最小可用切法**：如果只想先替换 `.bib`，做 M0–M4 + M3 导入 + M6 最小兼容，
  约 29 人日；M5（标签/集合/状态/附件/笔记 UI）与 M7 的恢复/性能加固后补。

---

## 13. 风险与缓解

| 风险 | 可能性 | 影响 | 缓解 |
| :--- | :--- | :--- | :--- |
| 格式反复，迁来迁去 | 中 | 高 | M0 冻结第一版 schema；`:format` + 迁移函数；未知键保留 |
| 迁移丢数据 | 中 | 高 | 源只读；dry-run；`.bak`；映射测试；报告可追溯 |
| 1 万条性能不达标 | 中 | 中 | M2 先做生成数据基准；索引增量；不做全库重解析 |
| 破坏 latex/eikon | 中 | 高 | 兼容别名 + `.bib` 临时库；集成测试；分阶段切换 |
| UI 键位/习惯混乱 | 高 | 低 | 帮助表；与 ebib 差异清单；命令名可 `M-x` |
| 单文件保存冲突 | 低 | 中 | revision/mtime 检查；`.bak`；另存 |
| 安全 reader 有洞 | 低 | 高 | 不调用 `read`；白名单；fuzz；限制嵌套/大小 |
| 范围膨胀成 Zotero | 高 | 中 | §2.2 非目标；M5 只做轻量元数据；网络/PDF 批注不做 |
| 改 key 断引用 | 中 | 中 | aliases；警告；后续批量改 `.eikon` citation；外部 `.tex` 不自动改 |
| 多库 key 歧义 | 中 | 中 | 默认库 + 加载顺序 + 诊断；qualified key 留到后续版本 |

---

## 14. 需要确认的决策

下面是会影响格式/API 的岔路。**建议值**是本文默认。2026-12-08 用户已确认
1–5 按建议；6–10 未逐项确认，但按建议默认执行，改动时再回写本文。

| # | 问题 | 建议 | 备选/影响 |
| :--- | :--- | :--- | :--- |
| 1 | 存储：单文件 `.ebib` 还是目录式？ | **单文件**（已确认） | 调研见 §4.9；若改目录式，首选 cl-naive-store spike，而不是直接换格式 |
| 2 | 第一版是否包含标签/集合/状态/评分/附件/笔记？ | **包含（轻量）**（已确认） | 只做书目字段会更快，但“文献管理”名不副实；PDF 批注/全文检索仍不做 |
| 3 | `.bib` 还能不能“直接打开编辑”？ | **只读导入 + 导出**（已确认）；打开时临时导入并提示迁移 | 继续双格式会拖住模型，且 raw 兼容层永久化 |
| 4 | citation 句柄用 key 还是 id？ | **key**（第一版，已确认）；id 用于关系/附件 | 用 id 更稳，但要改 page/latex/`.eikon` 格式，成本高 |
| 5 | 作者姓名结构化存储？ | **第一版字符串**（已确认，BibTeX 风格），显示时拆分 | 结构化更准，但导入/导出/编辑器都要改；可后续版本迁移 |
| 6 | UI 布局：继续缓冲区，还是 ebib 式上下分屏？ | **第一版缓冲区**；分屏预览后置 | 分屏更像 ebib，但要动窗格/布局，工期 + |
| 7 | 多库还是单库？ | **多库**，有默认库 | 单库简单，但书籍/项目分库是常见需求 |
| 8 | 附件：只链接还是复制进库？ | **默认链接**，导入时可选复制 | 复制便于携带，但 `.ebib` 会依赖 `files/` 目录 |
| 9 | 扩展名用 `.ebib`？ | **是** | 也可 `.elib` / `.eikbib`；`.ebib` 与包名一致，且当前未被占用 |
| 10 | 是否保留 `bibtex-mode`？ | **保留**，只用于查看/导入 `.bib` | 删掉会少一个入口；保留成本低 |

如果第 1 项选目录式，§4 的格式要改成：

```text
library.ebib/            ; 目录
  library.sexp           ; 头 + 设置 + 集合 + 字符串 + 保存的搜索
  entries/<id>.sexp      ; 一条目一文件
  files/                 ; 可选附件
```

模型/API/UI 不变，只换 store 与“保存”的粒度；`id` 已经为此准备。
其余决策不改变 §3–§8 的主体，只影响字段/命令的取舍。

---

## 15. 附录

### 15.1 查询语法（EBNF）

```ebnf
query      = or ;
or         = and , { "|" , and } ;
and        = unary , { [ "&" ] , unary } ;
unary      = [ "-" ] , ( "(" , query , ")" | term ) ;
term       = [ field , ":" ] , value ;
field      = "author" | "editor" | "title" | "year" | "type" | "tag"
           | "collection" | "status" | "rating" | "notes" | "key" | "any" ;
value      = quoted | bare ;
```

`quoted` 支持双引号；`bare` 到空白/`&`/`|`/`)` 为止。`:` 后的值也可以带
`>=` / `<=` / `>` / `<` / `=` / `!=` 前缀（如 `year:>=1980`）。

### 15.2 API 对照（旧 → 新）

| 旧 API（1.x） | 新 API（2.x） | 备注 |
| :--- | :--- | :--- |
| `make-bib-database` | `make-database` | 别名保留 |
| `load-file` | `open-library` | 按扩展名分派 |
| `reload-file` | `reload-library` | |
| `save-file` | `save-library` | |
| `close-file` | `close-library` | |
| `all-entries` | `all-entries` | 不变 |
| `find-entry` | `find-entry` | 不变 |
| `find-entries` | `find-entries` | 参数换成 query |
| `bib-entry-key` | `entry-key` | 别名 |
| `bib-entry-type` | `entry-type` | 别名 |
| `bib-entry-fields` | `entry-fields` | 别名 |
| `entry-field` | `entry-field` | 不变 |
| `set-entry-field` | `set-entry-field` | 不变 |
| `add-entry` | `add-entry` | 第一个参数从 file 变 library |
| `delete-entry` | `delete-entry` | 不变 |
| `generate-key` / `unique-key` | 不变 | |
| `parse-bib-text` / `write-bib-file` | `eikonal.ebib.bib` | 核心不再导出 |

### 15.3 ebib 命令对照（速查）

| ebib | 本方案 | 说明 |
| :--- | :--- | :--- |
| `M-x ebib` | `M-x ebib` | 打开 `*Ebib*` |
| `o` | `ebib-open-library` | `.ebib` 或只读 `.bib` |
| `c` | `ebib-close-library`（本方案键位 `C`） | ebib 的 `c` 是关库，本方案 `c` 留给引用 |
| `s` / `S` | `ebib-save` / `ebib-save-all` | |
| `w` | `ebib-save-as` | |
| `a` / `d` / `e` / `E` | 同名 | |
| `m` / `;m` | `m` / `U` | 取消全部标记 |
| `x` / `;x` | `x` + 标记 | 导出当前/标记 |
| `M` | `ebib-import` | 导入 `.bib` |
| `&` / `\|` / `~` / `V` | 同名 | 虚拟库/查询 |
| `F` | `ebib-follow-crossref` | 关系 → 父条目 |
| `f` / `u` | `f` / `u` | 附件/URL |
| `p` / `;p` | `c` / `P` | 引用当前/标记 |
| `t` | `ebib-edit-strings` | 缩写表 |
| `r` | `ebib-show-preamble` | 只读（导出用） |
| `l` | `ebib-show-log` | |
| `1-9` | `1-9` | 切库 |
| `q` / `z` | `q` / `z` | 关闭/离开 |
| `H` | `H` | 额外字段显示 |
| `/` / `n` | `/` + 查询 | 搜索 |

### 15.4 下一步（M0 要产出）

1. §14 的 1–5 已确认，6–10 按建议默认；M0 只补格式/API 文档，不再等决策。
2. 写 `docs/native-format.md`：把 §4 的格式扩成正式规范（含 reader 限制、
   转义表、未知键规则、迁移规则）。
3. 写 `docs/native-api.md`：把 §6 扩成签名/返回值/错误条件清单。
4. 建 `tests/fixtures/native/`：手工 `.ebib` 样本（正常/边界/损坏）。
5. 新增 `eikonal.ebib.bib.asd` 空壳系统（先不实现），确保依赖方向从第一天
   就是对的。
6. （可选，1–2 天）cl-naive-store spike：1 万条 entry plist 的加载/查询/保存
   基准；只有想改第 1 条为目录式时才做，否则跳过。
