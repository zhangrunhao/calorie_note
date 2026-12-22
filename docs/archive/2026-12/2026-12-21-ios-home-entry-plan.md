# Calorie Note｜iOS 首页样式与连续录入实施与验收记录

> 2026-12-22 封存。HE01–HE07 已在同一台模拟器通过验收，未安装到真机。下文保留任务划分、验证方法与实际结果。

**Goal:** 交付图标 A、可切换的 H4/H5、体重与明细 B、独立设置页，以及能保留搜索词并按滚动手势收键盘的连续录入体验。

**Architecture:** 在现有 `NavigationStack` 上推入设置页，首页和预览共用 `LedgerSession` 的日快照及同一个只读汇总视图。饮食写入队列记住每笔的添加来源，视图独立管理焦点；样式单独保存在本机。

**Tech Stack:** iOS 17+、Swift 6、SwiftUI、Observation、SQLite + GRDB、Swift Testing、XCUIAutomation、Xcode 资源目录；不新增依赖。

**Spec:** [首页样式与连续录入设计规格](./2026-12-21-ios-home-entry-spec.md) · [交互原型](../../../prototypes/blue-home.html) · [首页与设置](../../../design-demos/home-studies/selected/phone-views.png) · [搜索与焦点](../../../design-demos/home-studies/selected/entry-flow.png)

## Global Constraints

- **2026-12-22，规划基线 `5641861`。** 按用户要求在 `main` 工作区实施。HE01–HE07 已通过模拟器验收。验收时未提交、未推送。
- 首页固定为日期与更多 → 只读热量汇总 → 体重 → 饮食明细；底部仅「＋ 记饮食」。只提供「餐盘圆环」「半弧刻度」，不显示编号或百分比。
- 共用 `CalorieEngine.evaluate(_:today:)`、`DaySummary`、`DaySnapshot.primaryWeight`。不改分级、统计、历史晨晚重、食物匹配去重、按日记账或恢复保护规则。
- 第一层约 85% 高，初开无键盘、无日期；不清洗搜索原文。每次明确点 `＋` 新增一笔，表单一次提交只写一笔，跨天沿用打开时锁定的日期。
- 仅用虚构数据、隔离库及[Q82 指定的单台本地 iPhone 模拟器](../../current/architecture.md)。不读写日常账本、真机或 Notion，不部署、不推送。

## Review Focus

1. **R1 / HE01** 写入排队期间 A → B → A、清空或部分失败：旧结果不得清掉新词、恢复旧词或把重读变成重写。
2. **R2 / HE02** 只有一条结果、已到边界或从 `＋` 上起拖：滚动意图要收键盘，不误加；轻点、程序化回顶不能误收。
3. **R3 / HE04–05** 并列最大、全零、缺项及合计超过 `Int64.max`：横线、圆弧分母正确，读数不溢出，未知不补零。
4. **R4 / HE06** 从昨天的长列表改今天默认目标，刷新失败或跨午夜：设置页不显示旧快照，不丢选日与浏览位置，不重复保存。
5. **R5 / HE07** 无差额的样例、重启、恢复与测试隔离：示意值不进入真实汇总；按已批准的存储范围保留样式，不串测试账本。

---

## 开始条件与文件分工

**用户确认（2026-12-22）：** D1 默认 H4「餐盘圆环」，新装、旧版升级无值及无效值均回退至此。D2 样式只保存在本机，不进入账本、完整备份与安全副本。未改 SQLite 结构和文件格式。

路径缩写：`I/` = `apps/ios/`，`A/` = `apps/ios/CalorieNote/`，`T/` = `apps/ios/CalorieNoteTests/`，`U/` = `apps/ios/CalorieNoteUITests/`。任务内文件均相对这些目录。依赖为 **HE01 → HE02**、**HE04 → HE05 → HE06 → HE07**，HE03 独立。默认按编号串行，避免交叉修改同一视图。

