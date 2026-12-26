# 首版数据模型

**Q111｜首版 SQLite 结构：6 张核心业务表，共 44 个字段。** [GRDB 迁移](../../apps/ios/CalorieNote/Storage/Migrations.swift)先用 `v1` 创建六张表、五个显式索引和唯一一行偏好，再用 `v2` 将体重标签改为必填。`v3` 新增安全副本引用表。`v4` 保留历史晨晚值，允许每天一笔无标签体重，以两个部分唯一索引替换 `weight_tag`。`v5` 在同一事务中重建体重和每日详情表，剔除晚重，将全部旧统计选择重置为 `auto`，保留其余字段、行时间和安全副本引用。仅升级时执行一次。新装与升级使用同一迁移序列，技术表和 GRDB 迁移元数据不计入业务表。

**实现边界：** 已接入饮食、[常用模板](../../apps/ios/CalorieNote/Library/TemplateRepository.swift)、[复用查询](../../apps/ios/CalorieNote/Library/ReuseQuery.swift)、[每日详情与热量规则](../../apps/ios/CalorieNote/Daily/DayRepository.swift)、[月历](../../apps/ios/CalorieNote/Daily/CalendarQuery.swift)、[每日体重](../../apps/ios/CalorieNote/Weight/WeightRepository.swift)、[热量与体重周统计](../../apps/ios/CalorieNote/Statistics/WeeklySeries.swift)。[临时库测试](../../apps/ios/CalorieNoteTests/StorageTests.swift)覆盖建库、升级、重开、回滚及约束。已实现[完整备份](../../apps/ios/CalorieNote/Transfer/BackupCodec.swift)和[恢复与回退](../../apps/ios/CalorieNote/Transfer/RestoreService.swift)。一次性历史迁入已用虚构快照验收，并于 2026-12-20 通过[真实备份隔离演练](architecture.md)。已核对历史搜索结果，未做性能基准测试或正式覆盖。

## Q104｜六张表的职责和关系

| 表 | 一行代表什么 | 保存的内容与边界 |
| --- | --- | --- |
| `food_entries` | 一笔饮食记录（可提前记录） | 独立 ID、归属日、本次名称、热量、份量、分类、备注及操作时间。App 录入必须有名称，热量选填，允许重复摄入。份量只保留旧值。 |
| `food_templates` | 一份常用食物模板 | 独立 ID、名称、默认份量、默认热量、分类及展示顺序。名称必填，默认份量仅保留旧值；新增和编辑按 Q96 三项查重，编辑冲突按 Q106 处理。 |
| `weight_entries` | 一笔体重记录 | 独立 ID、归属日、体重和可空标签。每天最多一笔有效记录，保留晨重或无标签值（Q131）。 |
| `daily_details` | 某一天的附加信息 | 日期唯一。保存昨晚睡眠质量、每日备注、热量排除状态，保留旧运动文字和单日目标。 |
| `calorie_rules` | 一版默认热量规则 | 按生效日期保留默认目标、分级差值和关闭默认目标的记录（Q109），供历史回看和补记使用。 |
| `preferences` | 随账本保存的偏好 | 保留原有偏好，标签设置不再参与录入。首版不设账号表。 |

## Q105｜单笔摄入与模板默认热量只用整数 kcal

`food_entries` 的本次热量和 `food_templates` 的默认热量均可留空，填写时只接受非负整数。`NULL` 表示未填，`0` 表示明确的零热量。首页显示和按日合计时都按 0 处理，原始字段、复用键和完整备份不互换。新增和编辑饮食、模板都要填名称。数据库与备份仍允许旧饮食只有热量。

整数限制只针对这两处输入，不截断周期平均值，也不改变体重最多两位小数的规则。

## Q106｜编辑模板时遇到重复，提示并拒绝保存

编辑时排除当前模板自身。如果名称、默认热量和分类与另一份未删除模板全部相同，提示重复并保留当前输入，供用户调整或取消。两份已保存的模板、各自的顺序和历史摄入均不变，不合并、不覆盖、不删除。原样保存自身不算重复。

