# 原生文献库 API（v2 / NL1）

> 状态：current（2026-12-08，NL1.0）。格式见 [native-format.md](native-format.md)；
> 规划与取舍见 [native-library-plan.md](native-library-plan.md) §3/§5/§6。
> 所有函数在 `EBIB` 包；`.bib` 导入/导出在可选系统 `eikonal.ebib.bib`
> （`EBIB.BIB` 包），核心不依赖它。
>
> **过渡期包名（NL1.1–NL1.5）**：实现先放在 `EBIB.NATIVE` 包，v1 的 `EBIB`
> 保持 `.bib` 语义不变；NL1.6 把公开 API/兼容别名切到 `EBIB`（函数名/签名不变，
> 只是导出位置变）。测试暂时用 `ebib.native:`。
>
> **UI（NL1.4）** 已经跑在 `EBIB.NATIVE` 上：`*Ebib*` 列表、条目编辑器、
> filter/sort、new/delete/save/save-all/reload、citation 插入；`.ebib` 直接
> `open-library`，`.bib` 经 `eikonal.ebib.bib` 导入成 transient 库（保存时另存
> `.ebib`）。引用的 author-year 标签通过
> `eikonal.ebib.page:*citation-entry-resolver*` 查原生库，不需要 v1 的
> `*default-database*`。NL1.5 在列表里加了标记（`m`）与批量元数据
> （tags/status/rating/notes/attachments）、虚拟库（保存的 filter/sort，
> `v`/`V`）和可配置列（`C`，写回 library 的 `:columns` 设置）。

## 1. 对象

| 类型 | 访问器（主要） |
| :--- | :--- |
| `library` | `library-path` `library-name` `library-id` `library-format-version` `library-revision` `library-entries` `library-collections` `library-strings` `library-settings` `library-saved-searches` `library-diagnostics` `library-dirty-p` `library-read-only-p` `library-transient-p` `library-extra` |
| `entry` | `entry-id` `entry-key` `entry-type` `entry-fields` `entry-tags` `entry-collections` `entry-status` `entry-rating` `entry-added` `entry-modified` `entry-read-at` `entry-attachments` `entry-notes` `entry-note-file` `entry-relations` `entry-aliases` `entry-provenance` `entry-extra` `entry-library` `entry-deleted-p` |
| `database` | `database-libraries` `database-default-library` `database-find-library` |
| `collection` | `collection-id` `collection-name` `collection-parent` `collection-order` |
| `attachment` | `attachment-id` `attachment-kind` `attachment-path` `attachment-label` `attachment-sha256` `attachment-added` |
| `relation` | `relation-type` `relation-target` |
| `field` | `field-name` `field-value`（`entry-field` 第二返回值） |

`entry-library` 是 new API；旧 `bib-entry-file` 也返回它（类型从 `bib-file`
变成 `library`，已知断点，见 §9）。

## 2. 条件

| 条件 | 槽 | 何时 |
| :--- | :--- | :--- |
| `ebib-error` | `message` | 所有错误的基类 |
| `ebib-format-error` | `path` `line` `column` `detail` `limit` | 读不了/形状不对/超限 |
| `ebib-validation-error` | `path` `problems` | 结构校验失败（保存前） |
| `ebib-unknown-format-error` | `path` `found` `supported` | `:format` 缺失/不认识 |
| `ebib-duplicate-key-error` | `key` `first` `second` | key 冲突（`:error` 策略） |
| `ebib-duplicate-id-error` | `id` `first` `second` | id 冲突 |
| `ebib-read-only-error` | `library` | 只读/临时库保存 |
| `ebib-external-modification-error` | `path` `expected` `actual` | 磁盘 revision/mtime 变了 |

诊断（不是条件）：plist `(:severity :code :message :path :entry :line :column)`，
`library-diagnostics` / `database-diagnostics` 返回列表。严重度 `:error` /
`:warning` / `:info`。未知类型、缺必填字段、附件不存在、重复别名、缺 crossref
目标是 `:warning`；重复 id/key、坏集合父是 `:error`（读入时也构造诊断，构造
library 仍成功，保存前 `validate-library` 报错）。

## 3. 库生命周期

```lisp
(make-database)                                   ; => database（空）
(open-library database path &key if-loaded)       ; => library
(create-library database path &key name id)       ; => library（不写盘）
(close-library library &key save)                 ; => t / nil
(save-library library &key path force)            ; => library
(save-all database)                               ; => (values saved failed)
(reload-library library &key force)               ; => library
(library-path library)                            ; => pathname / nil
(library-name library)                            ; => string
(library-entries library)                         ; => list of entry
(database-libraries database)                     ; => list of library
(default-library database)                        ; => library / nil
```

- `open-library` 按扩展名：`.ebib` → 原生；`.bib` → `eikonal.ebib.bib`
  导入为 `:transient-p t` + `:read-only-p t`；未加载该可选系统给
  `ebib-error`（“旧版 .bib 导入器未加载”）。`:if-loaded` 取
  `:reuse`（默认，返回已开的库）/`:reload`/`:error`。
