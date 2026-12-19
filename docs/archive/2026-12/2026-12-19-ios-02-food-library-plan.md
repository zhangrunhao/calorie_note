# 计划 02｜食物库与快捷录入 Implementation Plan

> **已封存。** 这是[首版路线图 T05–T07](../../changes/2026-12-18-ios-v1-plan.md)的实施与验收记录。各任务由独立子代理开发和分项审查（`high`），最后汇总审查、修复后复审均使用 `max`。

**Goal:** 在现有「记饮食」页搜索模板和历史，原样或调整后连续添加到所选日，保存成功只给轻提示。

**Architecture:** 直接读取已有 `food_templates` 和 `food_entries`，只在复用列表去重。录入页持有搜索与连续添加状态，表单沿用 `FoodSubmission` 防重复提交，所有新增摄入都经 `FoodRepository.save`。首页和录入页继续共用 `LedgerSession` 的单日结果。

**Tech Stack:** iPhone、iOS 17 起、Swift 6、SwiftUI、Observation、SQLite + GRDB 7.12.1、Swift Testing、XCUIAutomation。

**Spec:** [已确认的计划 02 设计规格](./2026-12-19-ios-02-food-library-spec.md) · [产品需求第 3 节及 Q36](../../current/requirements.md) · [数据模型 Q106、Q111](../../current/data-model.md) · [蓝印食单](../../../prototypes/blue-ledger.png)

**状态：任务 1–6 已实施，完成模拟器自动验收。** 基线 `aa00b1c`，开发分支 `feat/ios-02-food-library`。下文保留计划中的接口与断言示例，实际结果见文末。

## Global Constraints

- 只改本地 iOS 客户端，沿用同一 `DatabaseQueue`、`v1` 表和索引，不改旧迁移，不加依赖或历史库。月历、目标设置、体重和真实数据迁入不在本期。
- 模板按加入顺序；历史按 `MAX(created_at) DESC`，不统计次数。只复制名称、份量、热量、分类，不复制日期、备注或 ID。未知热量与 0 分开。
- 固定「新建 → 常用模板 → 历史记录」。每笔写入成功即刷新合计和列表；不弹窗、不抢焦点，不提供快捷撤销。「完成」只返回。
- 仅用 `Testing`、虚构数据和隔离库。单测用 `TestDatabase.open()`；界面用 `TestApp.launch(id:)`，每例新 UUID，只有同例重启复用。不得操作日常库或真机。

## Review Focus

1. 首笔仍在写时又点一次 `＋`，随即切日：两次都按点按时的日期入账，不把页面切回去（任务 4）。
2. 搜索 A → B → A 或保存中重新输入相同文字：旧结果和旧错误都不能覆盖新状态，旧提交不清新词（任务 4）。
3. 数据已提交，等级、候选或合计读取失败：不能让用户再次保存来恢复显示（任务 3、4）。
4. 模板含空份量、空分类、未知热量：原样编辑不冲突，改成另一模板时拒绝，不能混同 0（任务 1）。
5. 搜索词含 `%`、`_` 或超出整数范围的数字：按文字搜索，不能误匹配全部或误记热量（任务 2、3）。

---

## 文件与验证约定

`A/` = `apps/ios/CalorieNote/`，`T/` = `apps/ios/CalorieNoteTests/`，`U/` = `apps/ios/CalorieNoteUITests/`。花括号表示同目录的不同文件。工程使用同步目录；单测直接编译非界面源码，新视图以 `View.swift` 结尾，不用改 `project.pbxproj`。

| 顺序 | 路线图 | 责任边界 |
| --- | --- | --- |
| 1 → 2 | T05、T06 | `Library/` 保存模板，在同一读快照中查询两区候选 |
| 3 → 4 | T07 | `Food/` 生成草稿、协调搜索与写入；`Daily/`、`Calories/` 判断本笔是否升档 |
| 5 → 6 | T06、T07、T05 | 接入录入页、调整表单与轻提示，再接模板管理、长按加入常用，验证完整路径 |