| 任务 | 主要文件及职责 |
| --- | --- |
| HE01–02 | `FoodEntryModel` 负责写入来源与筛选刷新；`FoodEntryView` 负责输入与手势。 |
| HE03 | `I/Assets.xcassets` 和 App 构建设置只负责图标 A。 |
| HE04–05 | `MealBarScale`、`HomeDial` 只计算绘图比例；原有体重行、明细、汇总负责展示。 |
| HE06–07 | `OtherSettingsView` 管理页面和目标面板；`HomeStylePickerView` 只维护选择草稿，保存值由首页持有。 |

[工程](../../../apps/ios/CalorieNote.xcodeproj/project.pbxproj)把 `A/` 同时同步给 App 和单测，单测排除 `*View.swift`、`CalorieNoteApp.swift`、`FoodForm.swift`、`DayBar.swift`。纯逻辑放不带 `View` 后缀的 Swift 文件；视图文件名以 `View.swift` 结尾。单测不额外 `@testable import`。

## 阶段验收

使用 Xcode 27.3、同一台 iPhone 17（iOS 26.5）模拟器、`Testing` 配置和隔离的虚构账本。下表按测试项计数，不重复累计参数化用例。

| 任务 | 定向通过 | 完整回归（单元/集成 + 界面） | 关键结果 |
| --- | ---: | ---: | --- |
| HE01 · 2026-12-21 | 22 | 98 + 30 | 旧版首次复用清词；修复后含空格的原词保留，三笔合计 650。输入变化、部分失败和只读重试均通过。 |
| HE02 · 2026-12-22 | 17 | 98 + 31 | 旧版长短列表各有一项失败。短列表从加号起拖和长列表边界拖动均收起软键盘，未误加，清空后可直接输入。首次全量中断，以同机重跑为准。 |
| HE03 · 2026-12-22 | 1 | 98 + 31 | 原工程缺图标。A 为 1024 × 1024 无透明通道，复制后逐字节一致；构建成功，测试 App 的图标名为 `AppIcon`，主屏蓝底、白盘、黄叉，无白边。 |
| HE04 · 2026-12-22 | 20 | 101 + 31 | 空实现的两项正值测试先失败。复验并列最大、移除最大、空日和缺项；核对截图中满长与半长、0 和未填无横线、体重刻线与长名换行。20 笔末行可编辑，底部按钮不移动。 |
| HE05 · 2026-12-22 | 17 | 103 + 31 | 空实现先在普通值和 0 上失败。复验分级阈值、超额比例、超出 Int64 的合计、缺项与空日。 |
| HE06 · 2026-12-22 | 26 | — | 旧二级菜单找不到设置页。改默认目标后，昨天单日目标和长列表位置不变；保存后读取失败只重读。 |
| HE07 · 2026-12-22 | 39 | 107 + 39 | 旧页没有样式入口。验证选择、取消和下滑、换日、重启与不同测试 ID 隔离；样例不入账，恢复和回退均不改样式。定向测试含 `MealBarScaleTests`。 |

**交付回归（2026-12-22）：** HE05 的回归启动后 Q82 改为计划末统一回归。HE06 仅做定向测试；所有代码完成后执行一次 `check all`，146 项通过，零失败、零跳过、零运行时警告。Debug 构建、SwiftLint 严格检查与 `git diff --check` 通过。构建提示未依赖 AppIntents，无图标警告。

**显示与边界：** 两款布局下核对五笔长名示例、常规与辅助功能大字号截图，比较体重及首笔位置。大字号体重标题不拆字，极长热量另起整行，两个最大整数相加仍完整展示。界面测试检查可访问元素的标签、值、唯一性和汇总先于体重的顺序；未人工试听 VoiceOver。未在真机或 iOS 17 运行时验证。

## 共用验证约定

- [x] 获准后先运行 `git status --short --branch`、`git rev-parse --short HEAD`。核对 Spec、原型和 `design-demos/home-studies/icons/A.{svg,png}` 真实存在；规划时它们尚未跟踪，只拿基线检出会缺文件。保留现有改动，不清库、不覆盖原稿。
- [x] `xcrun simctl list devices available` 选一台本地 iPhone，仅在本次 Bash 会话设置 `SIM_ID`。从仓库根目录定义下列命令。`Testing` 今天固定为 `2026-12-18`；`TestApp.launch(id: UUID())` 每例新 ID，模拟重启才复用同一 ID。

