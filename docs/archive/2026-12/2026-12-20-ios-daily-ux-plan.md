# Calorie Note｜iOS 首版日常体验优化 · 实施与验收记录

> UX01–UX09 已完成。任务中的红灯为改动前实际复现的问题，验收结果见文末。

**Goal:** 首页先看到当天热量和体重；记饮食时能立即复用、单独新建或不记一笔就退出，体重每天只需填一个数字。

**Architecture:** 先用独立离线原型验证交互，用户确认后再改原生 App。沿用 SwiftUI、`LedgerSession`、`LedgerWrites` 和现有 GRDB 仓库，不另建食物库或引入第二套热量算法。体重先验证 SQLite 约束和文件往返，再开放无标签写入，最后整合首页。

**Tech Stack:** 离线单文件原型；iOS 17+、Swift 6、SwiftUI、Observation、SQLite + GRDB、Swift Testing、XCUIAutomation。无新增依赖。

**Spec:** [首版日常体验优化设计规格](2026-12-20-ios-daily-ux-spec.md) · [技术与测试约定 Q82–Q86](../../current/architecture.md) · [现有数据模型和交换格式](../../current/data-model.md)

**状态：UX01–UX09 已封存（2026-12-20）。** 规划基线 `a3a29d2`。用户确认原型后，在 `main` 工作区顺序实施 UX02–UX09，保留已有改动。模拟器验收完成后，用户另行授权封存、提交并推送至 `origin/main`，不涉及真机账本或正式发布。

## Global Constraints

- 保留「蓝印食单」风格。日期与更多 → 紧凑热量汇总 → 体重一行 → 饮食明细；底部只有「记饮食」。不改热量分级公式、统计周期和按日计入规则。
- 第一层默认约 85% 高、不主动弹键盘。两层无日期选择、摄入或差额汇总；打开时锁定首页日期。搜索不写入，`＋` 逐笔添加，第二层「提交」只新增一次，退出不补写。
- 名称必填，热量可空或为非负整数 kcal，未知不等于 0。无纯数字快捷录入、份量输入或自动换算。分类和单笔备注放入默认折叠的「更多信息」。
- 新体重每天一笔、标签 `NULL`、正数 kg、最多两位小数；更正不二次确认。已有晨晚重保留，不生成混合记录。
- 只用虚构数据和隔离库。不得清日常库、读取真实 Notion 或用旧备份覆盖真机。原型确认不授权正式切换、发布、提交或推送。

## Review Focus

1. **R1 · UX04**：保存期间搜索词从 A → B → A，旧写入和旧查询不能把最后一次输入清空或替换。
2. **R2 · UX03**：同名同热量但分类不同、或名称仅 UTF-8 编码不同，候选不能误合并，点哪行就复制哪行；未知与 0 仍分开。
3. **R3 · UX05**：查看昨天时打开默认设置、跨午夜保存，规则从保存日生效；隐藏的单日字段不能被误写。
4. **R4 · UX06–07**：插入顺序反过来、更新日期或恢复软删除行，也不能让无标签和晨晚重同日共存；非法文件不能动已有安全副本。
5. **R5 · UX08**：切日旧读取晚到，或同日同值被另一 ID 替换，旧表单都不能覆盖新记录。

---

## 文件与依赖

下文 `A/`、`T/`、`U/` 分别为 `apps/ios/CalorieNote/`、`apps/ios/CalorieNoteTests/`、`apps/ios/CalorieNoteUITests/`。`{A,B}.swift` 表示同目录两个文件。工程用同步目录，单测排除 `*View.swift`、`FoodForm.swift`、`DayBar.swift` 和 `CalorieNoteApp.swift`；可独测的状态不放进视图文件。

| 顺序 | 可单独检查的结果 | 主要改动位置 |
| --- | --- | --- |
| UX01 | 可点的首页和两层录入；用户确认后再继续 | 新建 `prototypes/blue-daily-ux.html`，不改封存原型 |
| UX02 → UX03 | 名称必填；按名称复用，移除份量入口 | `A/Food/`、`A/Library/`、`A/Statistics/PeriodDetailView.swift` |
| UX04 → UX05 | 连续录入与退出；分离所选日设置和全局设置 | `A/App/LedgerSession.swift`、`A/Food/`、`A/Daily/` |
| UX06 → UX07 → UX08 | 存储约束 → 备份与复盘 → 每日体重读写 | `A/Storage/`、`A/Transfer/`、`A/Weight/`，新建 `A/Weight/WeightEditModel.swift` 和 `T/WeightEditModelTests.swift` |
| UX09 | 最终首页、日期和整条路径验收 | `A/Daily/`、`U/`、`docs/` |