获准实施后，在仓库根目录运行 `git status --short --branch -uall`、`xcrun simctl list devices available`，保留已有改动。选可用 iPhone 模拟器，把标识放在本机 `SIM_ID`，不要写入仓库。缺组件或需改签名先停下。

```bash
run02() {
  case "${1-}" in
    unit) set -- -only-testing:CalorieNoteTests ;;
    ui)   set -- -only-testing:CalorieNoteUITests ;;
    all)  set -- ;;
    *)    return 2 ;;
  esac
  xcodebuild -project apps/ios/CalorieNote.xcodeproj -scheme CalorieNote \
    -configuration Testing -destination "platform=iOS Simulator,id=${SIM_ID:?请选择 iPhone 模拟器}" \
    -parallel-testing-enabled NO "$@" test
}
```

先 `run02 all` 核对基线 21 项单元/集成测试、5 项界面测试。每项按用例逐个执行「写测试 → 红 → 最小实现 → 绿 → 重构复测」。可先补可编译的最小声明；红灯必须是指定行为断言失败，不能是编译失败或零用例。绿灯要求新旧用例均实际执行、零失败且 `** TEST SUCCEEDED **`。每项结束核对 `git diff --check` 和 `git status --short -uall`，只勾选已验证步骤。

### Task 1｜模板独立保存、查重与排序

**Files:** 新建 `A/Library/{FoodSpec,TemplateRepository}.swift`、`T/TemplateTests.swift`；改 `A/Food/FoodDraft.swift:28–50`。

**Interfaces:** `FoodSpec: Hashable, Sendable`，`init(name: String, portion: String?, kcal: Int64?, category: FoodCategory?) throws`、`draft(on: Day) -> FoodDraft`。`FoodTemplate: Equatable, Sendable` 含 `id: UUID`、`spec: FoodSpec`、`addedOrder/createdAt/updatedAt: Int64`。`TemplateRepository(queue: DatabaseQueue)` 提供 `list() async throws -> [FoodTemplate]`、`static list(db: Database) throws -> [FoodTemplate]`、`save(_ spec: FoodSpec, id: UUID?) async throws -> FoodTemplate`、`delete(_ id: UUID) async throws -> Void`。

- [x] 写 `templateIdentity`：拒绝空白名；A 仅名、B 同名 0 kcal，`#expect(items.map(\.spec.kcal) == [nil, 0])`。A 原样保存后取 `before`；对 `id` 分别传 `nil` 和 `b.id`，`await #expect(throws: TemplateRepository.Failure.duplicate) { try await repo.save(a.spec, id: id) }`，`#expect(afterConflict == before)`。
- [x] 写 `templateLifetime`：使用、编辑 A 不改顺序，删除后再加入并重开库，`#expect(ids == [b.id, newA.id] && newA.id != a.id)`；`#expect(entriesAfter == entriesBefore)`。复用草稿验证 `#expect(values.day == chosen && values.note == nil && values.kcal == nil)`。
- [x] `run02 unit` → 红：草稿复制不符；重复操作返回数据库错误而非约定的重复提示。
- [x] 从 `FoodDraft.validated()` 提取 `static parseKcal(_ text: String) throws -> Int64?` 供两种表单共用。`FoodSpec` 拒绝空白名称和负热量，纯空白份量转 `nil`，其他文字原样保留；`draft` 从 `FoodDraft(day:)` 填四项，未知热量用空文本。
- [x] `TemplateRepository` 用 `queue.write` 在事务内按四项查重，空值用 SQLite `IS` 比较，编辑排除自身。新增分配 UUID 和末尾顺序；编辑保留顺序与创建时间。按 UTC 毫秒维护创建、更新、删除时间，软删和编辑只命中有效 ID。`list()` 复用 `list(db:)`，过滤已删除，按 `added_order ASC`。
- [x] `run02 unit` → 绿；原有 `StorageTests` 与 `FoodDraftTests` 也通过。

