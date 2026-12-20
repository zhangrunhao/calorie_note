# 首版数据模型

**Q111｜首版 SQLite 结构：6 张核心业务表，共 44 个字段。** [GRDB 迁移](../../apps/ios/CalorieNote/Storage/Migrations.swift)先用 `v1` 创建六张表、五个显式索引和唯一一行偏好，再用 `v2` 将体重标签改为必填。`v3` 仅新增安全副本引用表，不改变业务字段和原有索引。新装与升级使用同一迁移序列，技术表和 GRDB 迁移元数据不计入业务表。

**实现边界：** 已接入饮食、[常用模板](../../apps/ios/CalorieNote/Library/TemplateRepository.swift)、[复用查询](../../apps/ios/CalorieNote/Library/ReuseQuery.swift)、[每日详情与热量规则](../../apps/ios/CalorieNote/Daily/DayRepository.swift)、[月历](../../apps/ios/CalorieNote/Daily/CalendarQuery.swift)、[晨晚重](../../apps/ios/CalorieNote/Weight/WeightRepository.swift)、[热量统计](../../apps/ios/CalorieNote/Statistics/CalorieSeries.swift)和[复盘导出](../../apps/ios/CalorieNote/Transfer/ReviewExport.swift)。[临时库测试](../../apps/ios/CalorieNoteTests/StorageTests.swift)覆盖建库、升级、重开、回滚及约束。已实现[完整备份](../../apps/ios/CalorieNote/Transfer/BackupCodec.swift)和[恢复与回退](../../apps/ios/CalorieNote/Transfer/RestoreService.swift)。一次性历史迁入已用虚构快照验收，并于 2026-12-20 通过[真实备份隔离演练](architecture.md)。已核对历史搜索结果，未做性能基准测试或正式覆盖。

## Q104｜六张表的职责和关系

| 表 | 一行代表什么 | 保存的内容与边界 |
| --- | --- | --- |
| `food_entries` | 一笔饮食记录（可提前记录） | 独立 ID、归属日、本次名称、热量、份量、分类、备注及操作时间。名称和热量至少填一个，允许重复摄入。 |
| `food_templates` | 一份常用食物模板 | 独立 ID、名称、默认份量、默认热量、分类及加入顺序。名称必填；新增和编辑均按 Q96 的四个字段查重，编辑冲突按 Q106 处理。 |
| `weight_entries` | 一笔体重记录 | 独立 ID、归属日、体重和必填标签。同日晨重、晚重各至多一笔有效记录，确认后才可覆盖（Q131）。 |
| `daily_details` | 某一天的附加信息 | 日期唯一。保存昨晚睡眠质量、运动文字、每日备注、单日热量目标及热量统计选择。 |
| `calorie_rules` | 一版默认热量规则 | 按生效日期保留默认目标、分级差值和关闭默认目标的记录（Q109），供历史回看和补记使用。 |
| `preferences` | 本机用户的偏好 | 保存默认录入标签等本机设置。首版不设账号表。 |

## Q105｜单笔摄入与模板默认热量只用整数 kcal

`food_entries` 的本次热量和 `food_templates` 的默认热量均可留空，填写时只接受非负整数。`NULL` 表示未知，`0` 表示明确的零热量，不能互相替代。饮食记录仍须至少有名称或热量，模板仍须有名称。

整数限制只针对这两处输入，不截断周期平均值，也不改变体重最多两位小数的规则。

## Q106｜编辑模板时遇到重复，提示并拒绝保存

编辑时排除当前模板自身。如果名称、默认份量、默认热量和分类与另一份未删除模板全部相同，提示重复并保留当前输入，供用户调整或取消。两份已保存的模板、各自的顺序和历史摄入均不变，不合并、不覆盖、不删除。原样保存自身不算重复。

## Q107｜体重标签必填（按 Q131 修订）

每笔体重必须有且只有一个标签：晨重（`morning`）或晚重（`night`）。新增时预选默认标签，本次切换不改变默认值。保存、迁入与备份恢复均须校验标签及同日唯一性（见[产品需求 Q131](requirements.md)）。

## Q108｜单日热量目标只支持跟随默认或单独指定

`daily_details` 中的单日目标为空表示跟随该日期生效的默认规则，不能用空值或 0 单独关闭某一天的目标。清空单日设置后，恢复该日适用的默认目标；若该日没有默认目标，则显示为无目标。此操作不改变该日的热量统计选择、备注、运动或睡眠记录。