- `create-library` 不覆盖已有文件；路径存在给 `ebib-error`。
- `close-library :save t` 先保存；只读库只关闭不保存。

## 4. 条目 CRUD

```lisp
(find-entry database key &key library all)        ; => entry / nil
(find-entry-by-id database id)                    ; => entry / nil（跨库）
(all-entries database &key library)               ; => list
(add-entry library &key key type fields tags collections)  ; => entry
(delete-entry entry &key purge)                   ; => t
(rename-entry-key entry new-key &key (if-duplicate :error)) ; => entry
(set-entry-field entry name value)                ; => value
(set-entry-fields entry fields)                   ; => entry
(remove-entry-field entry name)                   ; => t / nil
(set-entry-type entry type)                       ; => type
(entry-field entry name &key inherit database)    ; => (values value field)
(entry-fields entry)                              ; => alist
(entry-key entry) (entry-type entry)              ; => string
(entry-author entry) (entry-authors entry)        ; => string / list
(entry-year entry) (entry-title entry)            ; => string / nil
```

- `find-entry` 先查 key 再查 aliases；`all` 跨库。
- `add-entry` 生成 26 字符 id；key 空时按 `:key-template` 生成并保证唯一；
  `:if-duplicate` 默认 `:error`，可 `:suffix`。
- `delete-entry` 软删除（内存移除，保存后消失）；`purge` 同时清关系/别名引用。
- `entry-field` 默认沿 `:crossref` 继承（最多 4 层，循环给诊断）；第二返回值是
  实际提供值的字段对象；没有给 `(values nil nil)`。
- `rename-entry-key`：旧 key 进 `aliases`；新 key 冲突按 `:error`/`:suffix`/
  `:replace`（`:replace` 要求目标已删/不存在）。
- 改名/改字段会更新 `entry-modified`；库 `dirty-p` 置 t。

## 5. 元数据

```lisp
(entry-tags entry)                     ; => list
(add-entry-tag entry tag)              ; => tag
(remove-entry-tag entry tag)           ; => t / nil
(set-entry-collections entry ids)      ; => ids
(set-entry-status entry status)        ; => status
(set-entry-rating entry rating)        ; => rating
(set-entry-notes entry text)           ; => text
(add-attachment entry path &key kind label copy)  ; => attachment
(remove-attachment entry attachment)   ; => t
(open-attachment attachment)           ; => 实现相关的 t（UI 层；核心只给路径）
(add-relation entry type target)       ; => relation
(remove-relation entry relation)       ; => t
(entry-relations entry)                ; => list
```

- `set-entry-status` 接受 `"unread"`/`"reading"`/`"read"`/`"reference"`/
  `"abandoned"` 或 NIL；大小写不敏感，存小写。
- `set-entry-rating` 0–5；越界给 `ebib-error`。
- `add-attachment :copy t` 复制进库目录 `files/`，返回的 `:path` 是相对路径；
  默认只存链接。
- `add-relation` 目标用 entry 或 id；重复关系幂等；`crossref` 成环给
  `ebib-validation-error`（保存前）。

## 6. 查询与索引

```lisp
(find-entries database &key query tag collection status type year library sort all)
(parse-query string)                   ; => query AST
(run-query database query &key sort)   ; => list
(saved-searches library)               ; => list
(save-search library name query &key sort)  ; => saved-search
(delete-search library name)           ; => t / nil
```

- `parse-query`：`and`/`or`/`not`/括号、`field:value`、裸词；比较
  `=` `!=` `~` `>=` `<=` `>` `<`；字段名大小写不敏感。
- `find-entries` 的简单过滤键与 `query` 可叠加（AND）；`:all t` 跨所有打开的库
  （默认只查默认库，`:library` 指定单个库）。简单过滤键优先走索引桶，`query`
  的词用 `text-cache` 做子串/字段匹配。
- `sort` 是多键列表，键名 `author`/`year`/`title`/`added`/`modified`/`key`/
  `rating`；空值排最后，稳定排序。
- 索引（`entry-index`/`key-index`/`alias-index`/`type-index`/`year-index`/
  `tag-index`/`collection-index`/`status-index`/`text-cache`）在打开/导入时
  构建，`add-entry` 与字段/标签/状态/集合/评分的写入路径增量更新；不对外暴露，
  只作查询加速（`rebuild-indexes` 供外部直接改 entries 后显式重建）。
- 排序：字符串/关键字列表，`"-year"` 表示降序；空值排最后；稳定排序。

## 5.5 恢复与写错误（NL1.7）

```lisp
(recover-library path &key (from :auto))   ; => (values library :bak|:tmp)
```

`.bak` 是上一次成功保存在覆盖前留下的快照；`.tmp` 是崩溃时可能留下的完整
临时文件。`save-library` 的写失败包成 `native-write-error`（`path`/`detail`）；
只读挂载、磁盘满都走它。外部修改仍抛 `native-external-modification-error`，
带 `:expected`/`:actual` revision。