### Task 2｜全历史搜索，不合并摄入

**Files:** 新建 `A/Library/ReuseQuery.swift`、`T/ReuseQueryTests.swift`。

**Interfaces:** `ReuseQuery(queue: DatabaseQueue).search(_ text: String) async throws -> ReuseResults`；结果可比较、可跨并发域传递，含 `templates: [FoodTemplate]` 和 `history: [FoodSpec]`。消费任务 1 的 `list(db:)`，不用只读单日的 `entries(on:db:)` 生成历史。

- [x] 写 `combinedSearch`：模板「牛奶」+「500ml」，历史原名「牛奶500ml」、未来的「牛奶」+「250ml」及未命名 500ml。搜 `牛奶`、`500ml`、`牛奶500ml`、`牛奶 500ml`、`500`，两区合计 `#expect(counts == [3, 2, 2, 2, 2])`。无通配字符的样本中 `#expect(percentHits == 0 && underscoreHits == 0)`。
- [x] 写 `exactOnly`：相同四项录两次，`#expect(history.count == 1 && entries.count == 2)`；分别只改名、份量、未知改 0、分类，`#expect(variants.count == 5)`。完全相同模板加入、改名、改回、删除，空词和匹配词均 `#expect(visible == [false, true, false, true])`。
- [x] 写 `creationOrder`：注入创建时间 10、20、30，依次记苹果、牛奶、昨天的苹果。只改牛奶备注和归属日，删除最新苹果前后 `#expect(before == ["苹果", "牛奶"] && after == ["牛奶", "苹果"])`。未命名补名后可查。
- [x] `run02 unit` → 红：候选数、原名或排序不符。
- [x] 在一次 `queue.read` 中读取模板与未删除、有名、不限日期的历史。用 `NOT EXISTS` 和逐列 `IS` 排除同项有效模板，按 `name, portion, kcal, category_code` 分组，`ORDER BY MAX(created_at) DESC`。两区空词返回全部；非空词按字面匹配名称或份量，也匹配「名称 + 份量」与搜索词各自去空格后的子串。不改分组键，不拼接用户输入到 SQL。
- [x] `run02 unit` → 绿；确认删掉最新记录后使用剩余记录的创建时间，日合计仍逐笔累加。

### Task 3｜新建、数字快捷入口与本笔升档判断

**Files:** 改 `A/Food/FoodDraft.swift:11–27`、`A/Daily/DayRepository.swift:8–32`、`A/Calories/CalorieEngine.swift:3–37`、`T/{FoodDraftTests,DayRepositoryTests,CalorieEngineTests}.swift`。

**Interfaces:** `FoodDraft.new(named: String, on: Day) -> FoodDraft`、`FoodDraft.quick(_ text: String, on: Day) -> FoodDraft?`。`DayRepository.rise(after entry: FoodEntry, today: Day) async throws -> Level?`，调用 `CalorieEngine.rise(before: DaySummary, after: DaySummary, today: Day) -> Level?`。

- [x] 写 `newVersusQuick`：`#expect(draft.name == "牛奶 500ml" && draft.portion.isEmpty)`。`500` 可新建同名，也可生成 `#expect(quick.name.isEmpty && quick.kcalText == "500")`。测试 `0`、`-1`、`1.5`、`9223372036854775808`、空串，`#expect(eligible == [true, false, false, false, false])`。
- [x] 写 `gradeNotice`：绿到黄、黄到红、绿到红、同级、无目标、无差值、昨天、明天依次 `#expect(rises == [.yellow, .red, .red, nil, nil, nil, nil, nil])`。`perInsertRise` 在临时库设目标 2200、差值 600，已有 2200，依次加 1、1、598，每笔提交后立即读，`#expect(levels == [.yellow, nil, .red])`。
- [x] `run02 unit` → 红：名称预填、数字资格及升档结果不符。
- [x] 新建只填原文名称。快捷草稿只接受非空 ASCII 数字且能转为 `Int64`，只填热量，不写库。
- [x] 从 `DayRepository.load` 提取共用的 `read(_ day: Day, db: Database) throws -> (entries: [FoodEntry], facts: DayFacts)`。今天新增后用同一读快照，按新 ID 排除这一笔得到写前热量序列，完整序列为写后，两次复用 `CalorieEngine.evaluate`。只返回上述三种上升的目标等级；无原等级、找不到该笔或非今天返回 `nil`。这次读取不属于写事务。
- [x] `run02 unit` → 绿；原有历史规则、缺项、改日与均值用例不变。

