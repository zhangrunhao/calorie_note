# Calorie Note｜iOS 日常记录与统计体验优化 · 实施与验收记录

**状态：2026-12-23 封存。** DR01–DR13 已按[设计规格](./2026-12-23-ios-daily-review-spec.md)与[交互原型](../../../prototypes/blue-daily-review.html)实施并通过模拟器验收。按用户要求在 `main` 共享工作区由子代理分工、主线程集成验收。规划时 `HEAD` 为 `9f99205`，`apps/ios/` 与规格基线 `005a1c3` 无差异。

**目标：** 搜到就复用，没搜到就沿用输入新建；从首页独立记体重、睡眠和备注，只维护一个热量目标；从周趋势经月历回到可编辑的某天。升级、导入和回退按同一规则处理旧数据。

**依据：** [产品需求](../../current/requirements.md) · [技术方案与 Q82](../../current/architecture.md) · [数据模型](../../current/data-model.md) · [三屏](../../../prototypes/blue-daily-review.png) · [编辑、搜索与跨月周](../../../prototypes/blue-daily-review-detail.png) · [横屏](../../../prototypes/blue-daily-review-wide.png)。产品变化以规格 §2–8 为准，旧文档和测试只约束未被替代的行为。原型只取单屏交互，不移植演示控件或模拟文件操作。

## 实施顺序与边界

沿用 iOS 17+、Swift 6、SwiftUI / Observation、Swift Charts、GRDB、Swift Testing 和 XCUIAutomation，不新增依赖。`A/`、`T/`、`U/` 分别指 `apps/ios/` 下的 `CalorieNote/`、`CalorieNoteTests/`、`CalorieNoteUITests/`。下文新类型名为建议。[工程](../../../apps/ios/CalorieNote.xcodeproj/project.pbxproj)同步源码目录给 App 和单测；纯逻辑不以 `View.swift` 结尾，单测不依赖 SwiftUI 视图。

| 顺序 | 交付内容 | 依赖与交接 |
| --- | --- | --- |
| DR01–03 | 只保留完整账本导出、导入；旧库、旧文件进入同一种新账本 | 先拆复盘导出依赖，再做版本转换，最后同步切换数据库、完整备份和安全副本。不得单独发布中间版本。 |
| DR04–06 | 统一目标、首页体重与睡眠、备注与当日设置 | DR04、05 均基于 DR03；DR06 在新入口可用后撤掉混合表单。 |
| DR07–09 | 常用排序、逐字搜索、饮食编辑与 B1 笔触 | 按序改共享的录入页和测试；排序往返依赖 DR03，底纹刷新依赖 DR04。 |
| DR10–12 | 双指标周数据、共用月历、组合图与返回首页 | DR10 读取 DR03–04 的日结果；DR11 保护 DR09 的草稿改日；DR12 合并两个入口并撤下旧统计页。 |
| DR13 | 跨模块验收、统一回归与交付记录 | 前述任务完成后执行一次全量回归。 |

**重点复核：** 旧 `exclude` 与新排除的含义不同；过滤晚重前必须校验原文件；改目标不能在未来重新冒出旧值；热量与体重不能共用分母；打开周月历不等于选择首页日期。

- 日数据沿用 `Day`、`DayRepository`、`CalorieEngine`。`LedgerSession.today` 是本地今天，`homeDay` 是首页所选日，草稿另锁打开时归属日。跨午夜按 Q127 刷新，不用系统时间重新给草稿定日。
- 写入在点击时经 `LedgerWrites` 登记，覆盖排队中的操作。提交后才通知 `session.didWrite` 或对应列表失效。写失败保留草稿或最后成功值；提交成功而刷新失败只能重读。保留请求序号与 `revision`，拒绝迟到的结果和错误。
- 仅用虚构输入和隔离库。不访问日常账本、真机、真实备份或 Notion；不改转换器、不做正式迁入、AI、同步或发布。封存、提交与推送由用户在验收后另行授权。升级会移除旧晚重并重置旧统计选择，安全副本不能撤销这次库升级；日后真机升级前应另存旧版完整备份到设备外。

## 共用验证方法

获准实施后先核对 `git status --short --branch`、`git rev-parse --short HEAD` 及上述规格、原型、B1 参考图。规划时部分材料尚未跟踪，保留已有改动。用 `xcrun simctl list devices available` 选定**一台**本地 iPhone 模拟器，整份计划复用其 `SIM_ID`。在仓库根目录的 Bash 会话定义：