```bash
xc=(-project apps/ios/CalorieNote.xcodeproj -scheme CalorieNote
    -destination "platform=iOS Simulator,id=${SIM_ID:?请指定单台模拟器}")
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

每项的「红灯」先用旧接口和新断言复现缺口。新纯类型可先写可编译的最小空实现；编译错误、环境失败、零用例不算行为红灯。界面等待用可观察条件和 3–5 秒超时，异步模型用现有 continuation 与测试时限，不固定休眠。

每项的「复验」只重跑该项定向测试，核对用例数非零、零失败、零跳过、`** TEST SUCCEEDED **` 及运行时警告。全量回归统一放在 HE01–HE07 全部完成后执行。`swiftlint lint --strict --quiet apps/ios/CalorieNote apps/ios/CalorieNoteTests apps/ios/CalorieNoteUITests` 和 `git diff --check` 均须退出 0。检查未跟踪文件，逐项记录实际结果；有阻塞说明原因，不提前勾选。每项是一个独立提交边界，未获提交授权只保留工作区改动。

### Task 1: HE01 · 按添加来源决定是否清词

**Files:** 改 `A/Food/FoodEntryModel.swift`（`Write`、`schedule`、`perform`）、`A/Food/FoodEntryView.swift`（`present`）；测试 `T/FoodEntryModelTests.swift`、`U/ContinuousEntryTests.swift`。

**Interfaces:** 保留 `enqueue(_ draft: FoodDraft)`；将 `formSubmission()` 改为 `formSubmission(adjusting: Bool) -> FoodSubmission`，无默认参数。队列内部 `Write.Source` 为 `.quick / .adjusted / .new`；`schedule(_ draft: FoodDraft, source: Write.Source, form: CheckedContinuation<Day?, Error>?)` 将来源和 `inputVersion` 一起入队。继续通过 `FoodSubmission.submit(_:onCommitted:)` 提交表单。

- [x] **先测保词。** `testReuseKeepsExactQuery`：昨天建「牛奶500ml」300，今天常用「牛奶250ml」150，空白日搜 `牛 奶`。常用和历史各点一次 `＋`，再把常用调整为 200 提交。每次 `XCTAssertEqual(search.value as? String, "牛 奶")`；退出检查 `XCTAssertEqual(rows.count, 3)`、`waitForAmount("650", in: app.staticTexts["day.known"])`。另测历史调整改为不匹配的名称，仍按旧词筛选，原始模板和历史不改。
- [x] **红灯：** `check U/ContinuousEntryTests/testReuseKeepsExactQuery`，旧版首次成功后搜索词被清空。
- [x] **锁定队列边界（R1）。** `queuedQuickFailure` 重试成功改断言 `#expect(model.query == "500")`；`failedReuseThenForm` 第二次快捷写后为 `#expect(model.query == (secondTapUsesNewQuery ? "牛肉" : " 苹果 "))`，最后独立新建才清空。`retryByPhase` 直接复用保留 `" 牛奶 500ml "`，此词不匹配现有牛奶和苹果，结果应为空；新建清词才查到两者。两支保留 `#expect(attempts == 2 && session.snapshot?.entries.count == 1)`，只读重试不再写。
- [x] **补乱序测试。** `sourceAndInputRevision` 用 `latestSavePreservesNewInput` 的挂起方式覆盖「独立新建中 A → B → A」「复用中手动清空」，断言 `#expect(model.query == expected && model.revision > before)`，分别期待原文 A 和空串。`checkSingleCommit` 传 `adjusting: true`，独立新建用 `false`，保留拒绝删除、带 ID 写入及表单重复提交断言。
- [x] **实现。** `present(_:adjusting:)` 传真实来源，不凭名称判断。只有 `.new` 成功且输入版本仍属于本次、无待写项时才可清词；原已空也要刷新。快捷和调整只 `invalidate()`，按当前词重查，不切换列表身份。沿用串行预约、锁定日期、逐次分级、失败提示优先和只提交一次的约束。
- [x] **复验：** `check T/FoodEntryModelTests T/FoodSubmissionTests T/ReuseQueryTests U/ContinuousEntryTests U/TemplateTests`。保留 `testDiscardSecondLayer` 的独立新建清词、取消保词和 `testDismissWithoutSaving` 重开为空。完成共用验证。