## Q107｜体重标签可空（按 Q131 修订）

新记录写 `NULL`，不用字符串占位。晨重和无标签记录统一按晨重使用，不按录入时刻或偏好推断标签。旧账本或旧文件同日有晨晚两笔只留晨重；仅晚重则视为未称重。首页和周统计读取同一组有效记录（见[产品需求 Q131](requirements.md)）。

## Q108｜单日目标仅兼容旧覆盖

升级或导入保留 `daily_details.target_override_kcal`。非空时优先取该值，空时跟随归属日适用规则。单日目标不覆盖分级差值，没有适用规则时不追补等级。过去目标只读，不再单独编辑某一天。

## Q109｜允许从今天起关闭默认热量目标

[保存或确认取消](../../apps/ios/CalorieNote/Daily/DayRepository.swift)取操作当天，不取入口所选日。同一事务清除今天及以后的单日覆盖，更新未来规则的目标、保留各自差值，并按今天写入或更新规则。过去不变。查找时取归属日适用的最新版本，不能跳过 `NULL` 目标回查旧值。

保存正整数目标时沿用当天适用差值（含已关闭版本），没有才用 600 kcal。取消将目标置为 `NULL` 并保留已有差值；若当天没有适用差值，取消旧覆盖不另造规则。无目标仍可汇总和计算平均值，不显示差额、等级或触发跨级提醒。

## Q110｜周图范围和浏览位置不入账本

统计只按自然周展示。`preferences` 不保存图表范围、位置或选中周。默认最近 8 周，另一档为滚动 52 周；两档都不补最早记录周之前的空周。逐日排除状态单独保存在 `daily_details.calorie_stats_mode`，重启、导出再导入均保留。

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
| `name` | TEXT | 仅兼容旧数据可空。App 保存拒绝空或纯空白名称；“未命名”只用于显示。 |
| `kcal` | INTEGER | 可空，已填值为非负整数。 |
| `portion` | TEXT | 可空，旧值原样保留，新笔写 `NULL`。 |
| `category_code` | TEXT | 可空，非空时限 Q98 的八个固定分类标识。 |
| `note` | TEXT | 可空，仅属于这笔摄入。 |
| `created_at` | INTEGER | 必填，编辑不改变创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |
| `deleted_at` | INTEGER | 可空，删除时刻。 |

- 约束：`name IS NOT NULL OR kcal IS NOT NULL`。这是存储约束，App 表单与写入校验更严格。允许相同内容重复录入，不把操作时间当作进食时刻。
- 有效行索引 `(record_date, created_at DESC, id DESC)`：按日期查找，创建时间相同时按 ID 稳定排序。
- 历史复用候选索引 `(name, portion, kcal, category_code)` 只覆盖未删除且有名称的行。它是非唯一索引，相同内容可重复记录。未命名行仍纳入当日热量统计。

### `food_templates`｜常用模板

| 字段 | SQLite 类型 | 约束及含义 |
| --- | --- | --- |
| `id` | TEXT | 非空主键，独立 UUID。 |
| `name` | TEXT | 必填，去除首尾空白后不能为空。 |
| `default_portion` | TEXT | 可空，旧值原样保留，新模板写 `NULL`。 |
| `default_kcal` | INTEGER | 可空，已填值为非负整数。 |
| `category_code` | TEXT | 可空，使用与饮食记录相同的分类标识。 |
| `added_order` | INTEGER | 必填，正整数，按升序展示；编辑和复用不改变顺序。 |
| `created_at` | INTEGER | 必填，创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |
| `deleted_at` | INTEGER | 可空，删除时刻。 |