```bash
xc=(-project apps/ios/CalorieNote.xcodeproj -scheme CalorieNote
    -destination "platform=iOS Simulator,id=${SIM_ID:?请先指定单台模拟器}")
check() {
  local s; local -a filters=()
  (( $# )) || return 2
  if [[ $# != 1 || $1 != all ]]; then
    for s in "$@"; do
      case "$s" in
        T/*) filters+=("-only-testing:CalorieNoteTests/${s#T/}") ;;
        U/*) filters+=("-only-testing:CalorieNoteUITests/${s#U/}") ;;
        *) return 2 ;;
      esac
    done
  fi
  xcodebuild "${xc[@]}" -configuration Testing -parallel-testing-enabled NO "${filters[@]}" test
}
```

每项先用新断言复现旧行为，再改实现，只跑该项所列定向测试。新增接口先让用例可编译；编译错误、环境失败和零用例不算行为失败或通过。核对实际执行的套件、非零用例、失败/跳过、运行时警告与 `TEST SUCCEEDED`，按实记录后再勾选。异步等待用可观察条件和有限超时，不固定休眠。

`TestDatabase` 每例独立；`TestApp.launch(id:)` 每例新 UUID，重启验证才复用。`Testing` 固定今天为 **2026-12-18**，不是原型的 12/23；周三、跨午夜和时区变化用显式 `Day` 与 `refreshToday` 测，不修改设备时钟。界面测试保留仍有效的标识，旧入口断言改测替代路径，不为跑通测试保留隐藏入口。

## DR01 · 数据管理只留「导出 / 导入」｜§7.4

**文件：** `A/Transfer/{DataView,BackupView,RestoreView,ReviewExport,ReviewExportView,ReviewModel,ReviewReport}.swift`、`A/Statistics/PeriodDetailView.swift`；`T/{RestoreTests,ReviewExportTests,ReviewModelTests}.swift`、`U/{BackupTests,RestoreTests,ReviewTests,StatisticsTests}.swift`。

- [x] 先断言数据管理只有两个业务入口，仍有本机笔数、日期范围；无 `data.review`、复盘说明、统计快捷导出。空账本也能导出；没有安全副本时导入页不显示回退。
- [x] 「导出」接现有 `BackupView` 和系统文件保存器，保留摘要复核、明文提示、取消与失败处理。「导入」接 `RestoreView`，选文件和回退共用原校验、对比、二次确认流程。回退不是第三个首页入口。
- [x] 先将 `ReviewExportView.swift` 中仍由 `BackupView` 使用的 `JSONDocument` 移出；保留 `TransferPage` 共用的 `StatisticsHeader`。移除 `ReviewRangeView`、`PeriodReviewActions` 和复盘专用实现。`RestoreTests.prepareIsReadOnly` 改用固定的虚构旧复盘 JSON 验拒绝，不再调用已移除的生成器。
- [x] 将旧复盘测试中仍有效的缺项、均值、写入期间禁止导出等断言迁到对应引擎、备份和周数据测试，再移除仅服务旧功能的用例。复验：`check T/BackupModelTests T/RestoreTests U/BackupTests U/RestoreTests U/StatisticsTests`。

## DR02 · 区分旧文件与新账本，先校验再转换｜§7.2–7.4

**文件：** `A/Transfer/{LedgerBackup,BackupValidation,BackupCodec}.swift`，按需新建 `A/Transfer/BackupCompatibility.swift`；`T/BackupTests.swift`、新建 `T/BackupCompatibilityTests.swift`。保留 [backup-v1.json](../../../apps/ios/CalorieNoteTests/Fixtures/backup-v1.json) 和 [notion-v1.json](../../../apps/ios/CalorieNoteTests/Fixtures/notion-v1.json) 原样。

**方案：** 数据库迁移号和 JSON 版本独立。建议复用 `calorie_stats_mode` / `calorieStatsMode`，`auto` 表示未排除，`exclude` 表示明确排除。旧文件也能存 `exclude`，不能按字段值猜来源，故新文件升为 **v3**，原六类业务数据和键名不变。

| 来源 | 先按来源版本校验 | 进入新账本的结果 |
| --- | --- | --- |
| 完整备份或安全副本 v1 | 体重须有晨晚标签，同日同标签不得重复；旧三种统计值合法 | 移除 `night`，三种旧选择一律转 `auto` |
| 完整备份或安全副本 v2 | 另允许显式 `null`，同日不能与晨晚记录混存 | 同上，保留无标签记录 |
| 新备份或安全副本 v3 | 每日最多一笔 `morning` 或 `null`，统计值只许 `auto / exclude` | 原样往返，不再次重置排除 |

