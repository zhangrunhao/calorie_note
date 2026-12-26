# Calorie Note｜iOS 首页与热量反馈实施计划（第三批）

**状态（2026-12-26）：HF01–HF09 已实施并封存。** 开发基线 `3f4fa67`，同机一次全量回归 222/222 通过。下文 Q1–Q18 指[第三批设计规格](2026-12-26-ios-home-feedback-spec.md)的局部题号；本批变更以该规格为准，其余沿用[产品需求](../../current/requirements.md)。验收结果见文末。

[首页与明细](2026-12-26-ios-home-feedback.png) · [表盘边界](2026-12-26-ios-home-feedback-dials.png) · [普通月历与周月历](2026-12-26-ios-home-feedback-calendar.png)

**目标：** 首页和月历按同一套规则反馈全天摄入。只填名称的饮食按 0 kcal 计算；没有饮食记录的日期只在首页显示零读数。两款表盘、单笔底纹和体重睡眠卡片分别按规格调整。

**边界：** 不改变热量选填、编辑与复用、模板查重、目标生效日、日均统计和体重计算。不改 SQLite v5、备份及安全副本 v3、本机偏好键，不重写历史记录。不做粘贴权限、录入流程改版或其他批次需求。只用虚构数据和隔离库，不操作日常账本、真实备份、真机或 Notion。

## 范围与顺序｜Q1

| [原反馈](2026-12-24-ios-trial-feedback.md) | 规格 | 任务与交接 |
| --- | --- | --- |
| 3 全天分级 | Q2–Q8、Q16 | HF01 统一计算和名称 → HF02 验证历史、统计及恢复。首页和月历共用日结果。 |
| 9 首页表盘 | Q12–Q16 | HF03 接通零读数和差额 → HF04 调整两款表盘与设置预览。 |
| 2 明细底纹 | Q9–Q11、Q16 | HF03 先改明细数字，HF05 再改独立的单笔占比、颜色和笔触。 |
| 1 体重与睡眠 | Q17 | HF06 校正基线、分隔与热区，结合两款表盘验收。 |
| 4 月历说明 | Q18 | HF07 复用 HF01 的分级和 HF02 的日结果，核对普通月历和周月历。 |

按编号推进。HF01–07 不单独交付中间状态；HF08 补齐录入回首页和跨页面验证，HF09 统一回归。每项先改行为断言，再实现并定向复验；只在实际通过后勾选。

`A/`、`T/`、`U/` 分别指 `apps/ios/` 下的 [CalorieNote](../../../apps/ios/CalorieNote/App/CalorieNoteApp.swift)、[CalorieNoteTests](../../../apps/ios/CalorieNoteTests/TestDatabase.swift)、[CalorieNoteUITests](../../../apps/ios/CalorieNoteUITests/TestApp.swift)。沿用 Swift 6、iOS 17+、SwiftUI 和 GRDB，不加依赖。[工程](../../../apps/ios/CalorieNote.xcodeproj/project.pbxproj)按目录同步，单测不编入 `*View.swift`、`CalorieNoteApp.swift`、`FoodForm.swift` 和 `DayBar.swift`。可单测的读数和绘图规则放在非视图文件里。

## 先区分空白日与零摄入｜Q4、Q15–Q16

以下为虚构验收样本，`T = 2200`、`D = 600` kcal，不是新装默认值。`nil` 指一笔有效饮食的热量留空。末列假设是早于今天、未排除的日期。

| 当日饮食 | 首页已摄入 / 差额 | 月历读数与分级 | 日均计入 |
| --- | --- | --- | --- |
| `[]`，含仅有备注或称重 | 0 / 剩余 2200，显示空白日提示 | `—`，不分级，保留已有备注标记 | 否 |
| `[nil]`、`[0]` 或 `[nil, 0]` | 0 / 剩余 2200，有几笔就显示几笔 | 0，减脂范围 | 否 |
| `[800, nil]` | 800 / 剩余 1400 | 800，减脂范围 | 800，1 天 |
| `[2200]` | 2200 / 剩余 0 | 2200，减脂范围 | 2200，1 天 |
| `[2201, nil]`、`[2799]` | 分别超出 1、599 | 各自合计，平稳体重 | 各按实际合计计入 |
| `[2800]` | 2800 / 超出 600 | 2800，热量超标 | 2800，1 天 |