- 仅对有效行建立 `added_order` 唯一索引。升级和恢复保留旧顺序。新建、从历史或编辑饮食加入、删除后重新加入都排第一，其余相对顺序不变；重复拒绝，不置顶。
- 管理页拖动提交完整 ID 序列，写事务复核原顺序及成员，拒绝过期、漏项或重复。新增与排序都先移至不与原值或最终范围冲突的临时正整数，再从 1 起排定最终顺序；失败整体回滚。重排只改顺序列，不改 ID、旧份量、行时间或历史摄入。
- 数据库和文件校验保留原四项唯一规则，App 写事务另按三项查重（Q106）。仅对有效行建立名称、默认份量、默认热量、分类的联合唯一表达式索引。空白可选文本存 `NULL`；仅在索引比较时用空串代替空份量和空分类，用 `-1` 代替未知热量。这些占位值不写入业务字段，且未知与 `0` 不相等。
- 复用只复制名称、热量和分类，不以模板外键实时读取或级联删除摄入，不保存食用次数、摄入日期或单条备注。

### `weight_entries`｜体重记录

| 字段 | SQLite 类型 | 约束及含义 |
| --- | --- | --- |
| `id` | TEXT | 非空主键，独立 UUID。 |
| `record_date` | TEXT | 必填，称重归属日。 |
| `weight_g` | INTEGER | 必填，正整数克，首版最小输入步长 10 g（0.01 kg）。 |
| `tag_code` | TEXT | `v5` 仅允许 `NULL` 或 `morning`（Q131）。 |
| `created_at` | INTEGER | 必填，创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |
| `deleted_at` | INTEGER | 可空，删除时刻。 |

- `v1` 允许空标签。`v2` 在事务中重建体重表及 `weight_tag` 索引，保留每笔 ID、数值、日期、标签及操作时间。发现旧库有空标签时停止升级，提示核对，保留原库；不猜测标签、不丢弃记录。当前 App 没有旧空标签修复入口。
- `v4` 重建表时原样复制全部记录，包括已删除行。`weight_morning` 和 `weight_night` 分别对有效的晨重或空标签、晚重或空标签执行 `record_date` 唯一约束。空标签同时占两个名额，已删除行不占名额。
- `v5` 只复制 `tag_code IS NULL OR tag_code='morning'` 的行，保留其软删除状态。`weight_day` 对 `deleted_at IS NULL` 的 `record_date` 建唯一索引，替代旧双索引。
- 体重面板锁定打开时的首页日期，不显示或切换日期。更正时在事务内复读当日记录，与打开时的日期、标签、ID、原值及时间戳核对。相同才更新克数和修改时间；两边均空才新增。冲突停止并提示重读，不二次确认（[产品需求 Q132](requirements.md)）。
- 按十进制在 kg 与克之间换算，界面显示 kg；数据库和备份使用整数克。

### `daily_details`｜每日详情

| 字段 | SQLite 类型 | 约束及含义 |
| --- | --- | --- |
| `record_date` | TEXT | 非空主键，每天最多一行。 |
| `sleep_quality` | INTEGER | 可空，1 至 5 依次为极差、差、一般、好、极好；按醒来日保存。 |
| `workout_note` | TEXT | 可空，运动文字，不折算热量。 |
| `note` | TEXT | 可空，整日备注。 |
| `target_override_kcal` | INTEGER | 可空，正整数为单日目标，`NULL` 表示跟随该日默认规则。 |
| `calorie_stats_mode` | TEXT | 必填，仅 `auto`（默认，未排除）或 `exclude`（明确排除）。 |
| `created_at` | INTEGER | 必填，首次创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |

- 用日期主键按需创建，不另建重复索引。饮食和体重记录不强制引用本表。备注、睡眠、排除分别按固定归属日写入对应列和操作时间，不回写其他字段。旧运动文字不再展示，不合并进备注。
- 备注点保存才写，空白清除；月历只标记非空白的整日备注。睡眠点选即存，可清除为 `NULL`。排除开关即存，只记选择，不存实际计入结果；提前排除跨日仍有效，不影响合计、分级、体重或睡眠。

### `calorie_rules`｜默认热量规则