### Task 2: HE02 · 滚动收键盘，明确操作才重新聚焦

**Files:** 改 `A/Food/FoodEntryView.swift` 的 `searchField`、结果 `ScrollView`、`present` 和二层关闭回调；测试 `U/ContinuousEntryTests.swift`。

**Interfaces:** 沿用 `@FocusState searching: Bool`、`model.setQuery(_:)`，新增 `private func dismissSearchOnDrag(_ value: DragGesture.Value)`；保留 `entry.search`，清空按钮使用 `entry.clear`，候选滚动区使用 `entry.results`。

- [x] **写交互测试（R2）。** `testScrollDismissesSearchAndClearRefocuses` 开启软件键盘，输入词后不要发送换行。聚焦点 `＋` 后 `XCTAssertTrue(keyboard.exists)`；从列表上划后 `XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))`，`XCTAssertEqual(search.value as? String, "牛奶")`。再点 `＋`、打开调整后取消，均不弹搜索键盘。点框保留词；再滑动后点「清空」，`XCTAssertTrue(keyboard.waitForExistence(timeout: 4))`，不再点框就输入新词并核对过滤。
- [x] **红灯：** `check U/ContinuousEntryTests`。用 `testScrollHistory` 的长列表及仅一项的短列表分别验收，短列表向上拖、长列表底部继续拖都应失焦。旧版交互式收键盘或清空不聚焦会失败。记录滚动前后的笔数，确认从按钮附近起拖不会误记。
- [x] **实现。** 搜索结果区用 `.scrollDismissesKeyboard(.immediately)`；同时识别用户明确纵向拖动，短列表没有位移也可设置 `searching = false`。不监听刷新或内容偏移来推断用户滚动，不抢行点击、长按加入常用或弹框下滑。保留标题栏收键盘和完成键。
- [x] **处理显式聚焦。** 显示「清空」文字，点击清词、恢复全列表、回顶并设置 `searching = true`。点框不清词；快捷写入与重读都不碰焦点。二层返回只按本次进入前的焦点处理，不能用旧标记重新打开已收起的键盘。验证清空后的回顶和输入触发重绘不会再次失焦。
- [x] **复验：** `check U/ContinuousEntryTests U/TemplateTests T/FoodEntryModelTests`。在选定模拟器确认真实软件键盘显隐，键盘未能显示时不能仅凭焦点断言通过。完成共用验证。

### Task 3: HE03 · 接入 A「餐叉 C」作为唯一 App 图标

**Files:** 新建 `I/Assets.xcassets/Contents.json`、`I/Assets.xcassets/AppIcon.appiconset/{Contents.json,AppIcon.png}`；改 `I/CalorieNote.xcodeproj/project.pbxproj`、`I/Config/App.xcconfig`。来源：[A.png](../../../design-demos/home-studies/icons/A.png)、[A.svg](../../../design-demos/home-studies/icons/A.svg)。

**Interfaces:** App 目标独占 `Assets.xcassets`，编译名 `AppIcon`。目录放在共享源码组 `A/` 之外，避免单测包编译同一套资源。