- [x] 增加 v2、v3 虚构样例。先测旧文件中重复晚重、非法重量或未知模式必须失败，不能先过滤再放行。仍拒绝漏键、额外键、非法日期、重复 ID/顺序、未知版本、原型及复盘文件。旧测试中的「不支持 v3」改用真正的未知版本。
- [x] 将来源版本校验与转换分开：严格解码原件 → 仅对旧版执行上表转换 → 按新版约束复核。只处理体重行的 `tagCode`，不清除偏好中的 `night`。保留 ID 拼写、文本原始字节、旧份量、运动、历史规则、单日覆盖、行时间及模板顺序；不改原文件。
- [x] 返回可试装的账本及来源版本信息。旧版转换后再次按 v3 编解码应等值。先测纯转换，实际导出和安全副本写版本与 DR03 同时切换。复验：`check T/BackupCompatibilityTests T/BackupTests`。

## DR03 · SQLite v5、完整备份 v3 与安全回退同时切换｜§7.2–7.4

**文件：** `A/Storage/Migrations.swift`、`A/Weight/{WeightEntry,WeightRepository}.swift`、`A/Transfer/{LedgerBackup,BackupCodec,BackupModel,RestoreService,RestoreView,SafetyCopy}.swift`；`T/{StorageTests,WeightTests,BackupTests,BackupModelTests,RestoreTests,RestoreModelTests,SafetyCopyTests}.swift`。

- [x] 将 `BackupFixture.seed` 分成旧库和当前库用例。用 `migrate(_:upTo: "v4")` 建含晨晚双笔、仅晚、仅晨、无标签四天及三种统计选择的旧库；加入软删除、旧覆盖、隐藏字段和有效 `restore_state.file_id`。对比升级与等价旧文件导入后的六表有效内容。
- [x] 追加一次性事务迁移 `v5`，不改 `v1`–`v4`。只剔除明确 `night`，复制时显式保留 `tag_code IS NULL OR tag_code='morning'`，不能用 `<> 'night'` 漏掉 NULL。有效体重按日期唯一；新笔仍写 NULL，更正保留原 ID、创建时间和标签。去掉 `primaryWeight` 回退到晚重的路径。
- [x] 同一迁移把已有 `daily_details.calorie_stats_mode` 全部置为 `auto`，其他列和操作时间不动。不得在每次启动、读取或新格式导入时重置。保留旧迁移的异常保护、既有模板顺序和安全副本引用；注入中途失败，核对原行、索引、版本和引用均回滚，再验新装、逐级升级和重开。
- [x] 同步启用 DR02：新导出和新安全副本只写 v3。外部文件、旧副本回退都以转换后的目标做隔离库试装、回读、数量/日期对比、空账本提示和最终安装；旧版预览说明晚重及旧选择的处理。只有晚重的旧文件可能转换为空账本。
- [x] 确认前复核当前六表内容和副本标识，回退还要核对原副本内容，不能因转换抹去差异而误通过。外部文件只用已预览的不可变内容。沿用写入排空、先建并验证副本、六表与引用同事务切换、结果不明时停写核对，禁止自动重复替换。
- [x] 测取消、源损坏、空间不足、提交前中断和提交结果不明；成功后回今天、重开、回退、再次回退，确认只保留最近一份已生效副本，本机样式不变。DR03 与 DR04 连续完成，旧三选一不得继续写入新账本。复验：`check T/StorageTests T/WeightTests T/BackupTests T/BackupModelTests T/RestoreTests T/RestoreModelTests T/SafetyCopyTests`。

## DR04 · 统一日均条件、字段写入与目标生效日｜§4、§5.2、§7.1–7.2

**文件：** `A/Shared/Codes.swift`、`A/Calories/{CalorieEngine,DaySummary}.swift`、`A/Daily/{DaySettings,DayRepository,CalendarQuery,DaySettingsView}.swift`、`A/Statistics/{StatisticsModel,PeriodDetailView}.swift`；同步更新上述调用方和测试夹具。