**目标或差值缺失时：** 未设目标不显示差额、不分级；历史日期仅有单日目标、没有差值时照算差额但不分级。两者均不触发跨级提醒，也不影响正摄入日的统计资格。

## 共用验证方法

获准实施后先核对 `git status --short --branch`、`git rev-parse --short HEAD`，保留已有修改。按[技术方案 Q82](../../current/architecture.md)，用 `xcrun simctl list devices available` 选定一台本地 iPhone 模拟器。整份计划复用该 `SIM_ID`，在仓库根目录的 Bash 会话设置变量后定义：

```bash
xc=(-project apps/ios/CalorieNote.xcodeproj -scheme CalorieNote
    -destination "platform=iOS Simulator,id=${SIM_ID:?请先选定一台本地 iPhone 模拟器}")
check() {
  local suite
  local -a filters=()
  (( $# > 0 )) || return 2
  for suite in "$@"; do
    case "$suite" in
      T/?*) filters+=("-only-testing:CalorieNoteTests/${suite#T/}") ;;
      U/?*) filters+=("-only-testing:CalorieNoteUITests/${suite#U/}") ;;
      *) return 2 ;;
    esac
  done
  xcodebuild "${xc[@]}" -configuration Testing -parallel-testing-enabled NO "${filters[@]}" test
}
```

单元和集成用 `TestDatabase`，界面用 `TestApp.launch(id:)` 的独立 UUID，重启验证才复用。界面测试的今天固定为 `2026-12-18`；历史规则用隔离库构造，不改系统时钟。子任务只跑相关用例，重叠选测可合并。检查实际执行项，零用例、跳过、编译失败或模拟器故障均不能算通过。异步刷新按日期、笔数或元素状态有界等待。视觉要求用同机截图核对，不能只看辅助功能标签。

## HF01 · 全天合计、分界与跨级提醒｜Q2–Q8、Q16

**文件：** `A/Calories/{CalorieEngine,DaySummary}.swift`；核对 `A/Daily/{DaySettings,DayRepository}.swift`、`A/Food/FoodEntryNotices.swift`；`T/{CalorieEngineTests,DayRepositoryTests,DaySettingsTests,FoodEntryNoticesTests}.swift`。

- [x] 在 `CalorieEngine.evaluate` 按**有效饮食笔数**区分 `[]` 与 `[nil]`，不能用 `compactMap` 后是否为空判断。无记录时 `known`、`balance`、`level` 都为 `nil`；有记录时逐笔以 `Decimal(kcal ?? 0)` 累加得到 `K`，有 `T` 就计算 `T − K`，不再用未填笔数屏蔽差额。`unknown` 若保留只描述原始输入，不控制分级、提示或统计。
- [x] `Level.title` 统一为绿「减脂范围」、黄「平稳体重」、红「热量超标」。沿用 `CalorieThresholds` 的 `K ≤ T`、`T < K < T + D`、`K ≥ T + D`，不按人群或百分比分档。补测非 600 差值、两笔 `Int64.max`、阈值相加超出 `Int64`，不先转浮点。
- [x] 复核 `DayDetail.facts`、`version(on:)` 和 `changeGoal`：归属日单日覆盖优先，差值取该日生效版本；关闭目标不回找旧目标，重新保存沿用已有差值，确实没有才用 600。今天改目标不改变过去的判断标准，历史按新名称展示，不给仅有旧覆盖的日期补差值。
- [x] 更新 `knownVersusZero`、`bandsAndBalance`、`gradeNotice`。把旧的 `rise(nil, 2800)` 拆成无前笔 `[]` 和前笔留空 `[nil]`：前者没有原等级，后者有目标和差值时已在绿档。仍仅今天新增且从已有等级升档时将新名称附在本笔成功提示；同级、降级、补记、未来均不提醒。覆盖绿直达红、普通回首页和连续逐笔提示。
- [x] 定向：`check T/CalorieEngineTests T/DayRepositoryTests T/DaySettingsTests T/FoodEntryModelTests`。`risesAndHomeHandoff` 位于 `FoodEntryNoticesTests.swift`，实际属于 `FoodEntryModelTests`。