## 执行与验证约定

- 开始时用 `git status --short --branch` 核对基线，保留已有改动。UX01 用本机浏览器；UX02 前用 `xcrun simctl list devices available` 选一台本地 iPhone 模拟器，仅在当前终端设置 `SIM_ID`。需要安装、签名或换设备时先停下确认。
- 在仓库根目录的 Bash 会话定义以下函数。`check T/FoodDraftTests U/LedgerTests` 可选多个套件；`check all` 不加过滤。`TestDatabase` 使用独立临时库，`TestApp.launch(id: UUID())` 每例独立，重启验证才复用同一 UUID。`Testing` 的今天固定为 `2026-12-18`，跨日用可控时钟测，不改系统时间。

```bash
check() {
  local suite
  local -a filters=()
  (( $# )) || return 2
  if [[ $# != 1 || $1 != all ]]; then
    for suite in "$@"; do
      case "$suite" in
        T/*) filters+=("-only-testing:CalorieNoteTests/${suite#T/}") ;;
        U/*) filters+=("-only-testing:CalorieNoteUITests/${suite#U/}") ;;
        *) return 2 ;;
      esac
    done
  fi
  xcodebuild -project apps/ios/CalorieNote.xcodeproj -scheme CalorieNote \
    -configuration Testing -destination "platform=iOS Simulator,id=${SIM_ID:?选择一台模拟器}" \
    -parallel-testing-enabled NO "${filters[@]}" test
}
```

- UX02–UX09 每项先用现有接口写能编译的失败用例。下列为测试名、输入和关键断言，不是完整测试源码；新接口断言随最小实现接入。编译失败、环境失败、零用例不算红灯。替换失效的旧操作时保留其原本验证的业务结果，不跳过整套用例。
- 每项「复验」都指先重跑该项红灯命令和新增套件，再在**同一台**模拟器执行 `check all`。核对实际用例数、零失败、零跳过、`** TEST SUCCEEDED **` 和运行时警告。用 `git diff --check`、`git status --short` 和逐文件差异自查，记录命令、结果、未测项，才勾选。每项为独立提交边界，未获授权不执行 Git 写操作。

### Task 1: UX01 · 先交付可交互原型，暂停等确认

**Files:** 新建 `prototypes/blue-daily-ux.html`；只参考 [原首页](../../../prototypes/blue-ledger.html)及[原型封存说明](2026-12-18-blue-ledger.md)。

**Interfaces:** 输入为页内虚构账本，输出为可直接打开的单文件。只交付交互和视觉依据，原型代码、模拟数据和演示控件不进入 App。

- [x] **先走旧版。** `open -a Safari prototypes/blue-ledger.html`。在同一演示机记录 P1「明细有 20 笔仍先见汇总」、P2「两层分别退出」、P3「体重一行直接改」中哪些不成立；旧版没有相应动作即记为差异。
- [x] **做单屏首页。** 沿用纸色和蓝色，准备空日、20 笔日、目标 1,800 且有 300、150 和一笔未知的日期。能选日、补齐未知、录改体重、打开四项菜单并区分单日与默认目标。统计、数据管理只验证入口，不复制整套既有原型。
- [x] **做两层录入。** 实现搜索、新建、常用与历史、`＋`、调整本次、折叠更多信息、关闭及下滑。只用内存，刷新还原。空搜索新建聚焦名称，搜「牛奶」后新建聚焦热量；键盘和关闭动作不得遮住提交。
- [x] **复走 P1–P3。** `open -a Safari prototypes/blue-daily-ux.html`，在 390px 和 320px 宽检查长名称、滚动与焦点。断言 `300 + 150 + 未知 → 450、隐藏差额`，补 0 后 `剩余 1,350`；空日从常用连点两次 150 再调整一次 200，`3 笔 / 500`。第二层取消保留词，第一层零笔可关；刷新无残留。
- [x] **交付并停下。** [打开离线原型](../../../prototypes/blue-daily-ux.html)。用户未确认前不改 `apps/ios/`。若交互发生变化，先对齐 Spec 与后续任务。