- [x] `CalorieEngine.includes` 只判 `day < today && known > 0 && !excluded`（未知不计）。已填热量均非负，故正日合计等价于有正热量。`average` 无样本返回 `(nil, 0)`；保留 Decimal、未知、明确 0、部分缺项、分级和今日跨级提醒的区别。首页、月历和周图不各写一套判断。
- [x] 旧 `include` 仅供兼容解析。移除统计页 `ModeMenu` 和强制计入写路径。缩减 `DayRepository.apply` 为按归属日单列更新备注、睡眠、排除；保留旧字段读取与备份，不能借保存任一项整行覆盖。同步迁移引用旧枚举的测试，旧覆盖和运动用夹具建立，不通过新 UI 伪造。
- [x] 单独提供 `changeGoal(_:today:)`，区分保存正整数和确认取消。取用户点保存或确认当天，不取进入页日期。写事务内读取当日适用差值（含已关闭版本）；新设且没有差值才用 600。按生效日插入或更新，取消保留已有差值，不能跳过空目标回查旧目标。
- [x] 同事务清除 `record_date >= today` 的旧单日覆盖，不删详情行；若导入或时区变化留下更晚的规则版本，同步其目标值，保留适用差值，防止旧目标复活。即使保存值等于原默认值也要处理覆盖。昨天及以前一字不改；仅升级、导入、打开或放弃草稿均不执行此操作。
- [x] 注入规则写失败，验证覆盖和目标一起回滚。测昨天仅有单日目标无差值时仍有差额、无等级；今天目标 2,200，已知 2,200/2,201/2,799/2,800 依次绿/黄/黄/红。再验旧差值 400，取消、重启、再设仍为 400；无目标仍有合计和日均，无等级、差额或跨级提醒。
- [x] 复验：`check T/CalorieEngineTests T/DayRepositoryTests T/DaySettingsTests T/CalendarTests T/PeriodTests T/StatisticsModelTests T/BackupTests T/RestoreTests`。同步修正旧用例把未来正热量、手动计入的 0 算进均值的断言。

## DR05 · 首页并排记录体重和睡眠｜§5.1

**文件：** `A/Daily/LedgerView.swift`、`A/Weight/{WeightFormView,WeightEditModel,WeightRepository}.swift`、新建 `A/Daily/SleepPickerView.swift`；`T/{WeightEditModelTests,WeightTests,LedgerSessionTests}.swift`、`U/{WeightTests,HomeStyleTests}.swift`。

- [x] 从同一个所选日 `DaySnapshot` 渲染「今日体重 / 昨晚睡眠」，两个独立按钮，常规字号保持原体重区域高度。两种首页样式下核对首笔位置、大字号、缺值和跨日切换，不用今天的值补其他日期。
- [x] `WeightEditModel.day` 改为打开时固定值，移除 `WeightFormView` 的 `DayBar`、日期文字和换日动作。改 `select(_:)` 为仅重读原日；保留正 kg、最多两位小数、整数克存储及 `expected` 冲突保护。关闭不写，保存不删除重建。
- [x] 以「昨天新增 → 更正 → 放弃再改」替换旧体重面板换日测试。两种面板均无日期和月历；今天不变。补跨午夜和原值已变测试，冲突时不能覆盖或改读新的一天。
- [x] 睡眠按醒来日锁定，从极好到极差对应 5…1，选中即写、可清除为 NULL，空显「未记录」。测写失败回显、重开及其他列不变。复验：`check T/WeightEditModelTests T/WeightTests T/DaySettingsTests T/LedgerSessionTests U/WeightTests U/HomeStyleTests`。

## DR06 · 拆开备注、当日设置与统一目标页｜§2.3、§4–5

**文件：** `A/Daily/{LedgerView,DaySettings,DaySettingsView,OtherSettingsView}.swift`、新建 `A/Daily/{DayNoteView,GoalView}.swift`；`U/{TestApp,DaySettingsTests,CalendarTests,HomeStyleTests,LedgerTests}.swift`。

- [x] 「⋯」按写备注（已有则查看备注）→ 当日设置 → 热量统计 → 数据管理 → 其他设置排列，去掉蓝点。撤下旧 `DayPanel` 混合表单、运动输入、单日目标编辑、差值输入和分级预览；保留只读首页、样式选择和所选日预览。
- [x] 「当日备注」显示归属日期，自由文本仅点保存写入，空白清除，返回不写；跨午夜不改草稿日期。已有迁入正文原样保留，反复保存不追加或清掉 `workout_note`。仅非空白当天备注触发月历标记，单笔备注不触发。
- [x] 「当日设置」显示归属日和两行：当日实际目标或「未设置」，以及默认关的「不计入平均热量」。过去的目标无箭头、不可点；今天和未来可进入统一页。开关即存、失败恢复，排除不动合计、等级、体重、睡眠；关闭不强制计入。
- [x] 「其他设置 → 热量目标」与「当日目标」共用 `GoalView`。目标输入和已生效状态分离：无目标不预填；空、0、负数、小数、溢出均禁用「保存」。已有目标时清空输入仍显示独立红字「取消热量目标」。关闭、下滑或选「保留目标」不写；严格按规格 §4 的文案二次确认，只有「确认取消」执行关闭。
- [x] 从未来日期改目标，或在面板内跨午夜再确认，核对实际生效日。返回原入口后重新读取当日设置、两款首页、明细底纹和月历；不可一直持有打开时的旧快照。改写 `TestApp.openDetails`、带 `delta` 的旧助手及其调用方；历史差值/覆盖由隔离库或旧备份验证。
- [x] 复验：`check T/DaySettingsTests T/LedgerSessionTests U/DaySettingsTests U/CalendarTests U/HomeStyleTests U/LedgerTests`。覆盖同日返回保持浏览位置，写成功读失败只重读一次操作结果。

