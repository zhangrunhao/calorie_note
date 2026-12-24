# Calorie Note｜iOS 首页与热量统计实施计划

**状态：2026-12-24，HS01–HS10 已实施并通过模拟器验收。** iOS 开发前基线 `4ff71a5`。统一回归 191 项通过，未安装到真机。实测截图：[两款首页与体重试算](2026-12-24-ios-home-stats-home.png) · [年图、短页和跨年周月历](2026-12-24-ios-home-stats-weeks.png)。

**目标：** 用两款精简表盘和一张单行轻卡片呈现当天读数；体重可对照上周均值实时试算，睡眠可隐藏。统计默认最近 8 周，年图一次画全最多 52 周，能定位到具体一周并经月历回到当天。

**依据：** [设计规格 §2–7](2026-12-24-ios-home-stats-spec.md) · [产品需求](../../current/requirements.md) · [技术方案与 Q82](../../current/architecture.md) · [数据模型](../../current/data-model.md)。视觉以[单行轻卡片](../../../design-demos/home-compact/ab.png)、[两档超出](../../../design-demos/home-compact/ab-over.png)、[选周步骤](../../../design-demos/home-compact/week-selection.png)和[横屏年图](../../../design-demos/home-compact/week-wide.png)为准。只取[交互原型](../../../design-demos/home-compact/index.html)单屏内已确认的行为，不移植对比工具、示例账本或 A/B/C 选择器。

## 实施顺序与依赖

| 任务 | 交付物 | 前置与交接 |
| --- | --- | --- |
| HS01 → HS02 | 两款表盘、固定示意、点选即用 | 先统一真实和示例的读数表达，再改样式面板及共用测试助手。 |
| HS03 → HS04 | 上周均值、差值和编辑试算 | 从所选日快照提供基准，编辑时只用快照和草稿。 |
| HS05 | 单行轻卡片与本机睡眠开关 | 接 HS02 的设置页、HS03 的计算结果、HS04 的编辑入口。 |
| HS06 → HS07 → HS08 | 周范围、按页查询与状态、图表和月历 | HS03 先统一体重算法。HS06 先验算窗口，HS07 同步切换调用方，HS08 完成手势；三项合并验收，不单独交付中间界面。 |
| HS09 → HS10 | 跨功能验证、一次统一回归与交付记录 | HS01–08 全部就绪后执行。 |

建议按编号推进。HS01–02 与 HS03–04 可独立准备；共享的 `LedgerView`、`OtherSettingsView`、周序列和界面测试助手按依赖串行合入。每项在相关验证通过后再勾选，失败或受阻记录原因和未验范围。

**工程约束：** `A/`、`T/`、`U/` 分别指 `apps/ios/` 下的 [CalorieNote](../../../apps/ios/CalorieNote/App/CalorieNoteApp.swift)、[CalorieNoteTests](../../../apps/ios/CalorieNoteTests/TestDatabase.swift)、[CalorieNoteUITests](../../../apps/ios/CalorieNoteUITests/TestApp.swift) 目录。沿用 Swift 6、iOS 17+、SwiftUI / Observation、Swift Charts、GRDB，不加依赖。[工程](../../../apps/ios/CalorieNote.xcodeproj/project.pbxproj)同步源码目录，单测排除 `CalorieNoteApp.swift` 和 `*View.swift`；可单测的纯逻辑另放非视图文件。下文新增文件、标识与内部类型名为建议。

**不改：** SQLite v5、账本偏好表、完整备份与安全副本 v3、旧文件兼容、热量规则、饮食录入、B1 底纹和统计排除口径。不读写真机、日常账本、真实备份或 Notion，不做迁入或发布。提交与推送不属于开发验收，须另获授权。

## 共用验证方法

获准开发后先核对 `git status --short --branch`、`git rev-parse --short HEAD` 及上面的规格和定稿图，保留工作区既有改动。用 `xcrun simctl list devices available` 选定一台可用的本地 iPhone 模拟器，整份计划复用同一个 `SIM_ID`。在仓库根目录的 Bash 会话中定义：