## 6.0 v1 兼容桥（NL1.6）

v1 的 `EBIB` API（`make-bib-database`、`load-file`、`find-entry`、`all-entries`、
`bib-entry-key/type`、`entry-field`、`entry-author/year/title`）保持原签名，但
`load-file` 现在认 `.ebib`：原生库被投影成一个只读的 v1 `BIB-FILE`
（`bib-file-native-library` 非 NIL），条目/字段/索引都可用。这样 LaTeX 的
`.bbl` 和 Eikon 的页头 `eikonal-bibliography` 不改代码就能读原生库；资源解析
在没有显式扩展名时 `.ebib` 优先、`.bib` 兜底。

限制：这个桥是**只读**的。`save-file`/`save-all` 遇到原生 `BIB-FILE` 会报
`BIB-ERROR`（“用原生 API/UI 保存”），避免 v1 writer 把 `.ebib` 覆写成 `.bib`。
原生写入仍走 `EBIB.NATIVE:SAVE-LIBRARY` 或 Ebib UI。

## 6.1 `library-store` 协议

```lisp
(store-load store path)                      ; => library
(store-save-library store library &key path force)  ; => library
(store-save-entry store library entry)       ; => 实现相关
(store-delete-entry store library entry)     ; => 实现相关
```

第一版只有 `sexp-file-store`（整库读写，复用 `load-library`/`save-library`）；
`*default-store*` 是它的实例。模型/UI 只依赖协议，将来加目录/分片或 SQLite
后端只加实现。

## 7. 导入/导出（可选系统）

```lisp
(ebib.bib:import-bibtex database path &key into merge-policy dry-run)
(ebib.bib:import-bibtex-files database paths &key ...)
(ebib.bib:export-bibtex library path &key entries)
(ebib:export-library library path &key entries)   ; 原生 .ebib 子集/另存
(ebib.bib:migrate-bib-files source-directory target-path &key ...)
```

导入映射（NL1.3）：`@string` 在解析时展开（`#` 拼接还原），`@preamble` 保留到
library 的 `:preamble`，`@comment` 只计数；`crossref` → `:crossref` 关系（目标
按 key 解析成 entry id；目标不存在时保留 `crossref` 字段并给诊断）；`annote` →
`entry-notes`；`keywords` → `entry-tags`（逗号/分号分隔）；`file` →
`entry-attachments`（`label:path:kind`）；其余字段（含未知类型/字段）原样保留。
每条导入条目写 provenance `(:source 文件名 :source-key 原 key :imported 时间
:batch 批次)`。

`import-bibtex` 返回 report plist：

```lisp
(:added N :updated N :skipped N :duplicates N
 :diagnostics (...) :comments-dropped N :dry-run BOOLEAN)
```

`:merge-policy` 取 `:suffix`（默认，重复 key 加后缀）/`:skip`/`:replace`；
`:dry-run` 不写目标（内存构建 + 报告）。源 `.bib` 从不修改；`import-bibtex-files`
把多个文件合并进同一个目标库。

`migrate-bib-files`：默认 `:dry-run t`；真迁移时先把现有目标读入内存，按
provenance 的 `(:source :source-key)` 跳过已导入条目（重复运行幂等），最后一次
原子保存；源文件只读。

## 8. 兼容层（2.x 保留）

| 旧 API | 新行为 |
| :--- | :--- |
| `make-bib-database` | `make-database` 别名 |
| `load-file` | 按扩展名分派 `open-library`（`.bib` → 临时只读库） |
| `save-file` | `save-library`；临时库报 `ebib-read-only-error` |
| `all-entries` / `find-entry` / `find-entries` | 语义不变，跨库 |
| `bib-entry-key` / `bib-entry-type` / `bib-entry-fields` | `entry-key` / `entry-type` / `entry-fields` 别名 |
| `entry-field` / `set-entry-field` / `entry-author` / `entry-year` / `entry-title` | 不变 |
| `bib-entry-file` | 返回 `library`（类型从 `bib-file` 变了） |
| `bib-file-*` / `bib-source-item` / `bib-field-*` | 不再导出（仅 bib 系统内部） |

兼容层只做旧符号 → 新模型，不把 `bib-file`/raw 语义塞回原生模型。

## 9. 测试入口

```sh
cd eikonal.ebib && make test        # ASDF test-op；headless，只依赖 uiop
cd eikonal.ebib && make test-ui     # 离屏 UI 检查（需要同级 eikonal checkout）
```

`make test` 跑 core 的 `ebib.tests:run-tests`：库/条目/codec/fixtures/保存/
索引/查询/兼容别名 + native/query/bib 三个新套件（core 的测试系统依赖可选
`eikonal.ebib.bib/tests`，正式系统仍不依赖）。`eikonal.ebib.bib` 自己的
`asdf:test-system` 也可单独跑。探针不是门禁；最终验收是窗口里真实
打开/编辑/保存/迁移。