## DR07 · 新模板置顶与管理页拖动排序｜§2.2

**文件：** `A/Library/{TemplateRepository,TemplateListView,ReuseQuery}.swift`、`A/Food/{FoodEntryView,FoodSubmission}.swift`；`T/{TemplateTests,ReuseQueryTests,FoodSubmissionTests,RestoreTests}.swift`、`U/TemplateTests.swift`。

- [x] 由现有 `A、B` 起步，分别验证管理页新建、历史加入和编辑饮食加入 `C` 后为 `C、A、B`。三项完全重复时提示、不新增、不覆盖、不置顶。编辑排除自身；旧模板仅份量不同仍按 ID 独立管理，候选只取排序在前的一份。
- [x] 保持 `added_order ASC`，升级不反转或重编号。新增和 `reorder` 共用写事务内的顺序分配逻辑。按完整有效 ID 序列校验漏项、重复和过期顺序；先移到与现值及最终值都不重叠的空闲正整数，再写最终顺序，避免唯一索引冲突、负值和 `MAX + 1` 溢出。保留 ID、旧份量、创建时间及历史摄入。
- [x] 仅「常用 → 管理」显示手柄，松手即通过 `LedgerWrites` 保存，保存期间防止后续拖动覆盖在途结果。失败回到最后成功顺序并提示；成功刷新管理及原筛选列表，不清词。编辑、使用不重排，快捷页无拖动。
- [x] 拖成 `B、C、A`，编辑并使用 C，核对筛选相对顺序、重开及导出再导入。加入稀疏大顺序值和第二阶段写失败回滚用例。复验：`check T/TemplateTests T/ReuseQueryTests T/FoodSubmissionTests T/RestoreTests U/TemplateTests`。

## DR08 · 逐字搜索、箭头新建与蓝色加号复用｜§3

**文件：** `A/Library/ReuseQuery.swift`、`A/Food/{FoodEntryView,FoodEntryModel,FoodForm,FoodDraft}.swift`；`T/{ReuseQueryTests,FoodEntryModelTests,FoodSubmissionTests}.swift`、`U/{ContinuousEntryTests,TemplateTests,HomeStyleTests}.swift`。

- [x] 用查询中非空白 `Character` 的集合做名称包含判断，不计重复次数。测 `鸡蛋番茄`、`番茄鸡蛋`、`鸡蛋 番茄` 均命中番茄炒鸡蛋；`鸡蛋` 命中咸蛋黄鸡翅但不命中番茄炒饭；`牛奶250` 同时命中 250ml 和 520ml。补重复字、字母、纯空白、缺字和仅分类/热量/旧份量匹配的反例。
- [x] 只替换 `matches`，保留三项去重、原始 UTF-8 行标识、常用优先和历史按组最新创建时间倒序。相同候选不合并真实摄入。改掉旧测试把 `500` 中两个 0 当作必须出现两次的预期。
- [x] 去除标题栏新建和空格提示。固定搜索框，滚动区首行为蓝色「新建饮食」或 `新建「原文」`，再列常用、历史；不留额外 16pt 隔离带。空词、无结果、部分及完全同名均可见。`food.new` 仅标在行尾蓝色 `›` 按钮，不给整行手势；文字、空白、点搜索框都不新建。
- [x] `entry.clear` 有原始输入才显示灰圆白 `×`，辅助名称「清空搜索」，无「清空」文字。清词、回顶、恢复候选并聚焦，不触发 `entry.close`。两组 `＋` 共用无底无圈蓝色图标、线宽、对齐和原 48×48 pt 触区；行文字不写入，保留长按历史加入常用。
- [x] 二层新建无词为空，有词原样带入（含内部及首尾空格），均首次聚焦名称末尾。用不再点框直接输入后缀验证光标，纯数字仍是名称。名称必填、热量可空；取消保留原词和结果，成功才清词回顶。改写 `assertNewInHeader`、大字号防误触和旧的热量自动聚焦断言。
- [x] 两组各点一次只多两笔，保留原词、筛选、滚动和焦点。沿用 `inputVersion`、请求序号与串行队列，测 A→B→A、清空后迟到结果、部分失败、短列表和边界拖动收键盘不误加。复验：`check T/ReuseQueryTests T/FoodEntryModelTests T/FoodSubmissionTests U/ContinuousEntryTests U/TemplateTests U/HomeStyleTests`，实看软键盘和两种字号。