### Task 4｜搜索和连续写入不互相覆盖

**Files:** 新建 `A/Food/FoodEntryModel.swift`、`T/FoodEntryModelTests.swift`。

**Interfaces:** `@MainActor @Observable FoodEntryModel` 注入 `session: LedgerSession`、`templates: TemplateRepository` 及三个主线程异步抛错闭包 `search: (String) async throws -> ReuseResults`、`save: (FoodDraft) async throws -> FoodEntry`、`rise: (FoodEntry, Day) async throws -> Level?`。提供 `setQuery(_ text: String)`、`invalidate()`、`reload() async`、`enqueue(_ draft: FoodDraft)`、`formSubmission() -> FoodSubmission`；只读 `templates`、`query: String`、`revision: Int`、`results: ReuseResults`、`isSaving: Bool`、`notice: (id: UUID, text: String)?`、`readError/writeError: String?`。

- [x] 写 `latestInputWins`：沿用 `LedgerSessionTests.latestReadWins` 的可控挂起，A/B/A 最后请求先成功，旧失败与旧成功后到，`#expect(model.results == newest && model.readError == nil)`。挂起保存后删掉再输入原词，`#expect(model.query == "牛奶 500ml")`。
- [x] 写 `twoTapsOneForm`：连点两次 150，首笔挂起时切到昨天再放行，`#expect(days == [today, today] && session.selectedDay == yesterday)`。同一表单重复提交，`#expect(formWrites == 1 && commits == 1)`。
- [x] 写 `retryByPhase`：写失败 `#expect(model.query == original && model.notice == nil && model.writeError != nil)`；重试成功后分别注入等级、候选和日合计读取错误，再重读，`#expect(savedCount == 1 && model.query.isEmpty)`。等级读取失败仍有普通成功提示。
- [x] 写 `singleNotice`：今天加牛奶升黄、再加同级、补记 500 kcal，依次取 `notice?.text`，`#expect(texts == ["已添加 · 牛奶 · 轻微偏航", "已添加 · 牛奶", "已添加 · 500 kcal"])`。
- [x] `run02 unit` → 红：旧结果覆盖、丢第二笔或刷新重试产生重复摄入。
- [x] 分开记录输入版本与查询版本。输入和模板、摄入变化均令旧查询失效；`reload()` 仅发布当前版本的结果或错误。只有成功且输入版本未变才清词，清词后恢复两区。
- [x] `enqueue` 同步捕获草稿和输入版本，按点按顺序逐笔写。`formSubmission()` 每次打开新建或调整表单时创建一个 `FoodSubmission`，仅接受 `.save(draft, id: nil)`。两条路径每笔只调用一次 `save`，写失败保留输入。成功后先读本笔 `rise` 再处理下一笔，读失败只跳过等级，不重写。
- [x] 快捷成功调用 `session.didWrite(on: nil)` 保留当前选日；表单成功仅由 `onCommitted` 调用 `session.didWrite(on: day)`。刷新候选并显示「已添加 · 牛奶」或「已添加 · 500 kcal」，升档时同一条追加「轻微偏航」或「特殊场景」。每次提示有独立标识，旧提示消失不清新提示。
- [x] `run02 unit` → 绿；原 `FoodSubmissionTests` 仍通过。

