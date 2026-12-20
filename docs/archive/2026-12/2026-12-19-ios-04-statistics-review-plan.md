# 计划 04｜统计与复盘 · 实施与验收记录

**已在 `main` 完成开发和模拟器验收，计划 04 已封存。** 用户确认[设计规格](./2026-12-19-ios-04-statistics-review-spec.md)及实施计划，并指定在 `main` 顺序执行 T11 → T12 → T13。保留开始时已有的原型和文档改动。下文保留计划步骤，实际结果与验证边界见末节。

[产品需求 Q31–Q35、Q55–Q59、Q92、Q129、Q133–Q145](../../current/requirements.md) · [技术方案与 Q82](../../current/architecture.md) · [复盘 JSON v1](../../current/data-model.md) · [交互原型](../../../prototypes/blue-review.html) · [三屏预览](../../../prototypes/blue-review.png) · [路线图](./2026-12-18-ios-v1-plan.md)

**验收主线：** 从首页打开周折线图，查上周某天的饮食并排除该日。返回仍在上周，周表、周图和同周复盘文件的计入天数及日均一致；月历与整月统计同步重算。当天明细和首页选日不变。恢复自动后重新计入。复盘不能恢复数据库。

## 执行条件与测试命令

- [x] 开工时核对 `git status --short --branch`、`git log -1 --oneline` 和 `xcrun simctl list devices available`，保留已有改动。编写计划时 HEAD 为 `aa49d2e`；[计划 03 的 64 项通过记录](2026-12-19-ios-03-daily-records-plan.md)仅供对照，不是本期测试结果。
- [x] 在仓库根目录选择一台本地可用的 iPhone 模拟器，将 `SIM_ID` 仅设在当前终端。全程用同一台；不安装运行时、不改签名、不测真机。环境不满足时停下说明。测试仅用虚构数据和独立临时库，不读日常账本。
- [x] 沿用 iOS 17、Swift 6、SwiftUI、Observation、Swift Charts 和现有 GRDB `DatabaseQueue`。`A/`、`T/`、`U/` 分别代表 `apps/ios/` 下的 `CalorieNote/`、`CalorieNoteTests/`、`CalorieNoteUITests/`。[工程](../../../apps/ios/CalorieNote.xcodeproj/project.pbxproj)同步目录；单测排除 `CalorieNoteApp.swift`、`*View.swift`。界面、Charts 和系统文件适配放在 `*View.swift`，模型及编码逻辑独立可测。无需新依赖、迁移或偏好字段。

在 Bash 中定义一次：

```bash
check() {
  local target
  case "${1-}" in
    CalorieNoteTests/*|CalorieNoteUITests/*) target=$1 ;;
    all) target= ;;
    *) return 2 ;;
  esac
  xcodebuild -project apps/ios/CalorieNote.xcodeproj -scheme CalorieNote \
    -configuration Testing -destination "platform=iOS Simulator,id=${SIM_ID:?选择一台 iPhone 模拟器}" \
    -parallel-testing-enabled NO ${target:+"-only-testing:$target"} test
}
```

每个行为先写用例，必要时仅补可编译的接口，再用下列定向命令确认因行为缺失而失败；随后最小实现、复测、重构。编译失败、环境失败和零用例均不算红灯。日常只跑相关用例，可在类名后追加方法名。每项结束执行 `check all`，检查 `.xcresult` 中实际执行的测试、失败、跳过和运行时警告，确认 `** TEST SUCCEEDED **`。未通过项先解决或报告阻塞，不能改用另一台设备规避。

[单测临时库](../../../apps/ios/CalorieNoteTests/TestDatabase.swift)每例独立；[界面测试](../../../apps/ios/CalorieNoteUITests/TestApp.swift)每例用新的 `TestApp.launch(id: UUID())`，只有同一用例重启时复用 ID。[Testing 时钟](../../../apps/ios/CalorieNote/App/CalorieNoteApp.swift)固定今天为 **2026-12-18**，与原型的 12-19 不同，但上周都是 12-07 至 12-13。跨日用受控 `Day` 和会话测试，不改系统时间或生产时钟。

## T11｜公历窗口、日结果与图表数据

**新增：** `A/Statistics/Periods.swift`、`A/Statistics/CalorieSeries.swift`、`T/PeriodTests.swift`。**修改：** `A/Calories/DaySummary.swift`、`A/Calories/CalorieEngine.swift`、`T/CalendarTests.swift`。复用 [Day](../../../apps/ios/CalorieNote/Shared/Day.swift)、[区间查询](../../../apps/ios/CalorieNote/Daily/CalendarQuery.swift)和 [CalorieEngine](../../../apps/ios/CalorieNote/Calories/CalorieEngine.swift)。