**2026-12-20 浏览器验证：** 旧版汇总位于明细之后，搜索不是弹框，体重有三个入口。新版在 Chromium、WebKit 的 320 × 640、390 × 844、1440 × 900 视口通过 P1–P3；另测搜索保词、二层下滑不连关、常用管理、编辑改日与删除、默认目标与单日目标分离、刷新还原。热量统计与数据管理只演示入口。浏览器焦点与手势检查不能替代真机软键盘、原生手势或持久化验证。

### Task 2: UX02 · 名称必填，数字不再直接记热量

**Files:** 改 `A/Food/{FoodDraft,FoodSubmission,FoodForm,FoodEntryView}.swift`。测试改 `T/{FoodDraft,FoodRepository,FoodSubmission,FoodEntryModel,ReuseQuery,DayRepository,DaySettings,Calendar,StatisticsModel,ReviewExport}Tests.swift`、`U/{Ledger,ContinuousEntry,DaySettings,Statistics}Tests.swift`、`U/TestApp.swift`。

**Interfaces:** 沿用 `FoodDraft.new(named:on:)`、`validated() throws -> FoodValues` 和 `FoodRepository.save(_:id:)`；新增 `FoodDraft.canSubmit: Bool`、`TestApp.addFood(in app: XCUIApplication, name: String, kcal: String?)`（从首页进入，提交一笔后关闭第一层）。

- [x] **写失败测试。** `FoodDraftTests.nameRequired`：全角空格加 `0` 仍 `#expect(throws: FoodDraft.Invalid.empty) { try draft.validated() }`；`"500"` 作名称、热量空时 `#expect(values.name == "500" && values.kcal == nil)`。`ContinuousEntryTests.testNumericName` 验证 `XCTAssertFalse(app.buttons["entry.quick"].exists)`。
- [x] **红灯：** `check T/FoodDraftTests U/ContinuousEntryTests`，确认仅填热量仍能通过或仍有快捷入口。
- [x] **统一校验。** `canSubmit` 用 `nonBlank` 判名称，`validated()` 独立拒绝空名，`parseKcal` 保留非负整数、空值和溢出校验；空名禁用保存，错误提示改为「请输入名称。」。删除 `FoodDraft.quick(_:on:)` 和 `entry.quick`；数值搜索不自动记账。旧无名行只读展示「未命名」，编辑保存前补名，不改备份里的原值。
- [x] **迁移测试输入。** 上列创建饮食的测试补虚构名称；原无名历史用旧行 SQL 夹具覆盖，不再通过新增 API 制造。把 `queuedQuickFailure`、`singleNotice` 换成有名食物，保留部分失败、跨级和重试断言。UI 用 `food.open → food.new → food.name / food.kcal → food.save`，等待成功再关闭；统计仍核对 `1,500 → 1,000`，不能靠删掉明细断言过关。
- [x] **复验：** `check T/FoodDraftTests U/ContinuousEntryTests`，再按通用约定全量回归；只填名称可保存，输入 `0` 后仍为明确零值。

### Task 3: UX03 · 取消独立份量，统一复用和表单

**Files:** 改 `A/Food/{FoodForm,FoodEntryView,FoodEntryModel,FoodRepository}.swift`、`A/Library/{FoodSpec,ReuseQuery,TemplateRepository,TemplateListView}.swift`、`A/Daily/LedgerView.swift`、`A/Statistics/PeriodDetailView.swift`。测试改 `T/{ReuseQuery,Template,FoodEntryModel,FoodRepository,DayRepository,ReviewExport}Tests.swift`、`U/{Template,ContinuousEntry,Ledger,Statistics}Tests.swift`。

**Interfaces:** `ReuseQuery.search(_ text: String) async throws -> ReuseResults`、`FoodSpec.draft(on day: Day) -> FoodDraft` 签名不变。`FoodSpec.HistoryID` 使用名称 UTF-8 字节、`Int64?` 热量、`FoodCategory?` 分类。模板管理仍按 ID 编辑。