```bash
xc=(-project apps/ios/CalorieNote.xcodeproj -scheme CalorieNote
    -destination "platform=iOS Simulator,id=${SIM_ID:?请先指定单台模拟器}")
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

- 每项先补可执行的行为断言，再改实现并定向复验。相邻任务的重叠套件可合并，改了共享助手要覆盖调用方。不把编译失败、模拟器故障、零用例或跳过当作通过。查看实际执行的套件、失败、跳过、运行时警告和测试结果。
- 单元与集成用 `TestDatabase` 隔离；界面用 `TestApp.launch(id:)`，每例新 UUID，验证重启时复用。`Testing` 固定今天为 **2026-12-18**，与原型日期不同。跨午夜、跨周、时区变化用显式 `Day` 和 `refreshToday`，不改系统时钟。
- 异步测试按元素、日期或请求状态有限等待；旋转后等布局稳定再取坐标，退出恢复竖屏。颜色、对齐和遮挡结合截图检查，不能只凭辅助功能字符串判断视觉结果。

## HS01 · 精简表盘，保留计算与可读性｜规格 §2

**文件：** `A/Daily/{CalorieSummaryView,HomeDialView,HomeDial}.swift`；`T/{HomeDialTests,CalorieEngineTests}.swift`、`U/{HomeStyleTests,DaySettingsTests,LedgerTests}.swift`。

- [x] 先覆盖目标 2,200、差值 600 时的 1,560 / 2,200 / 2,201 / 2,799 / 2,800，另测空白、全未填、0、部分未填、无目标、旧目标无差值和超长数字。复用 `DaySummary` 的 `known / unknown / balance / level` 与 `HomeDial`，不在视图重算分级。
- [x] 同步处理圆环、半弧、宽度不足的展开布局和无图布局。移除目标数值、可见等级文字和符号，不留占位。保留「未设热量目标」、缺项提示和「剩余 0 kcal」。有差额时给差额数字和单位着色；部分未填时改为给已知合计着色。无适用等级时不套默认黄。保留进度与超出弧段。
- [x] 保留 `day.known`、`day.balance` 的含义，状态由辅助功能读出，不创建隐藏的旧标签来通过测试。把旧 `day.limit` 数值断言改为检查首页不出现目标、`day.target` / `goal.open` 仍正确。保留月历分级、跨级提醒、长列表、明细底纹及切换前后体重和首行位置断言。
- [x] 定向：`check T/HomeDialTests T/CalorieEngineTests T/MealShareTests U/HomeStyleTests U/DaySettingsTests U/LedgerTests`。对照两张表盘图检查常规字号和大字号。

## HS02 · 样式面板固定示意、点选即用｜规格 §4

**文件：** `A/Daily/{OtherSettingsView,HomeStylePickerView,LedgerView,HomeDial}.swift`；`T/HomeStyleTests.swift`、`U/{TestApp,HomeStyleTests,DaySettingsTests}.swift`。

- [x] 移除设置页的独立日期与预览区。保留 `goal.open` 读取今天的目标；`style.open` 整行打开面板，行尾显示已保存的样式名和箭头。
- [x] 两张预览复用 HS01 和同一份固定虚构日结果，不能按所选日切换示例与真实数据。保留 `style.ring`、`style.arc` 及选中状态；移除说明、示例声明、草稿、保存按钮和依赖原保存流程的提示。点选立即写入原 `HomeStyle` 绑定并关闭面板；未选直接关或下滑不写入。
- [x] 同步修改 `TestApp.selectStyle`，不再等待点选后的草稿或点击 `style.save`。对空白、已填全、超出、无目标分别比较两张卡片，验证离开设置后仍为所选日真实数据、同一浏览位置。覆盖默认圆环、未知值回退、重启、不同测试 UUID 隔离。
- [x] 定向：`check T/HomeStyleTests U/HomeStyleTests U/DaySettingsTests`。检查旧 `preview.*`、`style.example`、`style.save` 不再是可访问入口。

## HS03 · 同一快照读取上周均值，共享差值计算｜规格 §3.2–3.3、§5.3

**文件：** `A/Daily/DayRepository.swift`、`A/Statistics/{Periods,WeeklySeries}.swift`、`A/Weight/{WeightEntry,WeightRepository}.swift`；新增 `A/Weight/WeightComparison.swift`、`T/WeightComparisonTests.swift`，扩展 `T/{DayRepositoryTests,WeeklySeriesTests}.swift`。

- [x] 从 `WeeklySeries` 提取共用的有效称重求均值逻辑。用 `Decimal` 累加克数再除以样本天数和 1,000，保留精度及样本数。无样本为 `nil`，不受饮食、排除或热量统计日期条件影响。
- [x] 在 `DayRepository.load(day,today:)` 原有 `queue.read` 内，以 **day** 所在周周一 `M` 取 `M−7 … M−1`，用 `WeightRepository.entries(in:db:)` 读取。将可空基准放入 `DaySnapshot`；不把上周记录混入 `snapshot.weights`，不嵌套异步读库，不调用整段周图查询。读取失败走原错误链，不装成无称重。
- [x] 首页与编辑器共用「不可比较 / 持平 / 增 / 减」结果。先用未舍入均值求差，再按最多两位小数显示绝对值；显示为零时归持平。覆盖只有一天、上周空、选日空、跨年、被排除的称重日、删除行和均值有多余小数的情况。
- [x] 定向：`check T/WeightComparisonTests T/DayRepositoryTests T/WeeklySeriesTests T/WeightTests T/LedgerSessionTests`。同时断言同一周的首页基准与周序列均值一致，更正后下一周重读得到新值。

## HS04 · 在体重面板实时试算｜规格 §3.3

**文件：** `A/Weight/{WeightEditModel,WeightFormView,WeightComparisonView}.swift`、`A/Daily/LedgerView.swift`；`T/WeightEditModelTests.swift`、`U/WeightTests.swift`。

- [x] 打开时从同一快照取锁定日期、原笔和上周均值。用 `WeightEntry.parseGrams` 解析当前草稿，合法即更新比较结果，不逐键查询或写库。无上周均值不显示比较区；清空、输入未完成或无效时不残留上次差值。
- [x] 仅面板写「上周均值 … kg」。沿用 `weight.form`、`weight.kg`、`weight.save`、`weight.cancel`。提交仍经 `LedgerWrites` 和原值复核，成功后通知会话；冲突重读锁定日时一并刷新基准，丢弃过期结果。保留取消、失败及提交后仅重读的边界。
- [x] 定向：`check T/WeightEditModelTests T/WeightTests T/LedgerSessionTests U/WeightTests`。用 63.55、63.65 构造上周，试输 63.25 / 63.95 / 63.60，分别检查下降、上升、持平；验证取消不写、保存只改原日一笔、跨午夜不换日。日期可见性只在面板内断言。

## HS05 · 单行轻卡片与本机睡眠开关｜规格 §3–4

**文件：** `A/Daily/{DailyMetricsView,LedgerView,OtherSettingsView,HomeDial}.swift`，复用 `SleepPickerView.swift`；`T/HomeStyleTests.swift`、`U/{DailyMetricsTests,WeightTests,LedgerTests,HomeStyleTests}.swift`。

- [x] 将原样式键提取到 `HomePreference`，为睡眠显示增加独立本机键 `home.showSleep`，`Testing` 以相同 UUID 隔离。`LedgerView` 持有偏好，向设置页传绑定、向指标行传显示值。开关位于样式行之后，缺省开、切换即生效；不调用 `DayRepository.apply`、不触发账本写入或清除记录。
- [x] A 的单行文字配 B 的浅色圆角底。左侧体重和差值，右侧弱化睡眠。增加红 `↑`、减少绿 `↓`，差值和单位同色，持平灰 `—`，无基准不占位。无体重仍可点「点击记录」。不加色点、图标、外框、阴影或首页基准说明。
- [x] 保留 `weight.open`、`sleep.open` 两个独立热区，隐藏时移除整块睡眠入口，体重扩展到整行。重开仍能查看、选择五档及清除原醒来日的记录。用单行对齐、点击范围和大字号不截断替代旧的固定 60 点高度断言。
- [x] 定向：`check T/HomeStyleTests T/DaySettingsTests U/DailyMetricsTests U/WeightTests U/LedgerTests U/HomeStyleTests`。覆盖开关与样式互不影响、重启与隔离、两种表盘、窄宽约束、动态字号和长读数。

## HS06 · 先确定两种窗口的日期边界｜规格 §5.1

**文件：** `A/Statistics/Periods.swift`、`T/PeriodTests.swift`，复用 `A/Shared/Day.swift`。本项先写可独立验证的范围计算；HS07 再一起替换现有 `.all` 和固定补足 8 周的调用路径。

- [x] 使用 `Day` 按日历日加减。`C` 是本地今天所在周的周一，`F` 是最早记录所在周的周一，空库或只有未来周记录时取 `C`。下列起点、终点均指周一，实际查询上界为终点再加 6 天。
- [x] **最近 8 周**：最新起点 `L = max(F, C−7周)`。无锚点时取 `L`；有锚点时将请求起点限制在 `[F, L]`，终点取 `min(起点+7周, C)`。逐周箭头和左右滑动都走同一限制。回到最新时继续跟随本周。
- [x] **最近一年**：以从新到旧的页号 `p` 表示位置，首页 `p=0`。终点 `E = C−52p周`，起点 `S = max(F, E−51周)`。仅 `S > F` 时可向前翻，`p > 0` 时可向后翻。最早一页截短，不从截短后的起点反推下一页。历史缩短时将失效页号收回到有效范围。
- [x] 定向：`check T/PeriodTests`。覆盖 1、7、8、9、20、51、52、53、104、105 周、跨年及首末边界。对年图逐页核对相邻页无重叠、无漏周、来回可逆；8 周图有意允许相邻窗口重叠。

## HS07 · 按窗口查数，切换统计模型与翻页入口｜规格 §5.1、§5.3

**文件：** `A/Statistics/{Periods,WeeklyQuery,WeeklySeries,StatisticsModel,StatisticsView}.swift`、`A/Daily/CalorieCalendarView.swift`；`T/{PeriodTests,WeeklyQueryTests,WeeklySeriesTests,StatisticsModelTests,DailyReviewTests,DaySettingsTests}.swift`。

- [x] 将 `WeeklyScope.all` 换为年范围，统一迁移生产和测试调用。保留同一读快照内从有效饮食、有效体重、已存每日详情取最早归属日的查询。先定范围再聚合，不先读全历史；保留 26 周分批和相邻批的 `weightSegment`，每次最多返回 52 行。
- [x] `Query` 纳入当前范围及相应锚点或页号、`today`、`revision`。切换范围回到该档最新窗口。保留请求序号、取消与失效检查，覆盖 A→B→A、旧失败迟到、跨日、恢复后历史缩短及重试。改变选中周不改变查询键。
- [x] 删除 10 周截取、`position / lastPosition / seek` 和全历史滑块。`visible` 如保留只返回当页完整行，兼顾 `CalorieCalendarView.SelectedWeek` 对当前周行的读取。同步改范围按钮、起止日期、前后箭头、禁用边界和统计页的手势分流，年图不得触发平移。空页仍能翻往有记录的页。
- [x] 改写 `shortHistoryStillShowsEightWeeks`、`allBrowsesWholeWeeksWithFixedAxes` 和一次返回 800 多周的旧预期，保留长历史、批次 26/27 边界、首条移日/删除、导入、回退及两种均值独立的覆盖。`DailyReviewTests`、`DaySettingsTests` 的 `.all` 调用也须迁移。
- [x] 定向：`check T/PeriodTests T/WeeklyQueryTests T/WeeklySeriesTests T/StatisticsModelTests T/DailyReviewTests T/DaySettingsTests`。确认空周占位、缺项不补零、整页无样本与加载失败可区分。统计界面用例随 HS08 完成切换。

## HS08 · 组合图密度、年图选周与月历回跳｜规格 §5.1–5.3

**文件：** `A/Statistics/{CalorieChartView,StatisticsView,StatisticsModel}.swift`、`A/Daily/CalorieCalendarView.swift`；新增 `A/Statistics/WeekChartLayout.swift`、`T/WeekChartLayoutTests.swift`；`T/StatisticsModelTests.swift`、`U/StatisticsTests.swift`。

- [x] 横轴按当页实际周数等距排布，保留两条独立纵轴。单周居中并限制柱宽；密集时减少横轴标签和常驻圆点，不合并周、不省略孤立体重点、不跨空周连线。图形、选中线、点击和拖动共用实际绘图区，不把轴标签宽度算入命中区。
- [x] 最近 8 周保留点周直开月历和横滑移窗，滑动不误开。年图点击或拖动只更新选中周和竖线，按横坐标吸附到最近周中心，首尾夹紧，包含空周。用周一 `Day` 标识选择，不缓存过期 `WeeklyRow`；换页失效时回到页内有效周，旋转与松手不重置选择。
- [x] 年图横竖屏均保留可点的 `stats.summary`，显示起止日期、两项均值及各自天数。复用 `spokenLabel` 等数据提供无需精确拖动的辅助功能选择方式。将图上选周、打开月历的周和最终选日分开；点摘要才开年图周月历，保留 `weekSummary` 跨日重读。只关面板不改首页；点日后经 `onDismiss` 选日并退出统计。
- [x] 迁移 `stats.all`、`stats.history`、`stats.visible` 及依赖旧窗口的断言；保留 `stats.recent`、`stats.range`、8 周 `stats.point.*`、日历和返回路径的有效覆盖。验证年图拖动不改范围、不弹面板、不重查数据；摘要与选中线一致，关闭再开、跨月及跨年选日均正确。
- [x] 定向：`check T/WeekChartLayoutTests T/StatisticsModelTests T/CalendarTests U/StatisticsTests U/CalendarTests`。补齐左右边缘、单周、稀疏周、布局宽度改变、横竖屏旋转和手势冲突测试，保留横竖屏截图。

**可复现的翻页样本：** `Testing` 本周为 2026-12-14 至 12-20。最早记录放在 2025-12-15，共 53 周；最近一年为 2025-12-22 至 2026-12-20，前一页仅 2025-12-15 至 12-21。再在 2025-12-31 放一笔用于跨年选日。旧界面测试单用 2025-12-31 只有 51 周，不能证明翻页正确。用有记录的首尾周及少量中间样本即可，不必从 UI 逐周录入。

## HS09 · 跨模块验证：更正、恢复与回退｜规格 §3–6

**文件：** `T/{HomeStyleTests,RestoreTests,DailyReviewTests,WeeklyQueryTests}.swift`、`U/{HomeStyleTests,WeightTests,StatisticsTests}.swift`；只补跨模块缺口，不改恢复协议。

- [x] 在同一隔离账本中从周图经月历回到上周，改一笔体重。检查该周均值、下一周首页差值与面板试算同步变化；切换热量排除只影响热量。验证仅关闭周月历不会改首页日期。
- [x] 扩展 `T/HomeStyleTests.swift` 中属于 `RestoreTests` 的 `styleOutsideLedger`。两项偏好使用独立测试键，改变后 `sameLedger` 仍成立。用含不同睡眠、上周体重及首周的两份虚构账本执行导入、重开、回退；偏好不变，重读结果随账本切换。睡眠隐藏时仍能备份和恢复，重新开启读到恢复后的值。
- [x] 定向：`check T/RestoreTests T/DailyReviewTests T/WeeklyQueryTests`，另仅运行本项新增或修改的界面用例。区分仓储往返、界面检查和实际系统文件操作，没做的验证不要写成通过。

## HS10 · 统一回归与交付记录

- [x] HS01–09 完成后，先按下表核对定向证据和视觉结果，补齐缺口。按 Q82 在原模拟器串行执行一次完整单元、集成和界面测试；以下第一条是全量入口，不用于子任务。

```bash
xcodebuild "${xc[@]}" -configuration Testing -parallel-testing-enabled NO test
xcodebuild "${xc[@]}" -configuration Debug build
swiftlint lint --strict --quiet apps/ios/CalorieNote apps/ios/CalorieNoteTests apps/ios/CalorieNoteUITests
git diff --check
```

- [x] 记录实际基线、Xcode、机型与系统、测试结果和截图证据。分别列单元/集成与界面用例数、失败、跳过、运行时警告、Debug 和静态检查结果。不要累加定向次数或沿用上次 172 项。失败时标明影响和复验范围，不把部分通过写成全量通过。
- [x] 检查 `git status` 和差异，本次改动未引入真实记录、凭据、构建产物或格式迁移。更新[文档入口](../../README.md)、规格状态及 `docs/current/` 的实现与验证边界，每份不超过 300 行。先同步有效结论，再归档规格和计划，修正含[原反馈](2026-12-23-ios-home-stats-feedback.md)在内的引用。

## 验收记录（2026-12-24）

**定向验证：** 合并重叠套件，首轮 80 项单元/集成中 79 项通过，33 项界面通过。`recentDragClampsAndResumesFollowingCurrentWeek` 把 10/26 误设为仍可向后的起点；12/14 本周向前 7 周正是 10/26。改为先验证 10/19 可向后，再验证 10/26 到达边界。未修改窗口规则。

**截图与复验：** 核对两款表盘的三色、部分未填、五笔明细位置、样式面板和大字号。修正超长体重换行时单位位置、禁用箭头的颜色、年图刻度密度和空态提示遮挡，增加大字号跨年摘要及无有效样本验证。定向复验 `StatisticsModelTests`、`WeekChartLayoutTests`、`DailyMetricsTests`、`StatisticsTests` 共 16 项通过；空态改成「暂无可统计数据」后单独复验通过。横竖屏截图保留在本页开头，均为隔离账本。

**跨模块：** 界面从周月历回到上周更正体重，复核周均值、下一周首页差值与编辑试算；排除只改变热量。`RestoreTests.styleOutsideLedger` 用两份虚构账本在仓储层完成备份、导入、重开与安全副本回退，核对首周、称重基准、睡眠和两项本机偏好。系统文件面板的实际导入、导出本轮未重做。

**统一回归：** Xcode 27.3（27C47），单台 iPhone 17（iOS 26.5，23F77）模拟器。`Testing` 串行全量运行一次，`.xcresult` 为 Passed，单元/集成 141 项、界面 50 项，**共 191 项通过，零失败、零跳过、零运行时警告**。以测试项计，不叠加参数组合与定向次数。Debug 构建、SwiftLint 0.65.1 严格检查、Swift 语言服务器诊断及 `git diff --check` 通过。日志有模拟器辅助功能库重复类、调试器版本查询及未使用 AppIntents 的元数据跳过提示。

**边界：** 仅在上述模拟器验证。大字号和超长读数用于核对空间受限时的布局，未另测其他机型、iOS 17 运行时或实际 VoiceOver 朗读。未操作真机、日常账本、真实备份或 Notion，未发布。验收后用户另行授权封存、提交和推送。

## 规格 §7 验收索引

| 规格场景 | 责任任务 | 交付时应能核查的证据 |
| --- | --- | --- |
| 两款表盘，示例目标 2,200、差值 600 | HS01、HS02 | 三色边界与剩余 0；不显示目标数值或等级标识，辅助功能仍可读出状态 |
| 缺项、0 与无目标 | HS01 | 未填笔数、已知值着色、明确 0、无图与旧目标无差值 |
| 选日与试算 | HS03、HS04 | 上周均值、输入升降/持平、无效输入、取消与保存 |
| 补记与缺样本 | HS03、HS04、HS09 | 历史选日、跨年、一天或零天、补记更正影响下一周 |
| 单行与睡眠 | HS05、HS09 | 两个热区、两种字号、隐藏无占位、重启与重新开启 |
| 设置与恢复 | HS02、HS05、HS09 | 固定示意、即选即用、本机键隔离、账本导入回退 |
| 周数边界 | HS06、HS07、HS08 | 1/8/20/52/53 周窗口、首末边界、短页往返 |
| 空周与独立样本 | HS03、HS07、HS08 | 不同分母、空周断线、孤立点、今天无有效柱 |
| 导航与旋转 | HS08、HS09 | 年图定位、8 周直接点选、横竖屏、取消及选日回首页 |