- [x] **先测窗口。** `PeriodTests.turnOfYear` 固定 2027-01-01：日页为 2026-12-26 至 2027-01-01，8 周中的最后一周为 2026-12-28 至 2027-01-03，12 个自然月覆盖 2026-02 至 2027-01。往返相邻整页首尾相接；2024 年 2 月含 29 日。`clippedPeriods` 覆盖单日、跨月同周、跨年、超过 12 个月及日期上下界。运行 `check CalorieNoteTests/PeriodTests`。
- [x] **实现统一分段。** `Periods.windows` 接收维度、锚点和整页偏移，零页含锚点，向前看历史每次移动 7 日、8 周或 12 月。用 `adding(days:)`、`mondayIndex`、`monthRange`、`adjacentMonth(_:)`，不加固定秒数。`Periods.intersections` 按同一自然边界切分任意闭区间，不套页长。越界翻页不可用，不崩溃、不丢最后一天。
- [x] **先测日结果。** 扩展 `CalendarTests.wholeMonthMatchesDailyResults`，逐日对照首页与区间的目标、差值和分级：覆盖起日前规则、关闭默认仍保留差值、单日覆盖和无规则。运行 `check CalorieNoteTests/CalendarTests`。将 `DayFacts.delta` 随 `evaluate` 传入 `DaySummary`，没有差值保留 `nil`，不从颜色或目标推断；不改变现有日合计与计入算法。
- [x] **先测均值和断线。** `pointsAndGaps`：有效日 1000、1001，另有排除日 3000、空白日、今天及全未知日，周均 `1000.5`、计入 2 天。再测手动计入明确零、手动计入全未知、部分未知、提前记录、空周期。用两周分别计入 1 天和 2 天的样例证明月均按日等权。检查摄入线和目标线各自的连续段、单个孤立点以及周月无目标。
- [x] **实现共享结果。** `CalorieSeries` 按实际起止日标识周期行，日行取 `known`、`unknown`、`mode`、`included`、`target`，周月对各自日切片调用 `CalorieEngine.average`。有值未计入仍保留日值，标为空心且不连线；无值断开不画点。目标只在日维度按有目标的连续日期生成。均值保持 `Decimal?`，仅展示时格式化到最多一位小数。
- [x] **验收。** 重跑 `check CalorieNoteTests/PeriodTests`、`check CalorieNoteTests/CalendarTests`、`check CalorieNoteTests/CalorieEngineTests`。核对无效日不增分母、月历结果不变及无新增存储，再运行 `check all`。

## T12｜周图、表格、只读明细与逐日调整

**新增：** `A/Statistics/{StatisticsModel,StatisticsView,CalorieChartView,PeriodDetailView}.swift`、`T/StatisticsModelTests.swift`、`U/StatisticsTests.swift`。**修改：** `A/Daily/LedgerView.swift`，按需在 `A/App/CalorieNoteApp.swift` 装配模型。复用 [LedgerSession](../../../apps/ios/CalorieNote/App/LedgerSession.swift)、[DayRepository](../../../apps/ios/CalorieNote/Daily/DayRepository.swift) 和 [FoodRepository](../../../apps/ios/CalorieNote/Food/FoodRepository.swift)。