## DR09 · 编辑饮食改日与 B1 网点荧光笔｜§2.1、§2.3

**文件：** `A/Food/{FoodForm,FoodSubmission,FoodRepository}.swift`、`A/Daily/{DayBar,LedgerView,MealShare}.swift`，按需新建 `A/Daily/MealMarkerView.swift`。参考 [B1 笔触](../../../design-demos/meal-fills/markers.png)与[整屏第 2 页](../../../design-demos/meal-fills/markers-daily.pdf)，不照搬旧体重行。[早期底纹对比](../../../design-demos/meal-fills/compare.png)与[整屏草稿](../../../design-demos/meal-fills/daily.pdf)仅供追溯。

- [x] 编辑时「更多信息」和「加入常用」同排独立点击。默认折叠，展开依次为整行可点的「当前日期」、分类、单笔备注；新建始终没有日期。`draft.date` 绑定 `draft.day`，月历只回填草稿。更新 `U/CalendarTests`、`U/LedgerTests` 的改日步骤，验取消不移动、折叠再展开不丢值。
- [x] 「加入常用」立即复制当前名称、热量、分类，不展开、不带日期/备注/旧份量，不代替保存；放弃饮食草稿不撤销模板。保存改日沿原 ID 更新，保留创建时间、单笔备注和旧份量；原日与新日的目标、排除、当天备注不随笔移动。核对两日合计、分级和跨周重算。
- [x] 沿用 `MealShare` 的 Decimal 分界和 `min(单笔 / 有效目标, 1)`，只替换矩形背景。按整行宽度从左绘制轻薄笔触，扫过文字下半部，网点左大右小；装饰不拦点击、不朗读、不撑高行，不加底轨、横线或百分比。
- [x] 目标 2,000，1,000/1,001/1,300/1,301 分别蓝/黄/黄/红；超额封顶，0、未填或无目标不画，0 和未填文案不同。核对长名、大字号、两种样式、改目标和移日后的截图。复验：`check T/MealShareTests T/FoodRepositoryTests T/FoodSubmissionTests T/DayRepositoryTests U/LedgerTests U/CalendarTests U/TemplateTests`。

## DR10 · 同一自然周，两个独立样本集｜§6、§7.1–7.2

**文件：** `A/Statistics/Periods.swift`、新建 `A/Statistics/{WeeklySeries,WeeklyQuery}.swift`，复用 `A/Daily/CalendarQuery.swift`、`A/Weight/WeightRepository.swift`；`T/PeriodTests.swift`、新建 `T/WeeklySeriesTests.swift`、`T/WeeklyQueryTests.swift`。

- [x] `WeeklyRow` 以周一 `Day` 为 ID，含周一至周日范围、可空日均 kcal/平均 kg、各自计入天数及体重线段 ID。默认本周加此前 7 周；「全部」取有效饮食、保留体重及已保存每日详情的最早归属周至本周，模板和规则时间不扩展范围。空库、仅未来数据不得生成反向区间。
- [x] 在同一个 `queue.read`、同一个 `today` 下批量读取 `DayRepository.summaries(in:today:db:)` 和 `WeightRepository.entries(in:db:)`，按周排列并保留空周。不逐日开读事务，不把饮食和体重逐笔连接造成重复。热量复用 `CalorieEngine.average`；体重按有值日累加整数克的 Decimal 值，除以称重天数和 1,000，不套热量的日期或排除条件。只在展示时取显示精度。
- [x] 周三看周一 2,000、周二 2,400，周三和周五也有记录：日均 2,200/2 天；排除周二后 2,000/1 天。跨至周四仅符合条件的周三加入；提前排除周三则仍不计。月历始终显示今天、未来合计。空白、全未填、仅 0 的一周为 `nil/0`，补 300 后为 `300/1`。
- [x] 两天称重、另三天饮食，各除以 2 和 3。用 DR03 四日旧样本验首页依次为晨重、未记录、晨重、原无标签值，周均为三值之和除以 3。缺热量不截体重线；缺体重分段，单点可见。再测跨月、跨年、补记、跨周移动、删除最后一笔与恢复后的首周变化。
- [x] 复验：`check T/PeriodTests T/WeeklySeriesTests T/WeeklyQueryTests T/CalendarTests T/DayRepositoryTests`。同一批输入比较首页日结果、月历和周图，不对周均再取平均。

## DR11 · 让热量月历同时支持选日、草稿与选周｜§2.1、§6