- [x] **写失败测试。** `ReuseQueryTests.nameOnlySearch` 给旧行独立份量 `500ml`、另一笔名称「牛奶500ml」，搜 `500ml` 只得后者。`historyRowIdentity`（R2）用两种编码的 Café 各一笔未知，再给预组字符版本加 0、150 和分类为饮料的 150，其余不设分类。断言 `#expect(rows.count == 5 && Set(rows.map(\.historyID)).count == 5)`，逐行核对复用值；重复同项仍逐笔求和。
- [x] **补界面断言。** `testManageTemplates` 中 `XCTAssertFalse(app.textFields["template.portion"].exists)`；`testContinuousEntry` 以「牛奶250ml」为名称，展开、填写、收起「更多信息」后再展开核对原值。
- [x] **红灯：** `check T/ReuseQueryTests T/TemplateTests U/TemplateTests`，旧查询命中份量或模板表单仍有 `template.portion`。
- [x] **改查询和复制。** 只按名称做原文或忽略空白的包含匹配，保留 `%`、`_` 字面含义。历史分组、模板遮蔽及写入查重同用名称原值、热量、分类，空值用 `IS` 比较。常用按加入顺序，历史按 `MAX(created_at) DESC`。复制不带份量、备注、原日期或 ID；已有份量列留存，新插入写 `NULL`，更新不擦除旧列，不批量拼接名称。
- [x] **改界面。** 新建、调整和编辑共用 `food.more`，默认收起分类与备注；展开再收起不丢值。删除首页、复用、模板管理、统计展开中的份量控件和占位，首页每笔只留名称和热量。复用行保留 `template.row`、`history.row` 和独立 `＋`，分类不同可区分。写入失败不再拼份量。
- [x] **复验：** `check T/ReuseQueryTests T/TemplateTests U/TemplateTests` 后全量回归。旧份量搜索、编辑用例改查名称中的「250ml / 500ml」；保留只改本次、模板增删不改摄入、同项模板优先、统计只读。复盘验证新笔 `portion` 为显式空值。

### Task 4: UX04 · 两层弹框、锁定日期和连续写入

**Files:** 改 `A/Daily/LedgerView.swift`、`A/App/LedgerSession.swift`、`A/Food/{FoodEntryView,FoodEntryModel,FoodForm}.swift`；测试改 `T/{LedgerSession,FoodEntryModel}Tests.swift`、`U/TestApp.swift`、`U/{ContinuousEntry,Calendar,Ledger,Template,DaySettings,Statistics}Tests.swift`。

**Interfaces:** `LedgerSession.beginEntry()` 冻结 `entryDay: Day?`，`finishEntry()` 幂等结束；`FoodEntryModel.enqueue(_ draft: FoodDraft)` 与 `formSubmission() -> FoodSubmission` 沿用同一队列。保留 `entry.search`、`food.new`、`food.cancel`、`food.save`，第一层新增 `entry.close`。

