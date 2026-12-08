# 原生 `.ebib` 格式（format 1）

> 状态：current（2026-12-08，NL1.0）。实现见 `sexp.lisp` / `library.lisp` /
> `entry.lisp`；规划和取舍见 [native-library-plan.md](native-library-plan.md) §4。
> 本文件只写**写进磁盘的字节**和 reader 接受的形状；API 见
> [native-api.md](native-api.md)。

## 1. 文件

- 扩展名 `.ebib`，一个文件一个 library；UTF-8、LF，文件末尾一个换行。
- 第一行可选的生成注释（reader 当普通 `;` 注释跳过）：
  `;;; -*- mode: lisp; coding: utf-8; -*-`
- 顶层**只能有一个** form：`(ebib-library ...)`。空文件、多个 form、别的头都
  是错误。
- 文件大小、嵌套深度、单个字符串长度都有上限（见 §6）；超过给明确的
  `ebib-format-error`，不让 reader 无界跑。

## 2. 顶层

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
   :order 0))
 :saved-searches
 ((:name "Unread NLP"
   :query "tag:nlp -status:read"
   :sort ("year" "author")))
 :entries
 (...))
```

| 键 | 必填 | 类型 | 说明 |
| :--- | :--- | :--- | :--- |
| `:format` | 是 | 整数 | 必须是 `1`；缺失/不认识 → `ebib-unknown-format-error`，提示迁移 |
| `:id` | 是 | 26 字符字符串 | 库自身 id |
| `:name` | 是 | 字符串 | 显示名 |
| `:created` / `:modified` | 是 | ISO-8601 字符串 | 带时区 |
| `:revision` | 是 | 非负整数 | 每次保存 +1；外部修改检测 |
| `:settings` | 否 | plist | `:default-type` / `:key-template` / `:sort` / `:columns` |
| `:strings` | 否 | 点对 alist | `(缩写 . 展开值)`；只服务导入/导出 |
| `:preamble` | 否 | 字符串或 NIL | 只为回写 `.bib` 保留 |
| `:collections` | 否 | collection 列表 | 树，见 §4 |
| `:saved-searches` | 否 | plist 列表 | `:name` / `:query` / `:sort` |
| `:entries` | 否 | entry 列表 | 见 §3 |
| 未知键 | — | — | 进库的 `:extra`（键名转字符串），写回时原样保留 |

缺失的可选键读入时补默认值（`settings` 默认 plist、`strings`/`collections`/
`saved-searches`/`entries` 默认 `nil`）。

## 3. 条目

```lisp
(:id "01JC3ZK8V7Q9M2T4R6X8B0N1P8"
 :key "knuth1984"
 :type "article"
 :fields
 (("author" . "Knuth, Donald E.")
  ("title" . "Literate Programming")
  ("journal" . "The Computer Journal")
  ("year" . "1984"))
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
 :notes "重读第 3 章。"
 :note-file nil
 :relations
 ((:type "crossref" :target "01JC3ZK8V7Q9M2T4R6X8B0N1PA"))
 :aliases ("knuth84")
 :provenance
 (:source "refs.bib"
  :source-key "knuth1984"
  :imported "2026-12-08T10:00:00+08:00"
  :batch "migrate-2026-12-08")
 :extra (("x-custom" . "value")))