**文件：** `A/Daily/{CalorieCalendarView,CalendarQuery,DayBar}.swift`，提取可单测的日历网格范围计算；`T/CalendarTests.swift`、`U/{CalendarTests,LedgerTests}.swift`。

- [x] 将现有 `MonthContent` 的月初占位格改为可加载的相邻月份真实日期。网格从月初所在周的周一到月末所在周的周日，按完整 ISO 日期标识；日均和计入天数仍只截取本月。不改变首页选日或饮食草稿的写入目的地。
- [x] 增加周上下文与显式选日回调。周模式打开周一所在月，顶部读同一 `WeeklyRow` 的起止日期、热量和体重，突出整周七格；保留每日热量、分级、缺项、当天备注和翻月。周摘要不冒充本月日均；浏览与关闭不触发选日。
- [x] 测 2026-11-30 至 12-06、2026-12-28 至 2027-01-03 的范围、高亮、邻月可点及本月分母。翻月、换日或 `revision` 更新时旧结果不能覆盖新月。复验：`check T/CalendarTests U/CalendarTests U/LedgerTests`；从图表进入和退出在 DR12 验证。

## DR12 · 组合图、横屏与点日回首页｜§6

**文件：** `A/Statistics/{StatisticsModel,StatisticsView,CalorieChartView,CalorieSeries,Periods,PeriodDetailView}.swift`、`A/Daily/LedgerView.swift`、`A/App/CalorieNoteApp.swift`；`T/{StatisticsModelTests,PeriodTests}.swift`、`U/StatisticsTests.swift`。

- [x] 模型改读 DR10 的周序列。只留「全部 / 最近 8 周」，默认本周结束的 8 周窗口，左右滑动按自然周浏览更早数据，回最近复位，不越过本周。「全部」不切月/年，长历史仍能逐周查看。范围、锚点、今天、`revision` 和请求序号共同保护重载；无样本、加载中和失败可重试分开显示。
- [x] 用同一周横坐标绘制左轴蓝柱（日均 kcal）和右轴橙线及点（平均 kg）。两轴独立求显示范围，热量柱从 0 起；只将绘图坐标映射到共用高度，刻度、摘要和辅助标签读原值。覆盖单点、恒重、两侧量级悬殊、空周和单侧缺失，整段两项都无值才显示空态。
- [x] 竖屏核对图例、日期范围和摘要；横屏利用宽度，不重置范围、位置或数值。移除目标线、日/月选择、表格、周数菜单、旧逐日菜单、「查看明细」及统计内饮食列表。清理不再引用的 `CalorieSeries`、`PeriodDetailView` 和相应用例，保留数据管理仍使用的公共标题栏。
- [x] 点柱或体重点一次即打开 DR11 周月历，滑动不能误选。仅关闭留在原图表位置，首页选日不变；明确点日才传回日期、收起面板并退出统计，由 `LedgerSession.select` 切到该日。首页可编辑，返回统计后重新读取，两层关闭不能重复跳转。
- [x] 将原逐日三选一测试改为「当日设置排除 → 周图变、体重不变」；另测迟到请求、横竖屏滑动、点单侧数据、11/30 周点 12/2 回首页、关闭不跳转和跨年。复验：`check T/StatisticsModelTests T/WeeklySeriesTests T/WeeklyQueryTests T/CalendarTests U/StatisticsTests U/CalendarTests U/BackupTests`，留存两种方向的截图。

## DR13 · 交付验收与封存

- [x] 在同一台模拟器用隔离账本走完整路径：旧版虚构备份预览与取消 → 确认导入 → 调序、记一笔、改日、排除、写备注 → 周图点日回首页 → 系统导出 → 导入并重启 → 回退。复核原文件未改、摘要与实装一致、模板顺序、排除、历史目标、隐藏字段、体重和本机样式。记录系统选取与保存是否实际完成，不能用内存测试替代。
- [x] 对照下表核验证据。全部实现和定向测试完成后，按 Q82 在原模拟器执行**一次** `check all`。分别记录单元/集成与界面用例数、失败、跳过和运行时警告；若有阻塞说明原因和未验项，不沿用旧版通过数。
- [x] 执行 `xcodebuild "${xc[@]}" -configuration Debug build`、`swiftlint lint --strict --quiet apps/ios/CalorieNote apps/ios/CalorieNoteTests apps/ios/CalorieNoteUITests`、`git diff --check`，核对新增文件、构建结果和改动边界。模拟器验收不代表真机、真实账本或其他系统版本通过。
- [x] 更新 `docs/current/{requirements,architecture,data-model}.md`，区分已实现与未验证项，每份不超过 300 行。更新 README、规格状态，修复已撤下源码的文档链接。
- [x] 已按用户确认将本计划和规格归入 `docs/archive/2026-12/`，同步修正 README、原始反馈与当前文档中的相对链接。