- [x] **写失败测试。** `testDismissWithoutSaving` 验证打开不弹键盘，空搜索、输入后分别 `×` / 下滑，`XCTAssertTrue(app.buttons["food.open"].isHittable)` 且零笔。`testDiscardSecondLayer` 验证两种取消都保留「牛奶」，提交后 `XCTAssertFalse(app.textFields["food.name"].exists)`、仍可搜索。`LedgerSessionTests.rolloverSelection` 增加连续两笔跨午夜仍写初始日。
- [x] **红灯：** `check U/ContinuousEntryTests T/LedgerSessionTests`，旧导航没有 `entry.close`，录入页仍能选日。
- [x] **改会话与展示。** 入口改为 `.sheet`，首层 `.presentationDetents([.fraction(0.85)])`，每次打开独立模型。`×` 与手势同走 `finishEntry()`；移除「完成」、合计、差额和录入日期，包括非今天提示。两层都取打开日；录入中 `select(_:)` 不再改变该日，`didWrite(on:)` 仍使快照失效。关闭后首页显示本次所选日，重开无旧搜索词。首页编辑模式单独保留改日、原 ID、确认删除。
- [x] **串起第二层。** 空词「＋ 新建饮食」聚焦名称，有词「＋ 新建『牛奶』」带入原词并聚焦热量。点主体调整本次，点 `＋` 不开表单。第二层按钮「提交」；取消只丢草稿并保留搜索词。提交或点 `＋` 成功后留在第一层、清空本次词、恢复列表，今天跨级时把等级并入同一条轻提示。保留输入版本、请求序号和 `LedgerWrites` 登记，写入中禁止误关，不以是否已添加判断能否退出。
- [x] **验证竞态。** 用 `latestInputWins` 和 `latestSavePreservesNewInput`（R1）用现有 continuation 拉住 A，输入 B 再回 A 后放行，`#expect(model.query == original && model.readError == nil)`。`twoTapsOneForm`、`failedReuseThenForm` 改用 `refreshToday(_:zone:)` 注入跨日，不再从录入页切日。失败时保留输入、提示失败项，去掉 `writeError` 中的日期并同步旧文案断言。保留 `oneSaveOneCommit`、`retryByPhase` 和恢复等候在途写入用例。
- [x] **复验：** `check U/ContinuousEntryTests T/LedgerSessionTests` 后全量回归。替换所有 `entry.done` 和录入页 `entry.known` 的正向依赖，改为关闭后核对 `day.known`。常用 150 连点两次、调整一次 200，重开仍为 `3 笔 / 500`。另测昨天补记、改日取消和删除。

### Task 5: UX05 · 右上角菜单与目标作用域

**Files:** 改 `A/Daily/{LedgerView,CalorieSummaryView,DaySettings,DaySettingsView}.swift`、`T/DaySettingsTests.swift`、`U/{DaySettings,Calendar,Statistics}Tests.swift`。

**Interfaces:** 在 `DaySettings.swift` 定义 `DaySettingsScope`（`.details`、`.defaults`）；`DayPanel` 持有所选快照和 `scope`。`DaySettingsDraft.changes(for scope: DaySettingsScope) throws -> [DayChange]`；沿用 `DayRepository.apply(_:on:today:)`、`preview(today:)`。

- [x] **写失败测试。** `testMoreMenuTargets` 核对 `ledger.more` 菜单顺序和两个互斥表单，首页 `XCTAssertFalse(app.buttons["goal.open"].exists)`。`defaultEffectiveDay`（R3）用 17 日选日、18 日打开、19 日保存，17 日单日 1,800 不变，`#expect(d18.defaults == nil && d19.defaults?.target == 2000)`，分别用 18、19 日作读取时的今天。
- [x] **红灯：** `check U/DaySettingsTests T/DaySettingsTests`，当前首页仍有设目标入口和独立详情按钮。
- [x] **拆分保存范围。** 详情只写备注、睡眠、运动、单日目标和计入状态；默认页只写默认目标和差值。隐藏字段不校验、不保存；保留选日分级预览，标明默认规则从保存当天起生效。清空单日跟随该日规则。
- [x] **调整入口。** `ledger.more` 顺序为「每日详情 / 热量统计 / 数据管理 / 其他设置」，`day.details` 移入菜单，`settings.other` 子菜单内设「热量目标」`goal.open`。汇总去掉按钮和点击手势，选中日有备注时在 `⋯` 和月历保留标记。
- [x] **复验：** `check U/DaySettingsTests T/DaySettingsTests` 后全量回归。原 `changes()` 用例按作用域拆分；详情、统计共用计入值，保存或取消默认页均不改当日备注。首次启用目标缺差值仍报错。

### Task 6: UX06 · SQLite v4：每天一个数值，保留已有晨晚重

**Files:** 改 `A/Storage/Migrations.swift`、`T/StorageTests.swift`。本项只放开合法存储，不开放新的 App 写入路径。

**Interfaces:** `Migrations.make() -> DatabaseMigrator` 在 `v3` 后注册 `v4`，由 `private static func allowDailyWeight(_ db: Database) throws` 完成单事务迁移。