```

| 键 | 必填 | 类型 | 说明 |
| :--- | :--- | :--- | :--- |
| `:id` | 是 | 26 字符字符串 | 稳定 id；库内唯一 |
| `:key` | 是 | 字符串 | citation key；库内唯一，`[A-Za-z0-9:._-]+`，无空格/逗号/花括号 |
| `:type` | 是 | 小写字符串 | 未知类型允许，只给警告 |
| `:fields` | 否 | 点对 alist | 名称小写字符串，值字符串（可多行）；有序 |
| `:tags` | 否 | 字符串列表 | 大小写不敏感比较，保留原写法 |
| `:collections` | 否 | id 字符串列表 | 引用 `:collections` 里的 id |
| `:status` | 否 | 字符串 | `unread`/`reading`/`read`/`reference`/`abandoned`；NIL = 未设 |
| `:rating` | 否 | 0–5 整数 | 0 = 未评分 |
| `:added` / `:modified` | 是 | ISO-8601 | |
| `:read-at` | 否 | ISO-8601 或 NIL | |
| `:attachments` | 否 | attachment 列表 | 见 §4 |
| `:notes` | 否 | 字符串 | 短笔记，可多行 |
| `:note-file` | 否 | 字符串或 NIL | 外部长笔记路径 |
| `:relations` | 否 | relation 列表 | `:type` / `:target`（目标用 id） |
| `:aliases` | 否 | 字符串列表 | 旧 key |
| `:provenance` | 否 | plist | `:source` / `:source-key` / `:imported` / `:batch` |
| `:extra` | 否 | 点对 alist | 未知键；键名字符串，写回保留 |
| 未知键 | — | — | 进条目的 `:extra` |

省略规则：空列表/NIL 可省略（读入补默认值），写出时省略空值；**字段不合并成
一行**。

## 4. 集合、附件、关系

```lisp
(:id "01JC3ZK8V7Q9M2T4R6X8B0N1P6" :name "Reading" :parent nil :order 0)
(:id "01JC3ZK8V7Q9M2T4R6X8B0N1P7" :name "NLP" :parent "01JC3ZK8V7Q9M2T4R6X8B0N1P6" :order 0)
```

- collection：`:id` / `:name` / `:parent`（父 id 或 NIL）/ `:order`。
- attachment：`:id` / `:kind`（`pdf`/`ps`/`html`/`file`/`url`）/ `:path`
  （优先相对库文件目录）/ `:label` / `:sha256` / `:added`。
- relation：`:type`（`crossref`/`in-book`/`translation-of`/`related`）+
  `:target`（条目 id）。
- 校验（读入后、保存前）：id/key 唯一；collection 父存在且无环；关系 target
  存在（`crossref` 缺目标给警告，不拒绝）；attachment path 不存在只给警告。

## 5. 值编码

| 项 | 规则 |
| :--- | :--- |
| 字符串 | CL 双引号；`\"`、`\\`、`\n`、`\t` 由 `prin1` 写出；UTF-8 原样 |
| 关键字 | 只允许固定结构键（`:format`、`:entries`、`:id`…）；用户数据用字符串 |
| 字段名 | 小写字符串；导入时保留顺序 |
| 类型/状态 | 小写字符串 |
| 日期 | ISO-8601 字符串 |
| 整数 | 十进制 |
| 布尔 | `t` / `nil` |
| 路径 | 字符串；相对库文件目录优先 |
| 注释 | 只允许 `;` 行注释；writer 不保留用户注释（写回会丢，文档明确） |
| 未知键 | 读入 `:extra`（键名转字符串） |
| 点对 | 只出现在 `:fields` / `:strings` / `:extra` 的 alist 里 |

**reader 拒绝**：`#.`、`#S`、`#A`、`#(`、`#P`、循环结构（`*read-circle* nil` 下
`#1=` 也读不了）、比例数/复数/浮点（本格式只收整数）、非 CL-USER 的包前缀符号、
超出 §6 上限的输入。`#+`/`#-` 读条件不特殊处理（按 CL reader 的默认读法；
写入器不产生它们）。

## 6. Reader / writer 规则

**Reader**（`read-library-data`）：

- `with-open-file :external-format :utf-8`；绑定 `*read-eval* nil`、
  `*read-circle* nil`、`*read-base* 10`、`*package*` CL-USER。
- 跳过前导空白/注释后读**一个** form；再确认 EOF（只允许空白/注释）。
- 读失败把 `file-position` 反算成行列，包成 `ebib-format-error`。
- 读后 `validate-library-form`：顶层必须是 `(ebib-library . plist)`；plist
  键必须是固定 keyword；逐层检查形状、类型与白名单（见 §2–§4）；未知键转
  `:extra`（字符串键）；重复 id/key 收集为诊断/错误。
- 上限：文件 ≤ 32 MiB；嵌套深度 ≤ 32；单个字符串 ≤ 1 MiB；一个库 ≤ 100 万条目。
  超限给 `ebib-format-error`（带 `:limit`）。
- 读入后构造 library/entry 对象并补默认值；**不**在 reader 里做关系解析
  （那在索引阶段）。