## Q109｜允许从今天起关闭默认热量目标

关闭时保留历史规则，从今天起将默认目标记为 `NULL`，直至再次启用。查找规则时先确定归属日适用的最新版本，再读取目标；不能跳过关闭记录而回退到更早的目标。

单独指定的日期仍使用该日目标。其余无目标日期可以正常记录、汇总和计算平均值，但不显示剩余热量、达标状态，也不触发超标提醒。关闭默认目标不改变逐日的统计选择。

## Q110｜统计维度仅在本次运行中保留

每次重新启动 App 后首次进入统计页，默认展示周折线图。从明细返回保留维度、图表选择和查看位置（[Q134–Q135](requirements.md)）。`preferences` 不保存 `stats_period` 或图表选择；逐日是否计入平均的选择单独保存在 `daily_details.calorie_stats_mode`，重启不丢失。

## Q111｜SQLite 表结构

| 表 | 字段数 | 主键 |
| --- | ---: | --- |
| `food_entries` | 10 | `id` |
| `food_templates` | 9 | `id` |
| `weight_entries` | 7 | `id` |
| `daily_details` | 8 | `record_date` |
| `calorie_rules` | 5 | `effective_date` |
| `preferences` | 5 | `id` 固定为 1 |

**通用约定**：日期使用有效公历日期 `YYYY-MM-DD`，按归属日而非操作时间计算。操作时间均为 UTC 毫秒时间戳，`updated_at` 初始等于 `created_at`。UUID 在恢复时保留原值。`deleted_at` 为空表示有效，已删除行不参与日常明细、聚合、查重或复用。保存与恢复时都要校验类型、取值范围和业务约束。

### `food_entries`｜饮食记录

| 字段 | SQLite 类型 | 约束及含义 |
| --- | --- | --- |
| `id` | TEXT | 非空主键，独立 UUID。 |
| `record_date` | TEXT | 必填，所选归属日。保存即计入该日合计，所有日期使用同一规则，无计划或确认状态（[产品需求 Q113–Q114](requirements.md)）。 |
| `name` | TEXT | 可空，纯空白视为未填；“未命名”只用于显示。 |
| `kcal` | INTEGER | 可空，已填值为非负整数。 |
| `portion` | TEXT | 可空，自由文本，不自动换算。 |
| `category_code` | TEXT | 可空，非空时限 Q98 的八个固定分类标识。 |
| `note` | TEXT | 可空，仅属于这笔摄入。 |
| `created_at` | INTEGER | 必填，编辑不改变创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |
| `deleted_at` | INTEGER | 可空，删除时刻。 |

- 约束：`name IS NOT NULL OR kcal IS NOT NULL`。空白名称先转为 `NULL`。允许相同内容重复录入，不把操作时间当作进食时刻。
- 有效行索引 `(record_date, created_at DESC, id DESC)`：按日期查找，创建时间相同时按 ID 稳定排序。
- 历史复用候选索引 `(name, portion, kcal, category_code)` 只覆盖未删除且有名称的行。它是非唯一索引，相同内容可重复记录。未命名行仍纳入当日热量统计。

### `food_templates`｜常用模板

| 字段 | SQLite 类型 | 约束及含义 |
| --- | --- | --- |
| `id` | TEXT | 非空主键，独立 UUID。 |
| `name` | TEXT | 必填，去除首尾空白后不能为空。 |
| `default_portion` | TEXT | 可空，自由文本。 |
| `default_kcal` | INTEGER | 可空，已填值为非负整数。 |
| `category_code` | TEXT | 可空，使用与饮食记录相同的分类标识。 |
| `added_order` | INTEGER | 必填，加入时递增，编辑和复用不改变顺序。 |
| `created_at` | INTEGER | 必填，创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |
| `deleted_at` | INTEGER | 可空，删除时刻。 |

- 仅对有效行建立 `added_order` 唯一索引；在写事务中分配顺序，按升序展示。删除后重新加入排在末尾，恢复备份保留顺序。
- 仅对有效行建立名称、默认份量、默认热量、分类的联合唯一表达式索引。空白可选文本存 `NULL`；仅在索引比较时用空串代替空份量和空分类，用 `-1` 代替未知热量。这些占位值不写入业务字段，且未知与 `0` 不相等。
- 复用只复制名称、份量、热量和分类，不以模板外键实时读取或级联删除摄入，不保存食用次数、摄入日期或单条备注。