## HF02 · 单日、月历、周均与旧账本一致｜Q4–Q8、Q15–Q16

**文件：** 核对 `A/Daily/{DayRepository,CalendarQuery,CalendarGrid}.swift`、`A/Statistics/WeeklySeries.swift`；`T/{CalendarTests,WeeklyQueryTests,WeeklySeriesTests,BackupTests,DailyReviewTests,RestoreTests}.swift`。优先复用现有查询和样本，不改备份协议。

- [x] 对同一虚构账本逐日比较 `load` 和 `summaries`。区间查询保留热量为 `NULL` 的饮食、排除软删除。补填或更正后原日合计更新；移走或删除最后一笔后原日恢复空白，移入日按自己的 `T` 和 `D` 重算。只读空日不新增饮食或每日详情，不扩大备份范围。
- [x] 在独立集成测试中，12 月 7–13 日依次放 `[]`、`[nil]`、`[0]`、`[800, nil]`、`[1200]`、已排除的 `[1800]`、`[600]`。传入 `today = 2026-12-13`（周日），本月和本周均计入 **2 天，日均 1000 kcal**；传入次日重算原周，计入 **3 天，日均 2600 ÷ 3 kcal**。继续用 `includes` 和 `average`，不改未来日、邻月、无样本或体重独立分母的规则。
- [x] 更新 `RestoreTests.notionFixtureRestores` 的 `verifyIndependentEdits`：把一笔热量清空后合计为 0、有规则时为绿，隔天仍不计入日均；仅称重的日期仍无等级。用 `backupRoundTrip`、`oldFileToDailyLog` 核对混合记录恢复后的差额、历史覆盖和回退。备份中 `null` 与 `0` 仍可区分，不能把展示零值写回原数据。
- [x] 定向：`check T/CalendarTests T/WeeklyQueryTests T/WeeklySeriesTests T/BackupTests T/DailyReviewTests T/RestoreTests`。

## HF03 · 首页零读数、差额和明细｜Q4、Q15–Q16

**文件：** `A/Daily/{HomeDial,CalorieSummaryView,LedgerView}.swift`；`T/HomeDialTests.swift`、`U/{HomeStyleTests,LedgerTests}.swift`。

- [x] 在首页读数层对**已加载的空日**补 `K = 0`，有目标时剩余为 `T`。不伪造 `FoodEntry`，不改传给月历、统计或 `rise` 的日结果，不把加载中、读取失败当空日。调整 `HomeDial` 的可失败初始化和视图分支，让零读数在有无目标时都能画所选空轨道，`base = excess = 0`，不除以零。
- [x] 圆环、半弧、大字展开和无目标布局统一写「已摄入」和 `kcal`。移除「已知热量」、缺项笔数、未计入提示及对应朗读。保留 `day.known`、`day.balance`；有等级时差额数字和单位着色，辅助功能读出新名称。无目标保留「未设热量目标」，有正摄入也不虚构进度、差额或等级。
- [x] `LedgerRows.row` 将留空和明确 0 都显示为 `0`，朗读为 `0 kcal`，都不画底纹。空白日提示仍只由 `entries.isEmpty` 决定。点留空行编辑时输入框仍为空，明确 0 仍是 0；补填后只更新原 ID。保留明细笔数、选日、滚动位置及底部「记饮食」。
- [x] 迁移 `partialProgressUsesKnownCaloriesWithoutBalance`、`missingAndZero`、`verifyBoth`、`checkExample`、`assertEmptyDay` 和只填名称用例。覆盖上表及取消目标、无差值、无目标正摄入。空日和新增零值后总数相同，必须另等明细出现或消失，不能只等 `day.known == 0`。
- [x] 定向：`check T/HomeDialTests U/HomeStyleTests/testGoalAndMissingCalories U/HomeStyleTests/testPreviewIsOnlyAnExample U/LedgerTests/testPartialThenZero U/LedgerTests/testMoveCancelAndDelete U/LedgerTests/testNameOnlyShowsZeroButEditsAsBlank`。

## HF04 · 圆环布局、半弧刻度与进度末端｜Q12–Q15

**文件：** `A/Daily/{HomeDial,HomeDialView,CalorieSummaryView,HomeStylePickerView}.swift`；`T/HomeDialTests.swift`、`U/HomeStyleTests.swift`。对照[改动前实测](2026-12-24-ios-home-stats-home.png)，不把旧图当成新定稿。