- [x] **红灯：** `test -f apps/ios/Assets.xcassets/AppIcon.appiconset/AppIcon.png` 接入前失败。`sips -g pixelWidth -g pixelHeight -g hasAlpha design-demos/home-studies/icons/A.png` 需为 `1024 × 1024`、`hasAlpha: no`；缺原图先停，不拿截图替代。
- [x] **接入资源。** 原样复制 A.png，使用 `platform: ios`、`idiom: universal`、`size: 1024x1024` 单尺寸条目。主组增加 `folder.assetcatalog` 文件引用，仅挂 App 的 Resources（`…0061`）。App.xcconfig 设 `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`，不改签名、版本或测试标识。
- [x] **验证产物。** `cmp design-demos/home-studies/icons/A.png apps/ios/Assets.xcassets/AppIcon.appiconset/AppIcon.png` 退出 0。执行 `xcodebuild "${xc[@]}" -configuration Testing build`，要求 `BUILD SUCCEEDED` 且无图标警告；用 `xcodebuild "${xc[@]}" -configuration Testing -showBuildSettings` 核对 App 的图标名、产物路径和 `app.calorienote.ios.testing`。
- [x] **复验：** `check U/LedgerTests/testCreateAndRelaunch` 后只检查该测试 App：`plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw -o - "$(xcrun simctl get_app_container "$SIM_ID" app.calorienote.ios.testing app)/Info.plist"` 输出 `AppIcon`。在模拟器主屏核对蓝底、白盘和黄叉，无预裁白边。完成共用验证。

### Task 4: HE04 · 体重 B 与按单日最大值缩放的明细 B

**Files:** 新建 `A/Daily/MealBarScale.swift`、`T/MealBarScaleTests.swift`；改 `A/Daily/LedgerView.swift` 的 `LedgerRows`、`A/Weight/WeightFormView.swift` 的 `WeightReadout`；测试 `U/LedgerTests.swift`、`U/WeightTests.swift`。

**Interfaces:** `MealBarScale.init(kcals: [Int64?])`、`fraction(for kcal: Int64?) -> Double?`；`nil` 表示整条隐藏。保留 `WeightReadout(entry:edit:)`、`weight.open` 和 `food.row.<UUID>`。

- [x] **写测试（R3）。** `scalesWithinSelectedDay` 对 `let values: [Int64?] = [400,400,200,0,nil]` 断言 `#expect(values.map { scale.fraction(for: $0) } == [1,1,0.5,nil,nil])`。`removingMaximum` 另从 `[400,200,0,nil]` 开始，验证唯一的 400 移日或删除后 `#expect(next.fraction(for: 200) == 1)`；全零、全未知和空日均无横线、无除零。
- [x] **红灯：** `check T/MealBarScaleTests`，用先返回 `nil` 的可编译接口确认正值断言失败。`testHomeOrderAndLongDay` 补最后一笔可点进编辑且底部按钮位置不变的断言。
- [x] **实现。** 只从当前 `snapshot.entries` 的 `values.kcal` 取一次最大正数。名称下用等宽底轨，蓝线为本笔 / 最大值；数值列右对齐，未填和 0 不画底轨。沿用倒序逐笔、编辑改日、空日提示。体重左标题、中间渐淡刻线与数值或「点击记录」、右侧编辑图标；整行可点，不改 `primaryWeight`、重量格式或保存路径。
- [x] **复验：** `check T/MealBarScaleTests T/DayRepositoryTests T/WeightTests U/LedgerTests U/WeightTests`。对照截图检查长名换行、末笔可编辑、刻线不重复朗读；`testSingleDailyWeight` 仍验证取消、原笔更正和重启后 `XCTAssertEqual(open.value as? String, "65.35 kg")`。完成共用验证。

### Task 5: HE05 · 两种只读热量表盘（需 D1）

**Files:** 新建 `A/Daily/HomeDial.swift`、`A/Daily/HomeDialView.swift`、`T/HomeDialTests.swift`；改 `A/Daily/CalorieSummaryView.swift`、`A/Daily/LedgerView.swift`；测试 `U/LedgerTests.swift`。

**Interfaces:** `HomeStyle: String, CaseIterable` 仅 `.ring`、`.arc`，`title: String`、`static let fallback: HomeStyle`。`HomeDial.init?(summary: DaySummary)` 产出 `base: Double` 和 `excess: Double`。`HomeDialView(dial:style:tone:)` 参数为 `HomeDial`、`HomeStyle`、`Color`。`CalorieSummaryView(summary: DaySummary, style: HomeStyle, prefix: String)`，首页传 `day`；HE07 前使用已确认的 `fallback`。