- [x] **写失败测试。** `dailyWeightSlots` 在空日写 `NULL` 应成功；`#expect(throws: DatabaseError.self) { try weigh(nil) }` 覆盖第二笔。R4 参数化测试晨/晚先写、无标签先写、修改日期、撤销软删除；重复同标签和任意混存均拒绝，晨晚各一笔通过。
- [x] **红灯：** `check T/StorageTests`，旧库空日首次写 `NULL` 触发 `NOT NULL`。
- [x] **实现迁移。** 不改 v1–v3。重建 `weight_entries`，七列顺序、日期与克数约束不变，标签仅允许 `NULL / morning / night`。复制全部行（含已删、ID 与时间戳），替换旧表。无标签同时占两个名额，不能只依赖 `(record_date, tag_code)` 唯一约束：

```sql
CREATE UNIQUE INDEX weight_morning ON weight_entries(record_date)
 WHERE deleted_at IS NULL AND (tag_code IS NULL OR tag_code='morning');
CREATE UNIQUE INDEX weight_night ON weight_entries(record_date)
 WHERE deleted_at IS NULL AND (tag_code IS NULL OR tag_code='night');
```

- [x] **验证升级。** `upgradeFromV3`：用另一张表上的同名索引制造冲突，失败后原表及版本仍在 v3，解除冲突重试成功；核对六表所有行和 `restore_state.file_id`。更新新装索引集合和版本断言；v2 的非空断言在 `upTo: "v2"` 检查，不移除早期升级失败测试。
- [x] **复验：** `check T/StorageTests` 后全量回归，确认新装、从 v3 升级及重开后均执行相同约束。

### Task 7: UX07 · 让同一份体重通过备份、恢复、回退及复盘

**Files:** 将 `A/Transfer/BackupV1.swift` 改名为 `A/Transfer/LedgerBackup.swift`；改 `A/Transfer/{BackupValidation,BackupCodec,BackupModel,RestoreService,RestoreView,SafetyCopy,ReviewReport,ReviewExport}.swift`、`A/Weight/{WeightEntry,WeightRepository,WeightFormView}.swift`。测试改 `T/{Backup,BackupModel,Restore,RestoreModel,SafetyCopy,ReviewExport}Tests.swift`，保留 `T/Fixtures/{backup-v1,notion-v1}.json` 原件。

**Interfaces:** `WeightEntry.tag: WeightTag?`。单一内存类型 `LedgerBackup` 取代 `BackupV1`，`static func decode(_ data: Data) throws -> LedgerBackup`、`func encoded() throws -> Data`。完整备份和复盘各自输出 `version: 2`，前者 `weights[].tagCode`，后者 `weights[].tag`，无标签显式 `null`。

- [x] **写失败测试。** `untaggedRoundTrip` 用 SQL 在独立日期加 65,350 克空标签，导出验证 `#expect(row["tagCode"] is NSNull)`；复盘 `#expect(weight["tag"] is NSNull && weight["weightKg"] as? Double == 65.35)`。保留其他日期的双标签和未知/零热量。
- [x] **红灯：** `check T/BackupTests T/ReviewExportTests T/RestoreTests`，旧校验或解码拒绝空标签。
- [x] **实现同一套读写。** 数据库区分空值和未知枚举；清除视图与复盘对 `.tag` 必非空的假设，复盘用已有 `@ExplicitNull`。统一更新类型引用。完整备份只给体重行放开空标签，用与 UX06 相同的两个名额按日查重；不放宽偏好、UUID、数值、键集合及类型检查。`BackupCodec.capture`、试装、回读、回退共用此模型。
- [x] **保持现有输入可检验。** 新写只出 v2；现有 v1 虚构备份、Notion 转换结果及安全副本沿用同一解析器，v1 仍拒绝空标签，未支持版本拒绝，不建第二套读写或转换服务。把拒绝版本样本改成 3，按独立预期比较 v2 输出；不能修改 v1 样例来冒充 v2 成功。
- [x] **验证回退。** `RestoreTests.dailyWeightRollback` 用 `prepare(.file(external)) → replace(with:) → reopen → prepare(.safety) → replace(with:)` 比较 `sameLedger(as:)`；R4 混存文件在预览前被拒，原账本、旧副本引用不变。`notionFixtureRestores` 继续验证虚构 v1 输入，不能据此推断真实旧文件可用。
- [x] **复验：** `check T/BackupTests T/ReviewExportTests T/RestoreTests` 后全量回归。再运行 `python3 -B -m unittest discover -s tools/notion -p 'test_*.py'`，须执行非零项且 `OK`；不调用真实采集。