- [x] 圆环内仍为摄入，右侧仍为差额。收紧两个等宽撑满容器造成的空隙，整组居中，右侧标签和「数字 + 单位」水平居中对齐。半弧有差额时中心突出差额、下方为摄入。继续支持长数字和大字号展开，不增加目标行、百分比或等级徽章。
- [x] 半弧从 `0...32` 改为等分 16 段，含两端共 **17 根**。索引 `0、4、8、12、16` 为长刻度，其余 12 根为短刻度。零进度也保留轨道和刻度，不画蓝点。
- [x] 保留以 `max(K,T)` 为全程的蓝段和超出段。两款表盘都只在 `0 < K < T` 时画圆形末端，不把整条轨道或两段一律改成双圆头。刚好满时为完整蓝线，超出时蓝色与超出色共用同一平切边界，不留缝、不叠圆点。检查极短、接近满和刚超出的弧段。
- [x] 固定示例仍为摄入 1560、剩余 640，两张 `style.ring`、`style.arc` 预览共用真实表盘组件和新朗读。切换后真实选日、体重卡片和首行位置不变；隐藏的另一种布局不重复朗读。
- [x] 定向：`check T/HomeDialTests U/HomeStyleTests/testBothStyles U/HomeStyleTests/testFiveMealsAndLargeText U/HomeStyleTests/testLargeReadingsDoNotOverflow U/HomeStyleTests/testStyleChoiceAndPersistence`。用比例与刻度断言配合两款表盘的零、未满、刚满、黄档及红档截图。

## HF05 · 单笔占比和 B1 笔触｜Q9–Q11

**文件：** `A/Daily/{MealShare,MealMarkerView,LedgerView}.swift`；`T/MealShareTests.swift`、`U/LedgerTests.swift`。

- [x] `p = 本笔热量 ÷ snapshot.summary.target`，宽度为 `行宽 × min(p, 1)`。用 `Decimal` 交叉相乘，在裁剪宽度前严格比较：`0 < p ≤ 40%` 雾蓝，`40% < p ≤ 60%` 杏橙，`p > 60%` 珊瑚红。降低饱和度，不复用全天等级色。无目标、留空或 0 不画，超过 100% 最多一行。
- [x] 保留 [B1 网点荧光笔](../../../design-demos/meal-fills/markers.png)的不规则边缘和由大变小的网点。仅在笔触右端的一小段内让底色和网点一起渐隐，左端保持清晰，短笔触相应缩短渐隐段。不遮罩文字、不延伸宽度、不改变行高或整行点击范围。
- [x] 更新 `strictThresholds`、`exactThresholdsAtLargeValues`，覆盖边界及加 1、极大值和其他餐不影响本笔。`testMealShareWhenGoalChanges` 可用目标 2200、五笔 `150/880/881/1320/1321`，合计 4552、超出 2352；改目标至 1200 后超出 3352，最后两笔宽度封顶。另核对改值、移日和取消目标。
- [x] 定向：`check T/MealShareTests U/LedgerTests/testMealShareWhenGoalChanges`。截图核对三色、短笔触和满行渐隐，以及长名称或大字堆叠时的文字可读性。

## HF06 · 体重与睡眠共用文字基线｜Q17

**文件：** `A/Daily/DailyMetricsView.swift`，复用 `A/Weight/WeightComparisonView.swift`；`U/{DailyMetricsTests,WeightTests,LedgerTests}.swift`。

- [x] 常规字号下让两侧按钮内的标签、体重数值、kg、差值及睡眠值共用第一文字基线，再把整行在浅色卡片内垂直居中。不能只对齐两个按钮的外框。保留原差值、箭头和持平样式，略加深睡眠值而非整个右侧。
- [x] 只在左右并排时加垂直居中的短竖线，不拦截点击、不加入朗读。保留 `weight.open` 与 `sleep.open` 独立热区。关睡眠时去掉入口、竖线和占位，点最右侧也可编辑体重；重开仍显示原值。保留 `ViewThatFits` 对长读数和辅助字号的回退，不强挤成一行。
- [x] 定向：`check U/DailyMetricsTests U/WeightTests U/LedgerTests/testSeparateHomeAndEntryActions`。两款表盘下实点左右入口，核对无记录、无上周基准、升降与持平、隐藏后重启。用截图检查字形基线与竖线，元素坐标只验证热区高度、位置和不重叠。