### `weight_entries`｜体重记录

| 字段 | SQLite 类型 | 约束及含义 |
| --- | --- | --- |
| `id` | TEXT | 非空主键，独立 UUID。 |
| `record_date` | TEXT | 必填，称重归属日。 |
| `weight_g` | INTEGER | 必填，正整数克，首版最小输入步长 10 g（0.01 kg）。 |
| `tag_code` | TEXT | `v2` 起必填，仅限 `morning` 或 `night`（Q131）。 |
| `created_at` | INTEGER | 必填，创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |
| `deleted_at` | INTEGER | 可空，删除时刻。 |

- `v1` 允许空标签。`v2` 在事务中重建体重表及 `weight_tag` 索引，保留每笔 ID、数值、日期、标签及操作时间。发现旧库有空标签时停止升级，提示核对，保留原库；不猜测标签、不丢弃记录。当前 App 没有旧空标签修复入口。
- `(record_date, tag_code)` 唯一索引只覆盖 `deleted_at IS NULL` 的记录。同日晨重和晚重各至多一笔有效记录，不同日期互不冲突，已删除记录不占用名额。
- 重新录入是唯一更正路径。取消覆盖不写入；确认时在事务里复核日期、标签、ID、原值及时间戳，一致才更新体重与修改时间。原记录变化时重新确认，已消失时停止，不新增第二笔（[产品需求 Q132](requirements.md)）。
- 按十进制在 kg 与克之间换算；界面和复盘导出使用 kg，保留每笔原始数值，不计算体重趋势。

### `daily_details`｜每日详情

| 字段 | SQLite 类型 | 约束及含义 |
| --- | --- | --- |
| `record_date` | TEXT | 非空主键，每天最多一行。 |
| `sleep_quality` | INTEGER | 可空，1 至 5 依次为极差、差、一般、好、极好；按醒来日保存。 |
| `workout_note` | TEXT | 可空，运动文字，不折算热量。 |
| `note` | TEXT | 可空，整日备注。 |
| `target_override_kcal` | INTEGER | 可空，正整数为单日目标，`NULL` 表示跟随该日默认规则。 |
| `calorie_stats_mode` | TEXT | 必填，默认 `auto`，可选 `include`、`exclude`。 |
| `created_at` | INTEGER | 必填，首次创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |

- 用日期主键按需创建，不另建重复索引。饮食和体重记录不强制引用本表。两个面板共用 `target_override_kcal`。同一次保存中，单日字段按所选日写入，默认规则按保存当天写入，任一失败全部回滚。
- 仅更新用户实际修改的字段，自动模式只存选择，不存判断结果。跨天、补记或编辑后重新判断；不影响当日摄入合计和称重记录。

### `calorie_rules`｜默认热量规则

| 字段 | SQLite 类型 | 约束及含义 |
| --- | --- | --- |
| `effective_date` | TEXT | 非空主键，生效首日，同日最多一版。 |
| `target_kcal` | INTEGER | 启用时为正整数，`NULL` 表示从该日起关闭默认目标。 |
| `threshold_delta_kcal` | INTEGER | 正整数，进入特殊场景的分级差值。关闭默认目标时保留原差值供单日目标使用。 |
| `created_at` | INTEGER | 必填，版本首次创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |

- 按日期主键查找，不另建日期索引。首次设置前允许零行；跨日变更新增版本，同日多次修改更新同一行。
- 按归属日查找生效日期不晚于该日的最新一行，不能提前过滤空目标。单日目标只覆盖目标值，分级界线按需相加。没有适用版本时不回填未来规则。完整备份须保留所有版本。
- 月历在同一读快照中批量读取范围内有效饮食、每日详情、起点已生效的规则和后续版本；逐日复用首页的合计、分级、计入判断。只把时间范围内的有效日交给均值计算，不持久化预览、颜色或日均。

### `preferences`｜用户偏好

| 字段 | SQLite 类型 | 约束及含义 |
| --- | --- | --- |
| `id` | INTEGER | 主键，限定为 1。 |
| `default_weight_tag` | TEXT | 必填，默认录入标签，初始 `morning`。 |
| `stats_weight_tag` | TEXT | 预留字段，必填，初始 `morning`。首版不提供体重统计入口，不参与录入或计算。 |
| `created_at` | INTEGER | 必填，首次创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |

初始化时创建唯一一行，无需额外索引。两个标签各限 `morning`、`night`，互不联动并分别备份恢复。不重复存储热量规则和逐日设置，也不保存统计维度、搜索词或临时补记日期。

## 完整备份 JSON v1（已实现）

首版文件名 `calorie-note-backup_YYYY-MM-DD_HHmmss.json`，UTF-8 明文。顶层为 `type`（固定 `calorie-note.backup`）、`version`（整数 `1`）、`createdAt`（生成时间，UTC 毫秒）及下表六项。格式版本与 SQLite 迁移号独立，不能用复盘或原型文件替代。

**每行另含 `createdAt`、`updatedAt` 两个原始操作时间**（UTC 毫秒）。`?` 表示值可为 `null`，键仍必填。前五项是数组，无数据为 `[]`；最后一项是唯一的偏好对象。字段使用 lowerCamelCase。

| 顶层键 | 业务表 | 除操作时间外的字段 |
| --- | --- | --- |
| `entries` | `food_entries` | `id, recordDate, name?, kcal?, portion?, categoryCode?, note?` |
| `templates` | `food_templates` | `id, name, defaultPortion?, defaultKcal?, categoryCode?, addedOrder` |
| `weights` | `weight_entries` | `id, recordDate, weightG, tagCode` |
| `details` | `daily_details` | `recordDate, sleepQuality?, workoutNote?, note?, targetOverrideKcal?, calorieStatsMode` |
| `rules` | `calorie_rules` | `effectiveDate, targetKcal?, thresholdDeltaKcal` |
| `preferences` | `preferences` | `id, defaultWeightTag, statsWeightTag` |

按 Q111 还原原始 UUID、日期、文字、顺序、枚举代码与数值，不使用界面占位文字。体重为整数克，睡眠为 1–5 或 `null`。六表 44 个字段中排除三处 `deleted_at`，保留 41 个行字段。拒绝缺键、多键、错误类型、非法值和唯一性冲突；不导出删除行、计算汇总、缓存、迁移信息、安全副本及其标识。

[字段白名单与编码](../../apps/ios/CalorieNote/Transfer/BackupV1.swift)和[校验](../../apps/ios/CalorieNote/Transfer/BackupValidation.swift)共用一套定义。按表内主键稳定排序；UUID 保留大小写拼写，但仅大小写不同不能作为两个独立标识。原始文本按 UTF-8 字节比较，避免误合并模板或漏判数据变化。见[手写虚构样例](../../apps/ios/CalorieNoteTests/Fixtures/backup-v1.json)和[独立库往返测试](../../apps/ios/CalorieNoteTests/BackupTests.swift)。

**安全副本引用（`v3`）：** 单行技术表 `restore_state` 的 `id` 固定为 1，`file_id` 初始为 `NULL`。恢复与回退成功后记录本机生成的 UUID，不存外部路径。安全副本文件存放在账本专属目录，使用同一完整备份格式。六张业务表与新引用一次提交，恢复既不导入也不清空技术表。重开只认已提交的标识，不按文件时间推断。见[副本管理](../../apps/ios/CalorieNote/Transfer/SafetyCopy.swift)和[故障与重开测试](../../apps/ios/CalorieNoteTests/RestoreTests.swift)。

## 一次性 Notion 快照 v1（仅供离线转换）

[虚构快照](../../tools/notion/fixtures/source.json)的 `type` 为 `calorie-note.notion-snapshot`，`version` 为 1；`capturedAt` 是采集完成时间。`days` 和 `foods` 以临时代号双向引用。[快照校验](../../tools/notion/snapshot.py)要求两表及逐行关联均完整，复算 `coverage` 的页数和关联对数，拒绝重复、单侧缺失和断链。快照不是 App 备份。

[转换器](../../tools/notion/convert.py)从每个关联对生成独立 UUID 的摄入，空模板、晨晚重整数克、按需写入的详情、唯一历史规则和初始偏好一起写成完整备份。最早业务日与统一分级见 [Q64、Q102](requirements.md)，操作时间见 [Q158](architecture.md)。[手写预期备份](../../apps/ios/CalorieNoteTests/Fixtures/notion-v1.json)由 [Python 测试](../../tools/notion/test_convert.py)比对，并由 [Swift 恢复测试](../../apps/ios/CalorieNoteTests/RestoreTests.swift)验证重开、独立编辑和回退。

## 复盘 JSON v1（已实现）