- [x] **写数值测试（R3）。** `dialBoundaries` 用 `CalorieEngine.evaluate(_:today:)` 生成目标 1,800、差值 400 的日结果。断言 `#expect(balances == [520,0,-180,-400])`、`#expect(levels == [.green,.green,.yellow,.red])`，输入依次为 1,280、1,800、1,980、2,200。`#expect(abs(over.excess - 180.0/1980) < 1e-9)`。另验两笔 `Int64.max`、目标 `Int64.max` 时 `#expect(huge.base == 0.5 && huge.excess == 0.5)`。
- [x] **红灯：** `check T/HomeDialTests U/LedgerTests`。`missingAndZero` 要求空数组、`[nil]`、无目标不建图；`[0]` 有图且 `#expect(zero.base == 0 && zero.excess == 0)`；`[0,nil]` 仍有图无差额。先用空实现验证失败。
- [x] **画图。** 仅在 `K = known` 有值、`T = target` 为正时绘制。以 `max(K,T)` 为全程，目标内 `min(K,T)`，超出 `max(K-T,0)`；用 Decimal 做差，仅绘图转 Double。H4 从十二点顺时针，H5 上半弧从左到右、内侧刻线。底轨浅色、目标内蓝色、超出段用等级色或赭色；无百分比，图形不参与朗读。
- [x] **排版。** 遵循 Spec §2.1 状态表，以 `balance` 是否存在控制差额；无差值不杜撰等级。H4 环内合计、右侧差额，缺项把差额换为提示；H5 中心差额，底行依次显示合计、等级和目标，缺项把已知合计移到中心。共同高度随字号伸缩，等级保留文字，长数字不截断。无目标或无已知值不绘图，保留空白日与全未填的区别。保留 `day.known` 数字或 `—`、`day.balance` 完整文案，目标为 `day.limit`；预览使用独立前缀，不能干扰首页查询。
- [x] **复验：** `check T/HomeDialTests T/CalorieEngineTests U/LedgerTests U/DaySettingsTests`。`testPartialThenZero` 保留缺项隐藏差额、补零后剩余 1,350 的断言；`testMoveCancelAndDelete` 保留最后一笔移走和删除后的空白状态验证。另一布局的切换实测归 HE07。完成共用验证。

### Task 6: HE06 · 从更多推入其他设置，预览跟随所选日

**Files:** 新建 `A/Daily/OtherSettingsView.swift`；改 `A/Daily/LedgerView.swift`、`U/TestApp.swift`、`U/DaySettingsTests.swift`、`U/LedgerTests.swift`；补测 `T/LedgerSessionTests.swift`。复用 `A/Daily/DaySettingsView.swift` 和 `A/App/LedgerSession.swift`。

**Interfaces:** `OtherSettingsView(style: HomeStyle)` 读取环境 `LedgerSession`，使用 HE05 汇总，前缀 `preview`。`TestApp.openSettings(in app: XCUIApplication)`、`returnHome(in app: XCUIApplication)`；`openGoals(in:)` 从首页进入目标面板，`setDefaultGoal(in:target:delta:)` 负责保存并返回首页。