## HF07 · 普通月历和周月历共用三色图例｜Q2–Q5、Q8、Q18

**文件：** `A/Daily/CalorieCalendarView.swift`；`U/{CalendarTests,StatisticsTests,DaySettingsTests}.swift`。

- [x] 在共用的 `MonthContent` 只保留绿「减脂范围」、黄「平稳体重」、红「热量超标」，使用 `Level.title` 和 `ink`，不再硬编码旧名称。去掉底部「有备注」和星号说明，不按有无备注、未填项或目标补回。
- [x] `CalendarCell` 移除数字后的 `*` 和「有未填热量」朗读。按 HF02 的实际日结果显示 `—`、0 或合计与等级；保留格内备注图标和「有备注」朗读、选中态、今天及所选周标记。不能把移除图例误做成删除日期格信息。
- [x] 首页和编辑页打开的普通月历保留 `month.mean`、`month.count`；从统计打开的周月历保留 `stats.mean`、`stats.weight`、跨月高亮和选日回首页。覆盖空白、仅备注、仅名称、混合记录、有目标和无目标。用截图核对两种底部，区分图例文字与日期按钮的辅助功能标签。
- [x] 定向：`check U/CalendarTests U/DaySettingsTests U/StatisticsTests/testSingleMetricWeeksAndCrossMonthReturn U/StatisticsTests/testCorrectionFromWeekAndExclusionChangesOnlyCalories`，另跑本项新增的图例用例。

## HF08 · 录入回首页与跨页面验收｜Q1–Q18

**文件：** `U/{ContinuousEntryTests,EntrySaveTests,TemplateTests,LedgerTests,HomeStyleTests}.swift`、新增 `U/HomeFeedbackTests.swift`；对照 `T/{ReuseQueryTests,TemplateTests,FoodDraftTests}.swift`。

- [x] 迁移 `testDiscardSecondLayer`、`testNumericName`、`testScrollHistory` 和 `testPromoteScrolledHistoryKeepsNeighborAndCount`。不再等「1 / 12 / 17 笔热量未填」，改查实际明细笔数与摄入 0；名称 `500` 仍是名称，不能误算成 500 kcal。保留原键盘、历史位置与逐笔保存断言。
- [x] `testFavoriteFromEditorAndUnorderedSearch` 中，取消编辑后首页该行读 0，但原历史候选仍为「未填」，加入的模板仍为 240。保留候选中未填与显式 0 的区分、预填草稿和失败提示中的规格辨认，不全局替换「未填」或「—」。
- [x] 同一隔离库走通「空日设目标 2200 → 只记名称 → 加 800 → 补填或改日 → 从月历回看 → 移走或删除最后一笔」。核对两款表盘、明细、月历和重启后数据。今天的正摄入不计入日均，移到未排除的昨天才计入，移空后再退出统计样本。检查「达标 / 轻微偏航 / 特殊场景」未残留在提示、预览、图例及朗读中；同步更新 `HomeStyleTests`、`DaySettingsTests`，确保首页也没有可见的新等级徽章。
- [x] 定向：`check U/HomeFeedbackTests U/ContinuousEntryTests/testDiscardSecondLayer U/ContinuousEntryTests/testNumericName U/ContinuousEntryTests/testScrollHistory U/EntrySaveTests/testPromoteScrolledHistoryKeepsNeighborAndCount U/TemplateTests/testFavoriteFromEditorAndUnorderedSearch`。补跑 `check T/ReuseQueryTests T/TemplateTests T/FoodDraftTests U/LedgerTests/testCreateAndRelaunch U/LedgerTests/testDuplicateEditsAndMoveRemainIndependent U/LedgerTests/testReturnToScrolledDay` 及新增联验。汇总 HF01–07 的测试与截图证据，不重复已覆盖且未受影响的检查。

## HF09 · 一次统一回归与交付记录

- [x] HF01–08 完成后，按 Q82 在原 `SIM_ID` 串行跑**一次**全部单元、集成及界面测试。以下首条只用于最终回归，不能在各子任务重复执行。