- [x] **先测主流程。** `StatisticsTests.testExcludeFromPreviousWeek` 经现有 `day.date`、`calendar.<日期>` 和 `entry.quick` 在 12-07、12-09 分别录入 1000、2000。记住首页选日，打开「⋯ → 热量统计」。用 `check CalorieNoteUITests/StatisticsTests` 先证实缺少入口。随后分步断言默认周图选上周、日均 1500、计入 2 天；排除 12-09 后为 1000、1 天。仍能展开该日的 2000，不能编辑；切表和返回不丢位置，首页仍是原选日。
- [x] **先测状态。** `check CalorieNoteTests/StatisticsModelTests`：覆盖上周无点选最近有值周期、整页空态仍可切表、排除最后一个有效日后仍留在原明细、图表互切、跨日保留历史及「回到最近」。用受控异步读写复现 A → B → A 乱序、迟到的错误、同日连点、写失败和写成功后刷新失败。断言重读不重写。
- [x] **实现读取与选择。** 在现有 `NavigationStack` 中进入统计。模型持有维度、展示方式、实际窗口、选中区间和滚动定位；日期行展开状态按 `Day` 管理，不用数组序号。按整页范围一次调用 `days.summaries(in:today:)`，按范围、今天、`session.revision` 及请求序号接受结果。切图表不重新选日。换日重算自动计入，已选历史区间不平移。冷启动不恢复图表偏好。
- [x] **实现图和表。** 首页保留「每日详情」及备注标记，旁边增加「⋯」，先接热量统计，T13 再接可用的数据管理。沿用 `LedgerInk`。Swift Charts 仅绘制 T11 的顺序、分段、点样式及日目标虚线；点选先更新摘要，再由「查看明细」进入。表和图一次只显示一种，周、月表最近在前；空态、加载中、失败重试分开。为切换、选中摘要、日期与状态提供可访问名称和稳定测试标识。
- [x] **明细与写入。** 周、月明细按日期正序列出整个周期；日图可进当日明细。日表和周期明细点日期展开或收起，展开时由仓库在 `queue.read` 内调用 `food.entries(on:db:)`，按创建倒序展示名称、份量和热量；缺名称显示「未命名」，缺热量显示「未填」，不复用可编辑的首页按钮。「自动 / 计入 / 排除」菜单同时显示选择与实际计入结果，仅提交 `days.apply([.mode(mode)], on: day, today: session.today)`，成功后 `session.didWrite(on: nil)`，不调用 `select`。同日写入期间防重复；失败保留原选项，保存后刷新失败只重读。跨页面返回不能丢失已提交写入的刷新信号。
- [x] **补齐回归。** 在临时库对照同日备注、睡眠、运动、目标、饮食和体重未变。由每日详情反向改为自动，验证月历和统计同步；回归改日、删除后新旧区间重算。界面再测切月翻页、进入并返回、同 ID 重启恢复周图且手动选择仍在。单独检查灰色空心点、缺口、目标线和滚动定位，不用数值断言替代视觉检查。
- [x] **验收。** 重跑 `check CalorieNoteTests/StatisticsModelTests`、`check CalorieNoteUITests/StatisticsTests` 及改动涉及的日历和设置用例，随后 `check all`。T12 结束时不留无效导出按钮。

## T13｜按日期归组的复盘 JSON、预览和系统保存

**新增：** `A/Transfer/{ReviewExport,ReviewReport,ReviewModel,DataView,ReviewExportView}.swift`、`T/{ReviewExportTests,ReviewModelTests}.swift`、`U/ReviewTests.swift`。**修改：** `A/Daily/LedgerView.swift`、`A/Statistics/PeriodDetailView.swift`，按需扩展 `A/Daily/CalendarQuery.swift`、`A/Food/FoodRepository.swift`、`A/Weight/WeightRepository.swift` 和 App 装配。不改数据库版本。

- [x] **先测范围。** `check CalorieNoteTests/ReviewExportTests`：`clippedRange` 只取 2026-01-31 至 02-01，目标 2200 从 01-01 生效，两日各记一笔正热量，范围两侧及已删除记录使用不同数值。断言首日目标 2200，2 个日期、1 段周、2 段月，每月仅计入 1 天。另测范围内关闭默认后单日覆盖、仅备注日与晨晚重、空白日、零与未知、同日多笔、闰日、跨年、同一天、超过一年、反向起止。构造闭区间前先校验顺序。
- [x] **同一快照取数。** `ReviewExport` 接受区间和冻结的今天，只开一次 `queue.read`。在同一个 `Database` 上复用 `DayRepository.summaries(in:today:db:)` 的逐日结果和有效规则；按区间批量读详情、有效饮食与晨晚重，按日期归组。需要的批量读取放在各仓库内复用现有私有解码，不逐日调用异步 `load`，不嵌套读队列。T11 的自然周期交集和均值同时供周、月汇总。
- [x] **先测格式再编码。** 独立解析 JSON，逐层核对[已确认字段清单](../../current/data-model.md)、`type: calorie-note.review`、数字版本 `1`、日期顺序、显式 `null` 与空数组。验证缺键不等于 `null`，未命名不写占位文字，分类、睡眠和分级为可读文字。`weightKg` 用 `Decimal(grams) / 1000` 编为数字，不直接使用字符串 `kilograms`。分开 `mode` 与 `included`，保留未按界面取整的 `averageKcal`，空均值为 `null`。仅编码复盘字段，不直接序列化数据库行、备份或原型对象。
- [x] **先测预览一致性。** `check CalorieNoteTests/ReviewModelTests`：注入可控读取、编码与保存结果。覆盖选区改变、跨日、数据修订、过期请求、统计写入中、重复触发、系统取消、生成或保存失败。校验过期内容不能保存、未变的预览与文件字节相同、失败保留选区、取消不报成功。
- [x] **接入两个入口。** `check CalorieNoteUITests/ReviewTests` 先验证缺少数据管理和明细导出。首页「⋯ → 数据管理」初始为 12-07 至 12-13（Testing），上周按本地今天而非首页所选日计算；周、月明细直接传实际区间。共用预览、导出控件和明文提示。数据管理展示日期数、笔数、周期数、日均、计入天数；日期编辑不改变首页。两处均允许跳过预览直接导出。
- [x] **系统保存。** 将区间、今天、修订号和不可变 JSON 数据绑定在一起。预览显示这份内容；写入未完成时不交给系统，已过期则刷新并提示重新核对。用 SwiftUI `fileExporter` 保存 `.json`，默认名 `calorie-note-review_<起日>_<止日>.json`。禁止上传、输出正文到日志或写入仓库。取消、错误、成功分别处理，不把打开系统面板当成保存成功。
- [x] **验收。** 重跑 `check CalorieNoteTests/ReviewExportTests`、`check CalorieNoteTests/ReviewModelTests`、`check CalorieNoteUITests/ReviewTests`，再 `check all`。在同一模拟器用虚构数据核验系统保存和取消。实际文件只放隔离临时位置；若系统面板未能验证，单列未测项，不用模型测试冒充系统保存通过。