- [x] **写测试（R4）。** `testSelectedDayPreview`：昨日单日 1,600，今天默认 1,800，回昨日打开设置。断言 `XCTAssertEqual(app.buttons["goal.open"].value as? String, "1,800 kcal")` 和 `XCTAssertEqual(app.staticTexts["preview.limit"].label, "目标 1,600 kcal")`。改默认到 2,000 后留在设置，预览仍为 1,600；取消不写。`testReturnToScrolledDay` 记录昨天长列表可见行 ID 及纵坐标，返回后 `XCTAssertEqual(date.value as? String, "2026-12-17")`，原行仍在原位置。
- [x] **红灯：** `check U/DaySettingsTests U/LedgerTests`。旧二级菜单没有独立设置页及所选日预览。保留 `testMoreMenuTargets` 的菜单顺序和两个表单字段互斥断言。
- [x] **导航。** 将 `settings.other` 改为菜单按钮，在原 `NavigationStack` 用 `navigationDestination` 推页。设置页恢复系统导航栏，标题「其他设置」，`returnHome(in:)` 点该导航栏的返回键并等待 `ledger.more` 可点。`goal.open` 取 `snapshot.defaults?.target` 或「未设置」，点开页面自己的 `.sheet(item:)`，传 `DayPanel(snapshot: snapshot, scope: .defaults)`；「每日详情」仍由首页打开。保存和取消都回本页，不直接回首页。
- [x] **刷新（R4）。** `LedgerSessionTests.retryReadAfterCommit` 在 `didWrite(on: nil)` 后注入首次读取失败、第二次成功：`#expect(session.snapshot == nil && session.readError != nil)`；再 `reload()` 后 `#expect(session.snapshot?.summary.day == session.homeDay && session.revision == committedRevision)`。保留 `rolloverSelection` 和 `latestReadWins`。设置页从当前 `session.snapshot` 解包后用 `summary` 预览，未就绪时复用 `LedgerLoadStatus`，不显示旧值或重复保存。
- [x] **保留浏览位置。** 同日进出设置页（含改目标触发快照刷新）按稳定行 ID 保留锚点，不随样式或 `revision` 重建滚动容器。`testReturnToScrolledDay` 用同一行 ID 核对 `XCTAssertEqual(row.frame.minY, beforeY, accuracy: 1)`；真正换日仍回顶。
- [x] **迁移测试路径并复验。** 逐一核对 `DaySettingsTests` 直接调用 `openGoals` 的位置，面板关闭后先断言设置仍在，再显式返回；首页的每日详情关闭路径不变。`check T/DaySettingsTests T/LedgerSessionTests U/DaySettingsTests U/LedgerTests U/CalendarTests U/StatisticsTests`，覆盖目标校验、历史规则、备注、菜单顺序及 Q127。完成共用验证。

### Task 7: HE07 · 样式选择、持久化与最终验收（需 D2）

**Files:** 新建 `A/Daily/HomeStylePickerView.swift`、`T/HomeStyleTests.swift`、`U/HomeStyleTests.swift`；改 `A/Daily/{HomeDial,LedgerView,OtherSettingsView}.swift`、`U/TestApp.swift`、`T/RestoreTests.swift`。`RestoreTests.styleOutsideLedger` 在 `T/HomeStyleTests.swift` 中扩展原恢复测试，复用原有夹具。另调整体重标题与长热量明细的排版。

**Interfaces:** `HomeStyle.resolve(_ raw: String?) -> HomeStyle`、`HomeStyle.storageKey(testID: UUID?) -> String`；`OtherSettingsView(style: Binding<HomeStyle>)` 替代 HE06 的值传递。`HomeStylePickerView(selected: HomeStyle, onSave: (HomeStyle) -> Void)` 持有本次草稿。`TestApp.selectStyle(_ key: String, in app: XCUIApplication)` 从首页进入、选择、保存、返回。