### 实际验收记录（2026-12-23）

**统一回归：** Xcode 27.3，单台 iPhone 17（iOS 26.5）模拟器，`Testing` 串行执行一次全量测试。`.xcresult` 为 Passed：单元/集成 126 项、界面 46 项，**共 172 项通过，零失败、零跳过、零运行时警告**。Debug 构建、SwiftLint 0.65.1 严格检查、主语言服务器诊断和 `git diff --check` 通过。日志有模拟器辅助功能库重复类、调试器版本查询及未依赖 AppIntents 的元数据跳过提示。

**定向验证：** 合并重叠套件运行，不将各轮数字相加。DR01 先复现三个旧入口断言失败，调整后 21 项通过。新旧账本和日计算先复现旧晚重、旧统计选择、未来日期、模板顺序与逐字查找的差异，再通过迁移、故障回滚、恢复和[跨模块往返](../../../apps/ios/CalorieNoteTests/DailyReviewTests.swift)验证。另核对[等价 v4 库升级与 v2 文件导入](../../../apps/ios/CalorieNoteTests/BackupCompatibilityTests.swift)得到相同的六表有效内容。

**界面和复核：** 实看软键盘、两种字号、B1 临界颜色和横竖屏周图。定向测试曾把体重面板后的首页日期算入面板、未等键盘和旋转完成、忽略系统弹框的整体缩放；修正作用域和等待条件，按屏幕实际尺寸比较按钮后复验通过。独立审阅后补齐仅未来有旧目标的取消路径、跨日后取消入口及周摘要刷新、空备注不新增详情日。最后一组定向验证为 24 项单元/集成和 6 项界面，全部通过。

**系统文件操作（不计入 172 项）：** 临时界面探针经系统文件面板选取虚构 v1，核对转换后摘要，取消无写入，再次选择并确认。调序、添加、改日、排除、写备注及周图回首页后实际导出 v3；新增一笔，再导入该文件，重开后回退找回新增记录。核对原件字节未变、历史目标、隐藏字段、模板顺序、排除、体重和本机样式。前两轮修正文件定位与确认窗标识，第三轮通过；临时探针和示例文件已移除。

**边界：** 未在真机、iOS 17 运行时或真实备份上验证，不代表已安装、已正式迁入或可直接覆盖日常账本。

## 规格 §8 验收索引

| # | 规格场景 | 责任任务与主要证据 |
| --- | --- | --- |
| 1 | 编辑、改日与加入常用 | DR07、09：原 ID、草稿取消、独立模板与两日重算 |
| 2 | 模板排序 | DR07、13：三入口置顶、拖动、失败回滚和文件往返 |
| 3 | B1 颜色临界值 | DR09：`MealShareTests` 与两款首页截图 |
| 4 | 查找和新建 | DR08：逐字样例、仅箭头、末尾续写、取消 |
| 5 | 清空搜索 | DR08：框内圆形 `×`、焦点、回顶与零写入 |
| 6 | 常用与历史复用 | DR08：两枚 `＋` 的触区、两笔和搜索状态 |
| 7 | 设置与取消目标 | DR04、06：未来入口、旧覆盖、历史只读与二次确认 |
| 8 | 分级与取消 | DR04、06：阈值、旧差值、关闭后无等级 |
| 9 | 体重归属日 | DR05：无日期面板、补记、更正和跨午夜 |
| 10 | 首页与备注 | DR05、06、13：睡眠清除、仅月历标记、隐藏字段往返 |
| 11 | 跨日与排除 | DR04、10、12：周三至周四、提前排除、体重不变 |
| 12 | 空白、未知与 0 | DR04、10：空均值与补记后 `300/1` |
| 13 | 两组样本独立 | DR10、12：分母、单侧有值与体重断线 |
| 14 | 统计回看 | DR11、12：两方向、跨月跨年、关闭与点日两条路径 |
| 15 | 旧统计选择 | DR02–04、13：旧三态重置，新排除重开及回退不丢 |
| 16 | 体重取舍 | DR02、03、10：四日样本经升级与导入得到相同三笔 |
| 17 | 导出与导入 | DR01–03、13：两入口、拒绝复盘、确认前不写、整体替换与回退 |

**不扩展范围：** 不引入分词或数字特判、单日目标编辑、可配置分级、独立运动/饮品表单、睡眠时长、多维统计、因果分析及规格 §8 的其他非目标。