## 交付与对账

- [x] **独立对账。** 复现原型上周：12-07 至 12-13 的已知合计依次为 `1830、1725、2680、1810、无值、1995、1700`，均为虚构样本。确认 `11740 / 6` 显示 `1956.7`；排除 12-09 后其明细和 `2680` 仍在，`9060 / 5 = 1812`。在同一状态下从两个入口导出同一周，独立解析文件（不调用生产计算），从逐笔数据、日期和选择重算合计、计入、周均、裁剪后的月均。月历整月只与整月选区对照。恢复自动后回到原结果。
- [x] **自查。** 检查 `git diff --check`、新增文件、Swift 诊断、关键界面和各阶段测试记录。区分自动验证、模拟器交互验证和未验证项，记录实际日期、单台环境、用例数及已知问题。若验收后改代码，在同一台复跑受影响测试及完整回归。
- [x] **文档收尾。** 验收完成后先更新 `docs/current/` 中的实现和验证边界，再将本规格和计划连同结果归档到 `docs/archive/YYYY-MM/`，修正入口及路线图链接。计划 05 的备份恢复另行讨论，正式切换前仍以 Notion 为准。

## 实际结果与验证边界（2026-12-19）

Xcode 27.3，单台 iPhone 17（iOS 26.5）模拟器，基线 `aa49d2e`。各阶段的 `Testing` 全量 `.xcresult` 均为 Passed，零失败、零跳过、零运行时警告。Debug 模拟器构建成功；仍有 AppIntents 元数据提取跳过提示。29 份新增或修改的 Swift 文件通过严格 SwiftLint 和 LSP 诊断。自查，无委派或提交。

| 阶段 | 初次失败与修复 | 完整回归（单元/集成 + 界面） |
| --- | --- | --- |
| T11 | 首次 6 项中 5 项失败：窗口、交集、周期行及每日差值尚未返回。实现后 10 项定向测试通过。 | 51 + 17 = **68/68** |
| T12 | 先复现缺少「⋯」入口与 4 项模型测试失败。实现后修正计入天数的界面查询类型，验证读写乱序、同日防重、排除后仍能看明细、重启及反向修改。 | 55 + 19 = **74/74** |
| T13 | 先复现 3 项导出、1 项入口和 4 项状态测试失败。自查另发现生成中改为反向范围、再改回原范围会卡在加载状态。先复现再修复失效请求清理，加入回归。 | 63 + 21 = **84/84** |

**同台补充验收（不计入 84 项）：** 使用独立 Testing 库与虚构记录，核对原生周图、月表、日图空心点、目标断线与明细展开收起。由每日详情恢复自动后，周均从 1812 回到 1956.7，月历与整月统计均显示 1950。再次排除后，旧预览不能直接保存，重新预览才可导出；首页日期未变。

从周明细预览后保存，再从数据管理取消一次并直接保存到模拟器本地。取消未报成功，两个入口保存的文件逐字节相同。在仓库外独立解析：7 个日期、9 笔饮食、1 笔热量未知、1 个空白日；排除日仍含 3 笔饮食及晨重。按原始值重算计入 5 天，周均与裁剪后的月均均为 1812 kcal。未把临时测试程序、数据库或复盘文件加入工程。

**边界：** 过期读取、跨日、生成与保存失败通过模型和临时库验证。明细收起检查了界面，不单独模拟底层查询延迟到收起后返回。未模拟实际磁盘写满、极大量数据或真机跨午夜，未测真机和 iOS 17 运行时。未读取或迁入真实数据。发布前 TestFlight 由用户验证。