| 字段 | SQLite 类型 | 约束及含义 |
| --- | --- | --- |
| `effective_date` | TEXT | 非空主键，生效首日，同日最多一版。 |
| `target_kcal` | INTEGER | 启用时为正整数，`NULL` 表示从该日起关闭默认目标。 |
| `threshold_delta_kcal` | INTEGER | 正整数，进入「热量超标」的分级差值。关闭目标时保留原差值，不提供编辑入口。 |
| `created_at` | INTEGER | 必填，版本首次创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |

- 按日期主键查找，不另建日期索引。首次设置前允许零行；跨日变更新增版本，同日多次修改更新同一行。
- 按归属日查找生效日期不晚于该日的最新一行，不能提前过滤空目标。单日目标只覆盖目标值，分级界线按需相加。没有适用版本时不回填未来规则。完整备份须保留所有版本。
- 月历在同一读快照中批量读取范围内有效饮食、每日详情、起点已生效的规则和后续版本；逐日复用首页的合计、分级、计入判断。只把时间范围内的有效日交给均值计算，不持久化预览、颜色或日均。

### `preferences`｜账本偏好

| 字段 | SQLite 类型 | 约束及含义 |
| --- | --- | --- |
| `id` | INTEGER | 主键，限定为 1。 |
| `default_weight_tag` | TEXT | 必填，旧默认标签，初始 `morning`，不再参与录入。 |
| `stats_weight_tag` | TEXT | 必填，旧统计标签，初始 `morning`，不参与录入或周均值计算。 |
| `created_at` | INTEGER | 必填，首次创建时刻。 |
| `updated_at` | INTEGER | 必填，最后修改时刻。 |

初始化时创建唯一一行，无需额外索引。两个标签各限 `morning`、`night`，互不联动并分别备份恢复。升级和旧文件转换只过滤体重行，不清除偏好中的 `night`。不重复存储热量规则和逐日设置，也不保存统计维度、搜索词或临时补记日期。

**仅本机的显示选项。** [首页样式](../../apps/ios/CalorieNote/Daily/HomeDial.swift)使用 `home.summaryStyle`，只识别 `ring`（默认）和 `arc`。缺省或未知值按 `ring` 展示，不在展示时改写。它不是 `preferences` 的字段，不进入完整备份或安全副本。恢复与回退不修改本机选择。

「显示昨晚睡眠」使用独立本机键 `home.showSleep`，默认开。两项显示偏好在 `Testing` 下均以账本 UUID 隔离。切换开关不改 `daily_details.sleep_quality`，即使隐藏睡眠，原值仍随账本导出、恢复和回退。

[日快照](../../apps/ios/CalorieNote/Daily/DayRepository.swift)按所选日所在周的前一个自然周读取有效称重，与周图共用克数均值算法。用未舍入的均值计算[体重差值](../../apps/ios/CalorieNote/Weight/WeightComparison.swift)，只在显示差值时舍入到两位小数，舍入为零视为持平。上周没有称重不借用其他周；不保存均值或比较结果。

## 完整备份 JSON v3（可读 v1、v2）