### Task 8: UX08 · 体重一行直接录改

**Files:** 新建 `A/Weight/WeightEditModel.swift`、`T/WeightEditModelTests.swift`；改 `A/Weight/{WeightEntry,WeightRepository,WeightFormView}.swift`、`A/Daily/{DayRepository,LedgerView,DaySettingsView}.swift`、`T/{Weight,StatisticsModel,BackupModel,ReviewExport}Tests.swift` 和 `U/WeightTests.swift`。

**Interfaces:** `DaySnapshot.primaryWeight: WeightEntry?`；`WeightRepository.save(day: Day, grams: Int64, expected: WeightEntry?) async throws -> WeightEntry`。`@MainActor @Observable WeightEditModel` 由 `init(snapshot: DaySnapshot, load: @escaping (Day) async throws -> DaySnapshot)` 初始化；`select(_ day: Day) async` 刷新 `expected`、`kilograms` 和 `canSave`。

- [x] **写失败测试。** `testSingleDailyWeight`：首录 65.2，再填 65.35 后取消仍为 65.2；再保存无确认窗，重启 `XCTAssertEqual(open.value as? String, "65.35 kg")`。`dailyEdit` 断言 `#expect(saved.id == first.id && saved.tag == nil && saved.grams == 65350)`。
- [x] **红灯：** `check U/WeightTests T/WeightTests`，旧界面显示标签并要求确认，不能直接带值修改。
- [x] **实现读写。** 单笔直接取，历史两笔选晨重，每日详情只读列出原标签和值。写事务复读同一日主记录，与 `expected` 比较完整原值。两者均无才插入 `NULL`；相同才按原 ID 更新克数和修改时间，标签不变。不同或消失抛 `Failure.changed`，提示重读，不自动重试。移除 `WeightSave.confirm`、旧标签写入接口和快照默认标签依赖，保留偏好存储。旧晨晚样本改由测试 SQL 准备。
- [x] **接入视图。** 将原体重读数原位替换成一行 `weight.open`，值为「点击记录」或数值加 kg；移除底部「记体重」，整体排序在 UX09 完成。点开带原值、聚焦数字键盘，不显示标签及覆盖窗，沿用 `WeightEntry.parseGrams(_:)`。月历切到已有值的日期先读再带入；空日只延续手动输入，不复制原日预填。切日读取中禁存，失败不冒充空日。保存通过原写入队列，成功后 `session.didWrite(on:)`。
- [x] **验证旧请求和冲突。** `latestSelectionWins`（R5）用 continuation 倒序恢复 A → B → A，`#expect(model.expected == latestA && model.canSave)`。`staleEdit` 换成同值新 ID 后 `await #expect(throws: WeightRepository.Failure.changed) { try await repo.save(day: day, grams: 65350, expected: old) }`。
- [x] **复验：** `check T/WeightEditModelTests T/WeightTests U/WeightTests` 后全量回归。核对只有晚重、晨晚并存、取消和三位小数拒绝。

### Task 9: UX09 · 最终首页、统一月历和交付核对

**Files:** 改 `A/Daily/{LedgerView,DayBar,CalorieSummaryView}.swift`、`U/TestApp.swift`、`U/{Ledger,Calendar,ContinuousEntry,Weight,DaySettings}Tests.swift`。验收后同步 `docs/current/{requirements,architecture,data-model}.md`、`docs/README.md` 及本轮 Spec、Plan。

**Interfaces:** 保留 `day.date`、`draft.date`、`weight.date` 和 `calendar.<YYYY-MM-DD>`；日期按钮的辅助功能值为 ISO 日期。`TestApp.selectDay(_ iso: String, in app: XCUIApplication, context: String = "day")` 从对应日期栏选日。`CalorieSummaryView(summary: DaySummary)` 只读，不再需要紧凑版或目标回调。