### Task 5｜在录入页搜索、调整并连续添加

**Files:** 改 `A/App/CalorieNoteApp.swift:13–26,60–82`、`A/Daily/LedgerView.swift:29–70`、`A/Food/FoodEntryView.swift:3–56`、`A/Food/FoodForm.swift:10–28,105–115`；新建 `U/ContinuousEntryTests.swift`。

**Interfaces:** `LedgerView(makeEntry: @MainActor () -> FoodEntryModel)` → `FoodEntryView(model: FoodEntryModel)`；`FoodForm(draft: FoodDraft, editingID: UUID?, adjusting: Bool = false, onCommitted: @escaping (Day?) -> Void)`。保留首页原编辑、删除路径和现有测试标识。

- [x] 写 `testSearchAndQuick`：搜索 `500`，点新建核对 `XCTAssertEqual(name.value as? String, "500")`、份量空；取消未记账。切日搜索词保留，点「快速记录 500 kcal」才有 `XCTAssertEqual(total.label, "500")`。完成后仅一笔未命名，历史不出现它。
- [x] 写 `testHistoryTaps`：昨天新建「牛奶」150 kcal，切到今天从历史连点两次 `＋`，`XCTAssertEqual(total.label, "300")`，`XCTAssertFalse(app.buttons["撤销"].exists)`。完成后首页两笔，取消删除仍两笔，确认删除一笔余 150。
- [x] `run02 ui` → 红：找不到搜索或历史添加入口。
- [x] 在 `openDatabase()` 用原队列组装任务 1–4 的依赖，保存闭包调用 `food.save(draft, id: nil)`。每次进入录入页创建并用 `@State` 持有模型。保留 `DayBar`、底部 `CalorieSummaryView` 和「完成」，只替换录入页的 `LedgerRows`。用 `.task(id: model.revision)` 刷新列表，读失败只提供重新加载。
- [x] 搜索框 `entry.search` 下保留 `food.new`，纯数字另显 `entry.quick`。两区每行主体与 `＋` 是独立按钮，按所选行四项生成草稿。主体打开「调整本次记录」；新建带词时聚焦热量。两类表单注入任务 4 的独立提交对象，回调只刷新和关闭。快捷队列未清空时仍接受 `＋`、搜索和切日，暂不打开表单或执行「完成」。
- [x] 用 `@FocusState` 保持搜索键盘原状态，初次不弹；`entry.notice` 短暂显示在合计上方，不挡点按。写入失败显示错误，保留搜索词和草稿。
- [x] `run02 all` → 绿；检查旧 5 项界面用例实际执行。

### Task 6｜管理模板、从历史加入常用及整体验收

**Files:** 新建 `A/Library/TemplateListView.swift`、`U/TemplateTests.swift`；改 `A/Food/FoodEntryView.swift`、`U/ContinuousEntryTests.swift`。

**Interfaces:** `TemplateListView(repository: TemplateRepository, onChanged: @escaping () -> Void)`，内含独立模板表单。消费任务 1 的增删改查与任务 4 的 `invalidate()`。