**Writer**（`write-library-data`）：

- 手写 writer（不是裸 `prin1` 整表），保证：2 空格缩进、固定顶层顺序
  （`:format :id :name :created :modified :revision :settings :strings
  :preamble :collections :saved-searches :entries :extra`）、条目内固定顺序
  （§3 顺序）、字段一个一行、空值省略、`prin1` 只用于字符串/整数/符号。
- 同一模型连续写两次字节一致（稳定排序：collections 按 `:order` 再按 name，
  entries 保持库内顺序，tags/aliases 保持插入顺序，extra 保持读入顺序）。
- 每个顶层/条目/字段之间一个换行；文件末尾一个换行。

**保存**（`save-library`）：

1. 校验（key/id 唯一、集合父存在、关系目标存在；重复给条件）。
2. 目标存在且磁盘 revision/mtime 与内存不一致 → 询问/报错
   （`ebib-external-modification-error`；`:force t` 覆盖）。
3. 同目录 `<file>.tmp`：写、`finish-output`、（平台支持时）fsync。
4. 原文件存在时先复制为 `<file>.bak`（只保留一份）。

写失败（只读目录/挂载、磁盘满）抛 `NATIVE-WRITE-ERROR`（带 PATH 与原始
DETAIL），临时文件保留；下一次成功写会覆盖它。
5. `uiop:rename-file-overwriting-target` 原子替换。
6. `:revision` +1、`:modified` 更新、清 `dirty-p`；返回 library。
7. 失败：临时文件不 rename，原文件不动，保留 dirty，错误带 path。

只读库（`.bib` 临时库、`read-only-p`）保存 → `ebib-read-only-error`，提示另存
`.ebib`；`save-library :path` 可另存（新路径不受只读限制）。

## 7. 版本与迁移

- `:format 1` 是唯一接受的版本；`0`/`2`/缺失 → `ebib-unknown-format-error`，
  `:found` / `:supported` 槽给数字。
- 未来破坏性变化升 `:format`，`migrate-library` 读旧 → 内存升级 → 写新
  （先 `.bak`）；未知 `:extra` 原样带过；迁移幂等。
- 恢复：`NATIVE:RECOVER-LIBRARY PATH` 依次尝试 `<file>.bak`、同目录
  `.<file>.tmp`，恢复出的库指回原 PATH、清空 disk-revision；显式
  `:from :bak`/`:tmp` 可指定。损坏的主文件不会自动被覆盖，除非再次保存。
- 只读库：`SAVE-LIBRARY` 不给 `:path` 时抛 `NATIVE-READ-ONLY-ERROR`；磁盘
  外部改动（revision 变了）抛 `NATIVE-EXTERNAL-MODIFICATION-ERROR`，UI 会问
  “覆盖？”再带 `:force t` 重试。
- 向后兼容的增量（新可选键）不升版本；读旧文件补默认值，写回带上新键。

## 8. fixtures（`tests/fixtures/native/`）

| 文件 | 用途 |
| :--- | :--- |
| `normal.ebib` | 2 条 entry；集合树、标签、附件、别名、关系、saved-search、顶层/条目 `:extra`；读写往返 + 稳定输出 |
| `empty.ebib` | 空库（没有 entries/collections/strings）；默认值补全 |
| `unicode.ebib` | 中文/emoji/多行笔记/转义字符；UTF-8 往返 |
| `corrupt/truncated.ebib` | 少了右括号 → `ebib-format-error` 带行列 |
| `corrupt/multi-form.ebib` | 两个顶层 form → 错误 |
| `corrupt/bad-head.ebib` | 顶层不是 `ebib-library` → 错误 |
| `corrupt/unknown-format.ebib` | `:format 99` → `ebib-unknown-format-error` |
| `corrupt/read-eval.ebib` | `#.(...)` → `ebib-format-error`（`*read-eval* nil`） |
| `corrupt/duplicate-id.ebib` | 两条 entry 同一 id → 诊断/错误 |
| `corrupt/duplicate-key.ebib` | 两条 entry 同一 key → 诊断/错误 |

fixtures 不写测试期望数字，期望在 NL1.1 的 `tests/check-library.lisp` 里。