首版文件名 `calorie-note-backup_YYYY-MM-DD_HHmmss.json`，UTF-8 明文。顶层为 `type`（固定 `calorie-note.backup`）、`version`（新写整数 `3`）、`createdAt`（生成时间，UTC 毫秒）及下表六项。`version` 标识整份备份的格式，不逐条编号，也不使用 App 版本或 SQLite 迁移号。复盘或原型文件不能替代完整备份。见[版本管理与升级保护](architecture.md#版本管理与升级保护)。

**每行另含 `createdAt`、`updatedAt` 两个原始操作时间**（UTC 毫秒）。`?` 表示值可为 `null`，键仍必填。前五项是数组，无数据为 `[]`；最后一项是唯一的偏好对象。字段使用 lowerCamelCase。

| 顶层键 | 业务表 | 除操作时间外的字段 |
| --- | --- | --- |
| `entries` | `food_entries` | `id, recordDate, name?, kcal?, portion?, categoryCode?, note?` |
| `templates` | `food_templates` | `id, name, defaultPortion?, defaultKcal?, categoryCode?, addedOrder` |
| `weights` | `weight_entries` | `id, recordDate, weightG, tagCode?` |
| `details` | `daily_details` | `recordDate, sleepQuality?, workoutNote?, note?, targetOverrideKcal?, calorieStatsMode` |
| `rules` | `calorie_rules` | `effectiveDate, targetKcal?, thresholdDeltaKcal` |
| `preferences` | `preferences` | `id, defaultWeightTag, statsWeightTag` |

按 Q111 还原原始 UUID、日期、文字、顺序、枚举代码与数值，不使用界面占位文字。体重为整数克，睡眠为 1–5 或 `null`。六表 44 个字段中排除三处 `deleted_at`，保留 41 个行字段。拒绝缺键、多键、错误类型、非法值和唯一性冲突；不导出删除行、计算汇总、缓存、迁移信息、安全副本及其标识。

完整备份与安全副本共用格式，新写只用 v3，不保证旧 App 能读取。导入和回退先按来源版本校验全部原始行（包括将被移除的晚重），旧版转换后再按 v3 校验，不改原文件。`tagCode` 键始终必填。

| 来源 | 体重约束 | 统计选择与转换 |
| --- | --- | --- |
| v1 | `morning`、`night` 同日各至多一笔 | `auto`、`include`、`exclude` 全转 `auto`，移除 `night` 体重 |
| v2 | 同 v1，另允许同日仅一笔显式 `null` | 同 v1，保留无标签体重 |
| v3 | 同日最多一笔 `morning` 或 `null` | 仅 `auto`、`exclude`，原样保留 |

旧版预览、隔离库试装与回读、实际安装均使用转换后内容。旧复盘 `calorie-note.review`、原型及未知版本不可导入。见[兼容测试](../../apps/ios/CalorieNoteTests/BackupCompatibilityTests.swift)。

[字段白名单与编码](../../apps/ios/CalorieNote/Transfer/LedgerBackup.swift)和[校验](../../apps/ios/CalorieNote/Transfer/BackupValidation.swift)共用一套定义。按表内主键稳定排序；UUID 保留大小写拼写，但仅大小写不同不能作为两个独立标识。原始文本按 UTF-8 字节比较，避免误合并模板或漏判数据变化。见[手写虚构样例](../../apps/ios/CalorieNoteTests/Fixtures/backup-v1.json)和[独立库往返测试](../../apps/ios/CalorieNoteTests/BackupTests.swift)。

**安全副本引用（SQLite `v3` 引入）：** 单行技术表 `restore_state` 的 `id` 固定为 1，`file_id` 初始为 `NULL`。恢复与回退成功后记录本机生成的 UUID，不存外部路径。安全副本文件存放在账本专属目录，使用同一完整备份格式。六张业务表与新引用一次提交，恢复既不导入也不清空技术表。确认时复核当前六表和引用，回退另比对原副本字节，避免转换掩盖变化。新副本先写入并验证，再切换；重开只认已提交的标识，不按文件时间推断。旧副本不能撤销 `v5` 升级。见[副本管理](../../apps/ios/CalorieNote/Transfer/SafetyCopy.swift)和[故障与重开测试](../../apps/ios/CalorieNoteTests/RestoreTests.swift)。

## 一次性 Notion 快照 v1（仅供离线转换）

[虚构快照](../../tools/notion/fixtures/source.json)的 `type` 为 `calorie-note.notion-snapshot`，`version` 为 1；`capturedAt` 是采集完成时间。`days` 和 `foods` 以临时代号双向引用。[快照校验](../../tools/notion/snapshot.py)要求两表及逐行关联均完整，复算 `coverage` 的页数和关联对数，拒绝重复、单侧缺失和断链。快照不是 App 备份。

[转换器](../../tools/notion/convert.py)从每个关联对生成独立 UUID 的摄入，空模板、晨晚重整数克、按需写入的详情、唯一历史规则和初始偏好一起写成完整备份 v1。最早业务日与统一分级见 [Q64、Q102](requirements.md)，操作时间见 [Q158](architecture.md)。[手写预期备份](../../apps/ios/CalorieNoteTests/Fixtures/notion-v1.json)由 [Python 测试](../../tools/notion/test_convert.py)比对，并由 [Swift 恢复测试](../../apps/ios/CalorieNoteTests/RestoreTests.swift)验证重开、独立编辑和回退。

转换器仍输出原始晨晚标签。App 导入该 v1 文件时按上表转换；历史演练结果不代表新版仍保留晚重。

## 关系与计算（首版规则）

- **复制而非联动。** 从模板或历史记录添加食物时，复制本次需要的内容，生成新的摄入记录。修改、删除来源不改写过去的摄入。
- **按归属日关联。** 饮食和体重不依赖每日详情行存在。没有详情时，按未排除处理。按当日生效的规则取默认目标和差值；有单日目标时优先使用它。
- **名称与份量。** 不从名称提取份量，不将旧份量拼回名称。编辑不覆盖原有份量列，完整备份保留原始字段。
- **搜索范围。** 有效模板和有名称的有效饮食，包括未来记录。只查 `name`：查询中所有非空白 `Character` 都须出现在同一名称里，不限顺序、不要求连续、不比较重复次数，数字也逐字匹配。纯空白不筛选。匹配不改原文、分组键或排序（[产品需求 Q121、Q123–Q124](requirements.md)）。
- **复用列表。** 不限制记录日期，不统计使用次数。历史候选按 `(name, kcal, category_code)` 完全相同才合并展示，未知热量与 0 不同。与有效模板三项相同时只展示模板；旧模板若仅份量不同，候选只取当前展示顺序最前者，管理时仍按 ID 独立。其余历史项按各组 `MAX(created_at)` 倒序，与归属日和编辑时间无关。界面行标识用名称的原始 UTF-8 字节及热量、分类，避免 Swift 把 SQLite 已分开的规范等价文本视为同一行。录入页空搜索时不展示历史；有词时按本次查询保留历史快照，添加历史食物不重排。模板变更重新过滤，主动重搜才更新历史顺序。快照、模式和本轮笔数不写入账本（[产品需求 Q14、Q18–Q19、Q115–Q120](requirements.md)）。
- **按日合计。** 按 `record_date` 汇总每笔未删除饮食的 `kcal`，`NULL` 按 0 计，不按份量换算，不去重。全部未填时合计为 0；无饮食时合计、差额和等级均为空，只有首页展示时补零读数和适用的剩余量，不生成记录、不回写字段。
- **分级。** 有合计 `K` 与目标 `T` 即算差额 `T − K`。还有适用差值 `D` 才分级：`K ≤ T` 绿「减脂范围」，`T < K < T + D` 黄「平稳体重」，`K ≥ T + D` 红「热量超标」。历史按归属日有效规则计算，未填笔数与单笔笔触不参与分级。
- **日均热量。** [计算引擎](../../apps/ios/CalorieNote/Calories/CalorieEngine.swift)只将早于本地今天、摄入合计为正且未排除的日期纳入分子和分母。月历取本月，周图取周一到周日，分别以计入日合计之和除以计入天数。今天和未来仍显示当日合计。
- **平均体重。** 同一自然周独立计算：有效克数以 Decimal 求和，除以有称重的天数再除以 1,000 得 kg，不套用饮食、日期早于今天或热量排除条件。两项均值各自无样本时为空、天数为 0，不固定除以 7。
- **完整备份与安全副本覆盖六类有效数据。** 保留有效饮食、模板与顺序、全部有效体重、每日详情、全部历史规则和偏好，含原标识及操作时间。按 [Q146](requirements.md)，饮食、模板、体重只取 `deleted_at IS NULL` 的行，文件不含删除标记。安全副本自身不属于六类业务数据。复盘 JSON 不能用于恢复。

行为约束见[产品需求](requirements.md)，持久化、测试与恢复要求见[首版技术方案](architecture.md)。