- [x] 写 `testManageTemplates`：从历史长按「加入常用」，`XCTAssertFalse(historyRow.exists)`；另建仅名模板，编辑成重复值，`XCTAssertTrue(app.staticTexts["该食物已在常用模板中"].exists)`，输入仍在。改名、删除匹配模板后历史重现，首页原记录不变。
- [x] 写 `testContinuousEntry`：空白日建「牛奶」250ml、150 kcal 模板，点 `＋`，再点主体改为 500ml，`XCTAssertEqual(kcal.value as? String, "150")`，手填 300 保存。`XCTAssertEqual(total.label, "450")`，模板仍 150，完成、重启后 `XCTAssertEqual(rows.count, 2)`。
- [x] `run02 ui` → 红：缺少管理入口、长按菜单或模板复用路径。
- [x] 「常用模板」旁常驻「管理」，管理页加载全部模板；新建传空 ID，编辑和删除传原 ID。仅名称必填，份量、热量和原八种分类选填，不显示日期、备注。重复时使用上述文案，保留表单；成功后重读模板并通知录入页按当前词刷新。
- [x] 长按历史行，只有选「加入常用」才调用 `model.templates.save(spec, id: nil)`；成功后 `model.invalidate()`，不添加摄入。
- [x] `run02 all` → 绿。在常用及最低可用 iPhone 模拟器分别复测，记录设备、系统、实际用例数、失败及未覆盖项；没有 iOS 17 运行时就明确标注。用隔离样本检查初次进入、键盘展开及收起后添加、非今天提示、切日保留草稿和长列表滚动，复核[已有布局警告](../../current/architecture.md)，不把测试通过当作警告已修复。
- [x] 按设计规格的 7 个场景逐项记录证据；更新 `docs/current/` 的实现与验证边界，归档本期规格和计划、修正入口与路线图。

## 自动验收与复审（2026-12-19）

Xcode 27.3，使用 `Testing` 隔离库及虚构样本。基线 26 项通过。任务 1–4 的单元/集成测试依次通过 23、26、29、33 项；任务 5 全量 40 项、任务 6 全量 43 项。终审修复后，**iPhone 17（iOS 26.5）和 iPhone 16e（iOS 26.2）各通过 46/46 项：36 项单元/集成、10 项界面，零失败、零跳过**。核对了两份 Xcode 测试结果与最终源码快照。

| 规格场景 | 验证结果 |
| --- | --- |
| 1. 历史排序 | `creationOrder`：补记在前，改日和编辑不置顶，删除最新补记后恢复旧顺序。 |
| 2. 模板独立 | `testManageTemplates`：加入常用隐藏同项历史，改名或删除后重现；重复保留输入，原摄入 ID、笔数、合计不变。 |
| 3. 搜索与纯数字 | `combinedSearch`：连写、分写均能命中两种存法；`testSearchAndQuick`：输入 500 和取消新建不记账，明确点快捷入口才保存，未命名不入历史。 |
| 4. 调整本次 | `testContinuousEntry`：改份量不改热量，手填 300 后与原样添加的 150 合计 450。完成并重启仍为两笔，模板未变。 |
| 5. 连点、删除 | `testHistoryTaps`：连点两次分别入账，取消删除保留两笔，确认后余一笔。`twoTapsOneForm` 补验挂起写入、切日和表单防重。 |
| 6. 键盘与提示 | 界面验证初次不弹、主动收起或保持展开后添加；`singleNotice`、`gradeNotice`、`perInsertRise` 验证仅今日升档合并提醒。 |
| 7. 迟到结果与失败 | `latestInputWins`、`retryByPhase`：迟到结果不能覆盖新输入，写失败可重试，刷新失败只重读。 |

`testScrollHistory` 验证 11 个历史项可滚动并添加最旧一项；原 5 项界面用例仍通过。与名称相同的分类也可见，空历史检查等待已知模板加载后再断言。

**终审修复：** 首轮独立审查发现同一搜索下两笔一成一败会误清搜索词，且 SQLite 分开的规范等价文本可能共用 SwiftUI 行标识。新增 `queuedQuickFailure`、`failedReuseThenForm`、`historyRowIdentity` 三例先失败后通过。现按输入版本决定清词，混合结果优先显示失败项与日期，不自动重写；历史行使用名称和份量的原始字节、热量与分类标识。独立复审通过，无阻塞项。

**边界：** 未测真机、iOS 17 运行时或大规模历史搜索。升档、故障注入与 Unicode 行标识未做逐项界面验证。旧编辑页的布局警告仍在；另有 AppIntents 元数据提取跳过提示。两条非阻塞意见（等价 Unicode 搜索词替换、失败提示缺分类）见[当前实现与已知问题](../../current/architecture.md)。