- [x] **写失败测试。** `testHomeOrderAndLongDay` 从 20 笔日切空日再切回，断言 `XCTAssertLessThan(total.frame.minY, weight.frame.minY)`、`XCTAssertLessThan(weight.frame.minY, firstRow.frame.minY)`，滚到底 `food.open` 仍可点；`testPartialThenZero` 设目标 1,800、差值 400，记 300、150 和未知，`day.known == "450"`，补 0 后剩余 `1,350`。
- [x] **红灯：** `check U/LedgerTests U/CalendarTests`，旧首页明细在汇总前或仍有日箭头。
- [x] **排版与选日。** 日期标题和日期按钮合为一行，右侧 `⋯`；移除共用日期栏左右日箭头，不动月历月份与统计翻页。按 Spec §2 把汇总、体重移到明细前，换日回到汇总。`DaySummary` 无已知值显示「—」，缺项显示已知合计和笔数不显示差额；无目标不显示进度或差额，无差值不分级，不加百分比。更新测试中原 `previous / next` 和独立「昨天」标题的依赖，保留翻月取消、回今天、备注标记、编辑改日和重启断言。
- [x] **复验并交付。** `check U/LedgerTests U/CalendarTests` 后全量回归。对照已确认原型复核键盘遮挡、空日、长名称、滑动和连记；检查无新增布局警告。核对下表，逐项记录运行环境、结果与未测边界，不能把模拟器通过写成真机通过。
- [x] **验收结束后再归档。** 先同步 `docs/current/` 的有效规则与实际代码状态，再按结束月份将 Spec 和计划移入 `docs/archive/YYYY-MM/`，修正相对链接和入口。每份 current 文档不超过 300 行；不写真实记录、凭据或私有路径。未通过的任务保持未勾选，不提前封存。

## Spec §7 覆盖索引

| 验收行（按原顺序） | 主要核对点 | 责任任务 |
| --- | --- | --- |
| 1–3 | 空日与长列表、缺项转零、昨日与今天设置分离 | UX01、05、09 |
| 4–6 | 零笔退出、数字作名称、取消保词和提交清词 | UX01、02、04 |
| 7–9 | 连记 500、跨日与改日、模板优先和去重 | UX03、04、09 |
| 10 | 单日体重、取消、重启及历史晨晚值 | UX06、08 |
| 11 | 乱序、写失败和只重读 | UX04、08 |
| 12 | 新格式空标签、非法组合、重开与回退 | UX06、07 |

## 实际验收（2026-12-20）

Xcode 27.3，固定一台 iPhone 17（iOS 26.5）模拟器。每项先复现缺口、定向复测，再以 `Testing` 全量回归。下表为各阶段最终运行结果，非累加用例数。

| 任务 | 单元/集成 + 界面 | 核对结果 |
| --- | --- | --- |
| UX02 | 88 + 23 | 空名称即使填 0 也不能提交，数字名称不推断热量。 |
| UX03 | 88 + 23 | 忽略旧份量、保留旧列。修正折叠组覆盖分类与备注的辅助功能标识。 |
| UX04 | 88 + 25 | 验证实际从拖动条下滑、空手退出、二层取消、跨日与连续添加。 |
| UX05 | 89 + 26 | 默认目标和单日目标分开保存，隐藏字段不再串写。 |
| UX06 | 91 + 26 | v4 迁移中断可回滚；九种标签组合和有效行约束通过。 |
| UX07 | 94 + 26 | 修正旧代码把空标签读作非空字符串的问题。v2 往返、回退、非法混存和虚构 v1 输入通过。 |
| UX08 | 97 + 26 | 修正失焦时将预填原值当手动草稿带到空白日的问题；过期请求和编辑均受控。 |
| UX09 | 98 + 28 | 20 笔日切换、缺项补零、长名称、目标差额通过。核对了模拟器首页截图；补齐搜索空态、同名同热量的分类区分及复盘体重文案。 |

最终 **126/126** 通过。Debug 模拟器构建通过，仍有未使用 AppIntents 的元数据提取跳过提示。SwiftLint 严格检查 91 份 Swift 文件通过，Python 离线测试 31 项通过。自查，未委派独立评审。只操作虚构数据、隔离库和同一台模拟器；跨午夜用受控时钟验证。未运行 iOS 17、真机、TestFlight 或正式覆盖，未检查真实旧文件。