```bash
xcodebuild "${xc[@]}" -configuration Testing -parallel-testing-enabled NO test
xcodebuild "${xc[@]}" -configuration Debug build
swiftlint lint --strict --quiet apps/ios/CalorieNote apps/ios/CalorieNoteTests apps/ios/CalorieNoteUITests
git diff --check
```

- [x] 记录实际基线、Xcode、机型与系统、`.xcresult`、单元/集成和界面结果、失败、跳过、运行时警告、Debug 构建、静态检查及关键截图。定向次数不累加，不沿用上批总数。失败或受阻时写明原因、影响和未验证项，不把局部复验记成全量通过。
- [x] 验收后先同步[产品需求](../../current/requirements.md)中的明细、分级、差额、零值、历史和统计示例，[数据模型](../../current/data-model.md)中的按日派生规则，以及[技术方案](../../current/architecture.md)中的实现和验证边界。保留原始 `NULL` 语义，替换过时说明而非追加矛盾条款；`current/` 每份不超过 300 行。
- [x] 变更结束后更新[文档入口](../../README.md)，再将规格、计划和实测材料按项目约定归档。核对原反馈第 5–8 项已在第一批结束、其余五项本批均已关闭后再归档原反馈，同步修正[第一批规格](2026-12-26-ios-food-entry-spec.md)等引用。检查未跟踪文件及差异，不带入真实数据或构建产物。用户另行授权验收与审查通过后在原分支做一次本地提交，不推送、安装或发布。

## 实施与验收记录（2026-12-26）

**环境：** `feat/ios-batch-3`，基线 `3f4fa67`，Xcode 27.3（27C47），单台 iPhone 17（iOS 26.5，23F77）模拟器，使用 `Testing` 隔离账本。未操作真机、日常账本、真实备份或 Notion，未验证 iOS 17 运行时或实际 VoiceOver 朗读。SQLite v5、备份及安全副本 v3 不变。

**定向验证：** `rules.xcresult` 的 15 个单元与集成套件共 87 项通过。`correctionsAndMovesMatchDailyResults` 验证单日和月历对移日、软删除及空值的处理一致；`weekAndMonthSharePositivePastDays` 核对周、月分母及跨日重算；`ordinaryRiseAfterNameOnly` 区分首笔无原等级和前笔留空后升档。虚构旧文件的导入、编辑、重开及回退均按归属日重算。

**界面选测与修正：** `home.xcresult` 中两项指标卡片用例的测试进程被终止；另一工作区同时使用同一模拟器，重启后出现旧版用例和截图，未采信受影响的结果。待设备空闲后在原机复验受影响项并联验 HF08，`feedback.xcresult` 通过 34/35。`testPartialThenZero` 的下标查询把差额的辅助功能值误判为可见徽章；改为按 `label` 匹配，保留朗读值断言，`partial.xcresult` 单项通过。`HomeFeedbackTests.testMoveOnlyPositiveMealAndReopen` 验证 800 kcal 移至昨天后才计入月均，重启并删除后退出样本，今天仍有一笔只填名称的记录。

**独立审查与截图：** 只读审查涵盖实际差异及新增文件。统一体重行的字体度量、预览与首页的读数来源，修正极短进度的圆头被裁掉的问题。非零进度不足一个端帽时保留半圆，零摄入只画轨道。已核对两款表盘 0、1、10、40、1560、2199、2200、2201、2799、2800 kcal，以及大字号、长读数、底纹渐隐、文字基线、睡眠开关和两类月历。定向复验及独立复审通过。页首三张拼图均来自最终全量测试的虚构数据。

**统一回归：** 原机串行执行一次，`final.xcresult` 为 Passed。按测试项计，单元与集成 156 项、界面 66 项，**222/222 通过，0 失败、0 跳过、0 运行时警告**，不叠加参数组合或定向测试。Debug 构建、SwiftLint 0.65.1 严格检查和差异检查通过。日志有模拟器辅助功能库重复类、调试器版本查询及未使用 AppIntents 的元数据跳过提示。独立文件的 SourceKit 探测无法解析部分工程类型及 XCTest，编译结论以 Xcode 工程构建和实际测试为准。