文件名 `calorie-note-review_<起日>_<止日>.json`，日期为 `YYYY-MM-DD`。明文、仅供分析，不能用于恢复。采用[独立编码模型](../../apps/ios/CalorieNote/Transfer/ReviewReport.swift)，不增加 SQLite 表或字段。见[产品需求 Q141–Q145](requirements.md)和[独立解析测试](../../apps/ios/CalorieNoteTests/ReviewExportTests.swift)。

| 位置 | 字段与含义 |
| --- | --- |
| 顶层 | `type` 固定为 `calorie-note.review`，`version` 为数字 `1`，`from`、`to` 为含首尾的选区；`days`、`weeks`、`months` 分别按日期正序排列。 |
| `days[]` | `date` 每天一组，含空白日；`entries`、`weights` 为逐笔记录，另有 `sleepQuality`（睡眠质量文字）、`workoutNote`、`note`（当天备注）及下列日结果。 |
| `entries[]` | `name`、`portion`、`kcal`、`category`（分类文字）、`note`（单笔备注）。保持每次摄入独立，空名称不写入界面占位文字。 |
| `weights[]` | `tag` 为 `morning` 或 `night`，`weightKg` 为公斤数值，最多两位小数，不是数据库的整数克。 |
| 日结果 | `totalKcal`、`unknownCount`、`targetKcal`、`thresholdDeltaKcal`、`grade`（分级文字）、`mode`（`auto`、`include` 或 `exclude`）、`included`（实际是否计入的布尔值）。目标与差值取当日适用值。 |
| `weeks[]`、`months[]` | `from`、`to` 为选区与自然周期的交集边界，`includedDays` 为计入天数，`averageKcal` 用日结果计算，不按界面精度取整。无有效日也保留该段，天数为 0，均值为 `null`。 |

可空字段无值时显式写 `null`，空列表写 `[]`；明确填写的 0 保持数字 `0`。不导出已删除或范围外的记录、模板、偏好、整套规则、数据库标识、操作时间或原型 `demo` 标记。

## 关系与计算（首版规则）

- **复制而非联动。** 从模板或历史记录添加食物时，复制本次需要的内容，生成新的摄入记录。修改、删除来源不改写过去的摄入。
- **按归属日关联。** 饮食和体重不依赖每日详情行存在。没有详情时，热量统计按“自动”处理。按当日生效的规则取默认目标和差值；有单日目标时优先使用它。
- **名称与份量独立。** `portion` 和 `default_portion` 只保存单独填写或从来源份量字段复制的值。未填为 `NULL`，不从 `name` 或搜索词提取，也不将份量拼回名称（[产品需求 Q124](requirements.md)）。
- **搜索范围。** 有效模板用 `name` 与 `default_portion`，有效且有名称的饮食记录用 `name` 与 `portion`，包括未来记录。可单独匹配任一字段，也可在同一条记录内按名称和份量组合匹配，兼容连写和空格分隔。多种方式命中同一条只算一次，不用组合文本代替原名称分组（[产品需求 Q121、Q123](requirements.md)）。
- **复用列表。** 不限制记录日期，不统计使用次数。历史候选按 `(name, portion, kcal, category_code)` 完全相同才合并展示，未知热量与 0 不同。若四项与有效模板相同，只展示模板。其余历史项按各组 `MAX(created_at)` 倒序，与归属日和编辑时间无关。界面行标识用名称、份量的原始 UTF-8 字节及热量、分类，避免 Swift 把 SQLite 已分开的规范等价文本视为同一行。空搜索与主动搜索规则一致（[产品需求 Q14、Q18–Q19、Q115–Q120](requirements.md)）。
- **按日合计。** 按 `record_date` 汇总每笔未删除的已填 `kcal`，不按份量换算，不对摄入去重。热量状态、周期平均和趋势按需计算，不另建历史食物表或汇总表。体重只保留原始记录。
- **完整备份与安全副本覆盖六类有效数据。** 保留有效饮食、模板与顺序、晨晚重、每日详情、全部历史规则和偏好，含原标识及操作时间。按 [Q146](requirements.md)，饮食、模板、体重只取 `deleted_at IS NULL` 的行，文件不含删除标记。安全副本自身不属于六类业务数据。复盘 JSON 不能用于恢复。

行为约束见[产品需求](requirements.md)，持久化、测试与恢复要求见[首版技术方案](architecture.md)。