- [x] **写测试（R5）。** `testStyleChoiceAndPersistence` 验证首开、选另一项后取消和下滑、保存留页、返回、换日及同 ID 重启；新 ID 仍为默认。`testPreviewIsOnlyAnExample` 在空日和有缺项日断言 `XCTAssertTrue(app.staticTexts["style.example"].exists)`；关闭面板后 `XCTAssertFalse(app.staticTexts["style.example"].exists)`，真实合计未变，无虚构明细。能计算差额时两项显示同一真实日结果，包括剩余 0。
- [x] **红灯：** `check U/HomeStyleTests`，旧页找不到 `style.open`。`HomeStyleTests.resolveSavedStyle` 验 `#expect(HomeStyle.resolve(nil) == HomeStyle.fallback && HomeStyle.resolve("bad") == HomeStyle.fallback)`，两种合法值各自往返，默认值另对 D1 选定的枚举做固定断言。
- [x] **本机存储。** `LedgerView` 用一个 `@AppStorage` 字符串键 `home.summaryStyle`，通过 `resolve` 解码，传只读值给汇总、Binding 给设置。`HomeStyle.storageKey(testID:)` 在正式配置传 `nil`，`CALORIE_TESTING` 传 `CALORIE_TEST_ID` 解析出的 UUID，键名追加 `.<UUID.uuidString>`；缺 ID 沿用隔离库拒绝启动的规则，绝不回落日常键。无效原值回退，不在展示时改写。样式不进 `LedgerWrites` 或账本，不触发会话重载。
- [x] **选择器。** 在目标行之后加 `style.open` 显示已保存中文名。`style.ring`、`style.arc` 互斥单选，点选仅改草稿；`style.save` 才写偏好，关闭后更新设置预览并轻提示。实际日结果无差额时，仅在选择器标注「预览使用示例数据」，以虚构 `DayFacts`（1,280 / 1,800、差值 400）经同一引擎出图；加载未完成或读取失败不能当成样例。示意图和预览不得重复使用 `day.*` 标识。
- [x] **补跨场景验证。** `testBothStyles`、`testSingleGoalAndMissingCalories`、`testFiveMealsAndLargeText` 同日双向切换，`XCTAssertEqual(ringY, arcY, accuracy: 1)` 分别比较 `weight.open` 和首笔的纵坐标。逐款验 Spec §6 的阈值、无差值、清空目标、空白日、全未填、0、部分未填；核对 `XCTAssertEqual(balance.label, "超出 180 kcal")` 和缺项时 `XCTAssertFalse(balance.exists)`。各留常规及大字号截图，核查五笔示例、长名称与辅助功能朗读顺序。
- [x] **验证恢复隔离（R5）。** `RestoreTests.styleOutsideLedger` 沿用 `setup()`、`snapshot(_:)` 及虚构文件恢复、`.safety` 回退流程，用唯一测试偏好键，检查 `#expect(before.sameLedger(as: afterStyleChange))`、恢复及回退后 `#expect(defaults.string(forKey: key) == saved)`，结束仅移除该测试键。
- [x] **复验：** `check T/HomeStyleTests T/RestoreTests T/BackupTests T/MealBarScaleTests U/HomeStyleTests U/DaySettingsTests U/LedgerTests` 后完成共用验证。
- [x] **统一全量回归与构建。** 全部任务完成后，在同一台模拟器上执行一次 `check all`，核对单元/集成和界面测试均非零、零失败、零跳过、`** TEST SUCCEEDED **` 及运行时警告。再执行 `xcodebuild "${xc[@]}" -configuration Debug build`，要求 `BUILD SUCCEEDED`。不把模拟器结果写成真机通过。
- [x] **交付记录。** 对照下表写实际证据与未测边界。全部验收通过且变更结束后，先更新 `docs/current/requirements.md`、`architecture.md` 及涉及的 `data-model.md`，区分账本偏好与显示选择；再按项目规则归档本 Spec 和 Plan，更新 `docs/README.md` 及相对链接。未获授权不提交、不推送。

## Spec §6 覆盖索引

| 验收场景（按 Spec 顺序） | 责任任务与主要证据 |
| --- | --- |
| 1 图标、首页结构与编辑 | HE03 资源及主屏；HE04 长列表、体重；HE07 两样式对齐截图 |
| 2–3 边界数值、空日、缺项和 0 | HE05 `dialBoundaries`、`missingAndZero`；HE07 `testBothStyles` |
| 4 明细比例与体重 | HE04 `MealBarScaleTests`、`WeightTests` |
| 5–6 设置导航、预览隔离和样式保持 | HE06 `testSelectedDayPreview`、`testReturnToScrolledDay`；HE07 选择器、重启、恢复与回退 |
| 7–9 连续复用、软键盘与异常 | HE01 精确搜索原文、版本、排队和重试；HE02 长短列表、清空与输入 |
