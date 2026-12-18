# 计划 01｜工程基础与饮食记录 Implementation Plan

> **已封存。** 此文记录计划 01 的实施与验证，不是待执行任务。后续工作从[文档入口](../../README.md)继续。

**Goal:** 交付第一个离线可用的 iPhone App，手动记一笔饮食后重启仍能找到；改到昨天时今天扣除这一笔、昨天只增加一次，删除后不再出现。

**Architecture:** 单个 Xcode 工程，同一 GRDB 写队列负责迁移与业务事务。在同一读事务中取得所选日的有效明细、详情和历史规则，用纯 Swift 计算热量；SwiftUI 通过 Observation 消费同一份结果。首页跟随日期、录入页所选日和表单草稿分开管理。

**Tech Stack:** iOS 17、Swift 6、SwiftUI、Observation、SQLite + GRDB、Swift Testing、XCUIAutomation。

**Spec:** [计划 01 设计规格（已确认）](./2026-12-18-ios-01-food-log-spec.md) · [产品规则](../../current/requirements.md) · [技术方案](../../current/architecture.md) · [Q111 表结构](../../current/data-model.md) · [蓝印首页](../../../prototypes/blue-ledger.png) · [编辑面板](../../../prototypes/blue-panels.png)

**状态：任务 1–10 已实施、自查并完成模拟器自动验收。** 本文细化[路线图](../../changes/2026-12-18-ios-v1-plan.md)的 T01–T04。按用户选择在原目录的 `feat/ios-01-food-log` 分支实施，基线为 `0d11311`。用户确认真机可启动，要求由助手完成验证后封存、提交。未进行独立评审或真机全流程验收。

## Global Constraints

- 单仓库只建 `apps/ios/`，最低 iOS 17。仅 iPhone、本机离线，不接账号、云服务或 Notion。
- 首次迁移一次建齐六张业务表、44 个字段及 Q111 约束和索引。建表、创建索引与初始化偏好在同一迁移事务中完成。失败不可删库重建。
- 归属日用有效公历日期 `YYYY-MM-DD`，操作时间为 UTC 毫秒。名称或本次热量至少填一项；`NULL` 不等于 `0`。不解析名称，不按份量推算热量，不采集进食时分。
- 新安装没有目标，也没有演示数据。不开放搜索、模板、快捷记、撤销、跨级提醒、月历、目标设置、体重、每日详情、统计页或文件交换。目标与平均值只通过隔离数据验证。
- 单测与界面测试均不能打开日常库。每例独立目录；仅同一界面用例跨进程复用目录。测试值均为虚构数据。

## Review Focus

1. 写入尚未完成时连点保存，或已提交后刷新失败：一次提交最多写一笔，刷新重试只读（任务 8）。
2. 快速切日 A → B → A，第一次 A 的查询最后返回：不能覆盖最新结果或报出旧错误（任务 7）。
3. 主动查看明天，跨两次午夜，或录到一半隔夜返回：不能把固定日期误当作跟随今天（任务 7）。
4. 只填空白、粘贴超范围整数、两笔合法大数相加：不截断、不溢出、不把空值当零（任务 3、5）。
5. 测试启动参数丢失或非法：明确失败且不回退至日常库；不同测试不能串数据（任务 1、9）。

---

## 交付顺序与文件地图

下列均为**实施时新建**的文件。`P/` = `apps/ios/`，`A/` = `apps/ios/CalorieNote/`，`T/` = `apps/ios/CalorieNoteTests/`，`U/` = `apps/ios/CalorieNoteUITests/`。花括号展开为同目录的独立文件。首次列出为新建，后续修改标「改」。

| 路线图 | 任务 | 代码职责 | 可核对的结果 |
| --- | --- | --- | --- |
| T01 | 1 → 2 | `P/CalorieNote.xcodeproj`、`A/App/`、`A/Storage/`：启动环境、隔离路径、打开及迁移 | 空库安全启动，失败可重试，重开不丢数据 |
| T02 | 3 → 4 | `A/Shared/`、`A/Food/`：日期、草稿校验、按 ID 读写 | 重复摄入独立，编辑和删除不影响其他笔 |
| T03 | 5 → 6 | `A/Calories/`、`A/Daily/DayRepository.swift`：纯计算、同一快照读数 | 缺项、目标、平均和跨日移动可复算 |
| T04 | 7 → 8 → 9 → 10 | `A/App/LedgerSession.swift`、`A/Daily/`、`A/Food/`：选日、提交、蓝印首页与表单 | 模拟器完成记账、重启、改日、删除 |

## 执行与验证约定

- 先核对 `git status --short --branch -uall`，保留已有改动。2026-12-18 核对 Xcode 27.3，首次初始化状态检查通过，能列出 iOS 26.2、26.4、26.5、27.0 的 iPhone 模拟器，未列出 iOS 17。本次验证环境和结果见文末。缺组件、需要安装或改签名时停止并报告，不自行处理。
- 依赖选择：Swift Package Manager 精确锁定 [GRDB 7.12.1](https://github.com/groue/GRDB.swift/releases/tag/v7.12.1) 的 `GRDB` 产品。2026-12-18 核对[包清单](https://github.com/groue/GRDB.swift/blob/v7.12.1/Package.swift)要求 Swift tools 6.1、最低 iOS 13；本工程仍为 iOS 17。本机已解析并锁定该版本。
- 工程建立后，在仓库根目录的 Bash 中设置 `SIM_ID` 为已选 iPhone 模拟器标识，定义下列函数。`Testing` 是任务 1 新建的配置；不把设备编号写进仓库。

```bash
run01() {
  case "${1-}" in
    unit) set -- -only-testing:CalorieNoteTests ;;
    ui)   set -- -only-testing:CalorieNoteUITests ;;
    all)  set -- ;;
    *)    return 2 ;;
  esac
  xcodebuild -project apps/ios/CalorieNote.xcodeproj -scheme CalorieNote \
    -configuration Testing -destination "platform=iOS Simulator,id=${SIM_ID:?请选择 iPhone 模拟器}" \
    "$@" test
}
```

- 每项按「写测试 → 见红 → 最小实现 → 见绿 → 重构复测」执行。下面给出测试名、输入及核心断言片段；同项有多个用例时逐个重复此循环。先补可编译的最小声明，让断言因缺少行为失败；编译、环境、依赖错误或零用例均不算红灯。
- 绿灯要求列出的测试确实执行、零失败、`** TEST SUCCEEDED **`。每项最后检查差异与测试记录，独立作为评审点；重构后重跑同一命令。未获授权不执行 Git 提交。实现与 Spec 不符时先停下说明差异。

## T01 · 工程与数据库

### Task 1｜工程可测试，日常库和测试库分离

**Files:** `P/CalorieNote.xcodeproj/{project.pbxproj,xcshareddata/xcschemes/CalorieNote.xcscheme,project.xcworkspace/xcshareddata/swiftpm/Package.resolved}`、`A/App/CalorieNoteApp.swift`、`A/Storage/StoreLocation.swift`；测试 `T/StoreLocationTests.swift`。

**Interfaces:** 输入系统应用支持目录与测试运行标识；输出 `StoreLocation.url(root: URL, testID: String?) throws -> URL`。启动入口只负责解析环境和组装依赖。

- [x] 建单一 SwiftUI 工程、共享 `CalorieNote` scheme，加入 `CalorieNoteTests` 与 `CalorieNoteUITests`。复制 Debug 为 `Testing`，Test 动作使用该配置和独立 App bundle ID，定义 `CALORIE_TESTING`；Run 使用 Debug。单测无宿主，直接加入非界面的被测源文件，不编译 `@main`；UI 测试只通过应用操作。
- [x] 给 App 和单测 target 加入 `https://github.com/groue/GRDB.swift.git`，核对解析文件为 `7.12.1`。非界面类型默认不隔离到主线程，UI 状态显式 `@MainActor`。
- [x] 写 `testStoreNeverFallsBack`：同一 UUID 得同一路径，`#expect(first != other && first != daily)`；缺失、空值和 `../db` 均 `#expect(throws: Error.self) { try StoreLocation.url(root: root, testID: bad) }`。用测试临时目录作为 `root`。
- [x] `run01 unit` → 红：测试配置缺 ID 仍返回日常路径或不同 ID 共用路径。
- [x] 实现 `StoreLocation.url`：Testing 只接受 UUID，返回 `root/UITests/<UUID>/ledger.sqlite`；非测试构建忽略测试参数，返回 `root/ledger.sqlite`。UI 测试从 `CALORIE_TEST_ID` 传值；路径校验通过后才允许创建目录。
- [x] `run01 unit` → 绿；确认没有启动日常 App 宿主，检查两个测试 target 均已加入 scheme。此后每项新增的非视图 Swift 源文件（含会话和提交模型）均同时加入 App 和无宿主单测 target。

### Task 2｜六表原子迁移、重开和回滚

**Files:** `A/Storage/{AppDatabase,Migrations}.swift`、`A/Shared/Codes.swift`；改 `A/App/CalorieNoteApp.swift`；测试 `T/{TestDatabase,StorageTests}.swift`。

**Interfaces:** 消费任务 1 的 URL；`AppDatabase.open(at: URL) throws -> DatabaseQueue`，`Migrations.make() -> DatabaseMigrator`，`Migrations.createV1(_ db: Database) throws -> Void`；`TestDatabase` 持有每例独立的临时文件 URL。

- [x] 写 `freshAndReopen`：按 Spec 顺序核对表名、列名、主键及索引，`#expect(counts == [10,9,7,8,5,5])`、`#expect(preferenceIDs == [1] && ruleCount == 0)`；两个标签均为 `morning`，其余业务表为空。写虚构标记，关闭重开后标记仍在。GRDB 迁移元数据不计入业务表。
- [x] 写 `uniqueOnlyWhenActive`：模板四项全同或同序号、同日同非空体重标签分别触发 `#expect(throws: DatabaseError.self) { try db.execute(sql: conflictingInsert) }`；不同序号的未知与 0 模板可并存。晨、晚、两笔无标签 `#expect(activeWeights == 4)`，跨日、软删后再加均成功。
- [x] 写 `migrationRollsBack`：测试专用 migrator 在同一迁移闭包调用 `createV1`，核对偏好已写入后主动抛错。只接受该注入错误，检查 `#expect(businessTableCount == 0)`；正常重试只有一行偏好。已有库另用失败的下一版本验证 `#expect(after == before)`，不向正式迁移添加故障开关。
- [x] `run01 unit` → 红：缺表、误放过冲突或出现部分迁移。
- [x] 在 `Codes.swift` 定义 `StatsMode` 的 `auto/include/exclude` 和 `FoodCategory`。按 Q98 顺序给正餐、水果、零食、饮料、聚会、夜宵、正餐-加餐、牛奶映射 `meal/fruit/snack/drink/party/late_night/extra_meal/milk`；测试枚举与 v1 固定值域一致，后续改枚举不得改写旧迁移。
- [x] 在 `Migrations.swift` 用一个 `registerMigration("v1")` 执行 Q111 全部 DDL 和偏好初始化。按[GRDB 迁移事务](https://github.com/groue/GRDB.swift/blob/v7.12.1/GRDB/Migration/Migration.swift)执行，不嵌套事务。两个标签初值均为 `morning`，不插入规则。逐表落实类型、非空及值域约束。
- [x] 核对五个显式索引：有效饮食日期/创建时间倒序/ID 倒序，有名有效饮食四字段非唯一，模板有效顺序唯一、有效四项表达式唯一，体重有效且非空标签日期组合唯一。模板比较才把空份量/分类映射为空串、未知热量映射为 `-1`。
- [x] `AppDatabase.open` 打开队列，仅执行尚未应用的迁移，成功才交给 App。失败时显示错误与重试，不删库、不降级到内存库。`run01 unit` → 绿；确认重试不会再插入第二份偏好。

## T02 · 一笔饮食的保存与更正

### Task 3｜有效公历日与不丢原文的草稿

**Files:** `A/Shared/Day.swift`、`A/Food/FoodDraft.swift`；测试 `T/{DayTests,FoodDraftTests}.swift`。

**Interfaces:** `Day` 可比较，提供 `init(_ iso: String) throws`、`iso: String`、`local(_ instant: Date, zone: TimeZone) -> Day`、`adding(days: Int) throws -> Day`。`FoodDraft.init(day: Day)` 创建空草稿；草稿可比较，保存 `day`、原始 `name/kcalText/portion/note: String` 及 `category: FoodCategory?`；`validated() throws -> FoodValues` 输出同日及可空名称、份量、分类、备注和 `kcal: Int64?`。

- [x] 写 `civilDay`：`#expect(try leap.adding(days: 1).iso == "2024-03-01")`，拒绝 `2025-02-29` 和 `2026-2-3`。同一跨年瞬间在两个时区取到不同本地日期，原 `Day.iso` 不变；夏令时切换前后仍只前进一个公历日。
- [x] 写 `draftValidation`：只填空格和份量不通过；空名加 `0` 得 `#expect(v.name == nil && v.kcal == 0)`；「牛奶 500ml」只填名称，`#expect(v.portion == nil && v.kcal == nil)`。拒绝 `-1`、`1.5`、`9223372036854775808`；改为「半碗」不改变 150。
- [x] `run01 unit` → 红：非法日期被归一化、空白名被接受或未知被写为零。
- [x] 用公历年月日往返校验和补零编码实现 `Day`，按日历加天而非加 86400 秒。草稿沿用任务 2 的分类编码，界面显示中文。
- [x] 实现 `FoodDraft.validated()`：纯空白可选文本转 `nil`，保留非空原文；热量非空时校验十进制整数字符和范围再转换，校验名称或热量至少一项。`run01 unit` → 绿。

### Task 4｜独立写入、稳定排序、改日和软删除

**Files:** `A/Food/{FoodEntry,FoodRepository}.swift`；改 `A/Food/FoodDraft.swift`；测试 `T/FoodRepositoryTests.swift`。

**Interfaces:** `FoodEntry` 含 `id: UUID`、`values: FoodValues`、`createdAt/updatedAt: Int64`；`FoodDraft.init(entry: FoodEntry)` 还原可编辑值。`FoodRepository.init(queue: DatabaseQueue, now: @escaping @Sendable () -> Int64, nextID: @escaping @Sendable () -> UUID)`；`save(_ draft: FoodDraft, id: UUID?) async throws -> FoodEntry`、`delete(_ id: UUID) async throws -> Void`、`entries(on: Day, db: Database) throws -> [FoodEntry]`。

- [x] 写 `independentAndSorted`：固定同一毫秒和递增 ID，明天写两笔 150，`#expect(ids == [b.id, a.id])`。先只改第二笔份量，再改为 300；原笔及两条备注不变。编辑第一笔不置顶。
- [x] 写 `moveAndDelete`：只改日后 `#expect(moved.id == b.id && moved.createdAt == b.createdAt)`，内容和备注保留；删除后重开 `#expect(visible.isEmpty && tombstoneCount == 1)`；再修改该 ID 必须失败，不重建。
- [x] `run01 unit` → 红：重复摄入被合并、改日换 ID 或删除仍可见。
- [x] `FoodRepository.swift` 用 `validated()` 的结果和单个 `write` 事务增改；ID 为空才新增，UUID 明确编码为 TEXT。编辑和软删只匹配有效 ID，要求恰好影响一行；初始两个时间戳相等，修改业务字段时保留 `created_at`、更新 `updated_at`，删除另写 `deleted_at`。不自动创建详情、模板或规则。
- [x] `entries(on:db:)` 只读传入连接，过滤删除行，按 `created_at DESC, id DESC`。`run01 unit` → 绿；核对空详情也可保存、失败无半笔。

## T03 · 共享热量规则与日查询

### Task 5｜日反馈和平均值独立计算

**Files:** `A/Calories/{DaySummary,CalorieEngine}.swift`；测试 `T/CalorieEngineTests.swift`。

**Interfaces:** `DayFacts` 含 `day: Day`、`kcals: [Int64?]`、可空 `target/delta: Int64?`、`mode: StatsMode`。`CalorieEngine.evaluate(_ facts: DayFacts, today: Day) -> DaySummary`，返回 `day/target/mode`、`known/balance: Decimal?`、`unknown: Int`、`level: Level?`、`included: Bool`；`average(_ days: [DaySummary]) -> (value: Decimal?, count: Int)`。

- [x] 写 `knownVersusZero`：`[nil] → [nil,0] → [nil,0,150] → [50,0,150]`，`#expect(totals == [nil,0,150,200] && missing == [1,1,1,0])`。空列表无值。两笔 `Int64.max` 的总和 `#expect(k == Decimal(Int64.max) * 2)`。
- [x] 写 `bandsAndBalance`：目标 1800 无差值，摄入 1000、1900、1900 加未知，`#expect(balances == [800,-100,nil] && noDeltaLevels.allSatisfy { $0 == nil })`。目标 2200、差值 600 时，2200/2201/2799/2800 对应 `#expect(levels == [.green,.yellow,.yellow,.red])`；1050 加未知保留绿色但无差额。
- [x] 写 `effectiveDays`：非今天的 2000、2200、0 自动及手动纳入零日，`#expect(means == [2100,1400] && counts == [2,3])`；全未知强制计入仍不增分母。1000/1001 日均 1000.5；零天为 `nil`。今天正值自动不计，手动计入则算一天；明天正值自动计入。换日后自动重判，手动排除不变且日合计不变。
- [x] `run01 unit` → 红：边界、未知项或有效天数不符。
- [x] 在 `CalorieEngine` 先把各已知值转 `Decimal` 再求和，空集合不补零。目标与已知都存在且无缺项才算目标减合计；有 `K/T/D` 时按 `K ≤ T`、`T < K < T + D`、`K ≥ T + D` 分级，比较前转换为 `Decimal`。`auto` 要求非今天且有正值，`include` 要求有已知值，`exclude` 始终不计；与目标无关。均值只除以 `included` 天数。`run01 unit` → 绿。

### Task 6｜同一读快照核对目标版本、明细和两天合计

**Files:** `A/Daily/DayRepository.swift`；测试 `T/DayRepositoryTests.swift`。

**Interfaces:** 使用任务 4 的 `entries(on:db:)` 和任务 5 的 `evaluate`。`DayRepository.init(queue: DatabaseQueue, food: FoodRepository)`、`load(_ day: Day, today: Day) async throws -> DaySnapshot`；`DaySnapshot` 只含 `entries: [FoodEntry]` 和 `summary: DaySummary`。

- [x] 写 `ruleHistory`：周一 2200/600、周三关闭保留差值、周四单日 2500、周六重启 2000/400；`#expect(targets == [2200,2200,nil,2500,nil,2000])`。周四 3100 为红；周一之前单设 1800 不得借周一差值。无详情时模式自动。
- [x] 写 `moveRepricesBothDays`：两天各用不同目标、备注和模式。把今天唯一的 600 移到昨天原有的 2200，昨天目标 2200、差值 600；`#expect(old.known == nil && new.known == 2800 && new.level == .red)`，两天设置完全不变。再测明天两笔 150 改份量、改热量、删除后的 `#expect(totals == [300,300,450,150])`。
- [x] `run01 unit` → 红：关闭记录被跳过或移出日仍计入旧值。
- [x] 在一次 `read` 里查有效明细、当日详情及 `effective_date <= ? ORDER BY effective_date DESC LIMIT 1`，不能先过滤空目标。仅覆盖目标，不覆盖差值；从同批明细生成 `kcals`，不给页面第二套算法。`run01 unit` → 绿。

## T04 · 蓝印首页与手动录入

### Task 7｜跨天、切日与过期查询

**Files:** `A/App/LedgerSession.swift`；测试 `T/LedgerSessionTests.swift`。

**Interfaces:** `@MainActor @Observable` 的 `LedgerSession.init(today: Day, load: @escaping (Day, Day) async throws -> DaySnapshot)`。提供 `today/homeDay: Day`、`entryDay: Day?`、`selectedDay: Day`、`snapshot: DaySnapshot?`、`readError: String?`、`revision: Int`；`select(_ day: Day)`、`beginEntry()`、`finishEntry()`、`refreshToday(_ instant: Date, zone: TimeZone)`、`didWrite(on day: Day?)`、`reload() async`。

- [x] 写 `rolloverSelection`：模拟前台跨年、23:00 退后台到 08:00 返回。`#expect(follow.homeDay == newToday && pinned.homeDay == chosen)`；固定的明天跨两次午夜仍为原日。新建和编辑草稿保留原日期与名称，录入页不自动改日。
- [x] 写 `latestReadWins`：用可控延迟依次请求 A/B/A，最后一个 A 先返回，先前 A 成功、B 失败都不得覆盖它；`#expect(session.snapshot?.summary.known == 600 && session.readError == nil)`。
- [x] `run01 unit` → 红：日期被重置或旧结果覆盖新结果。
- [x] 首页区分跟随和固定，冷启动跟随。主动选今天恢复跟随，选其他日则固定。进入录入页复制日期，退出沿用最终所选日；表单单独持有草稿。
- [x] `selectedDay` 取 `entryDay ?? homeDay`。每次换日、写入或刷新令旧请求失效，`reload()` 用递增序号校验成功和错误，切到别日不显示上日数字。`didWrite` 仅在提交后更新选日与版本，删除传 `nil` 保留当前日。`run01 unit` → 绿。

### Task 8｜提交只执行一次，区分写失败与读失败

**Files:** `A/Food/FoodSubmission.swift`；测试 `T/FoodSubmissionTests.swift`。

**Interfaces:** `FoodChange.save(FoodDraft, id: UUID?)`、`.delete(UUID)`；`@MainActor @Observable` 的 `FoodSubmission.init(perform: @escaping (FoodChange) async throws -> Day?)`，`submit(_ change: FoodChange, onCommitted: (Day?) -> Void) async`。`perform` 调用任务 4 的写入，保存返回 `entry.values.day`，删除返回 `nil`；写入失败抛错。用 `isSubmitting: Bool` 和 `writeError: String?` 表达提交状态。

- [x] 写 `oneSaveOneCommit`：挂起首个请求再点一次，放行后 `#expect(writeCount == 1 && commits == 1)`；一次完成后再明确新建同样内容允许第二笔。
- [x] 写 `retryByPhase`：写失败 `#expect(commits == 0 && draft == original)`；重试提交成功后让刷新失败，再调用 `reload()`，`#expect(successfulWrites == 1 && readAttempts == 2)`。删除失败不关闭编辑页。
- [x] `run01 unit` → 红：重复回调、丢草稿或重读导致再写。
- [x] `submit` 在首次挂起前设 `isSubmitting`，互斥保存/删除；写失败设置 `writeError` 并解锁。成功仅回调一次并关闭表单，刷新由页面发起；`readError` 的重试按钮只调用 `reload`。`run01 unit` → 绿。

### Task 9｜手动新增、完成和真实进程重启

**Files:** `A/Daily/{LedgerView,DayBar,CalorieSummaryView}.swift`、`A/Food/{FoodEntryView,FoodForm}.swift`；改 `A/App/CalorieNoteApp.swift`；测试 `U/{TestApp,LedgerTests}.swift`。

**Interfaces:** `LedgerView()`、`FoodEntryView()` 共用环境中的 `LedgerSession`。`DayBar(selection: Binding<Day>, today: Day)`、`CalorieSummaryView(summary: DaySummary)`、`FoodForm(draft: FoodDraft, editingID: UUID?, onCommitted: (Day?) -> Void)`。`TestApp.launch(id: UUID) -> XCUIApplication` 设置 `CALORIE_TEST_ID` 后启动。仅在 Testing 构建固定测试时钟，避免重启用例恰遇午夜；换日用任务 7 的注入时钟验证。

- [x] 写 `testCreateAndRelaunch`：空库进入「记饮食 → 新建」，仅填 600，保存后仍在录入页，`XCTAssertEqual(app.staticTexts["entry.known"].label, "600")`。完成后 `terminate()`，同 ID 重启只有一笔「未命名」，`XCTAssertEqual(app.staticTexts["day.known"].label, "600")`。新 ID 重启显示「—」。
- [x] `run01 ui` → 红：应用能打开隔离库，但没有所需入口或重启断言失败。
- [x] App 用同一队列组装两个仓库，注入 `LedgerSession` 和 `FoodSubmission`；每次新开表单清除上次写错误。根视图以选日、今天及版本驱动重读；系统换日、时区变化、恢复前台时刷新今天。
- [x] 用 `NavigationStack` 管录入页，`sheet` 管草稿。写入期间禁用重复提交和关闭，成功调用 `didWrite(on:)` 后仅关闭表单。失败原地提示并保留输入；「完成」和返回都不再次保存。
- [x] 按蓝印实现三列、空日、笔数和底部入口。首页与录入页共用热量显示：「已摄入」/「已知热量」、未填笔数、进度、剩余或超出、「达标 / 轻微偏航 / 特殊场景」。无值「—」、缺名「未命名」、缺热量「未填」。未开放的按钮隐藏。
- [x] `FoodForm` 接日期、名称、热量、份量、可空分类和备注；表单切日只改本地草稿。为测试固定 `food.open`、`food.new`、`food.kcal`、`food.save`、`entry.done`、`entry.known`、`day.known` 和 `food.row.<UUID>`。`run01 all` → 绿。

### Task 10｜编辑改日与二次确认删除

**Files:** 改 `A/Daily/LedgerView.swift`、`A/Food/FoodForm.swift`、`U/LedgerTests.swift`。

**Interfaces:** 点明细用 `FoodDraft(entry:)` 和原 ID 打开任务 9 表单；修改走 `.save`，删除只在确认后走 `.delete`。复用任务 8 回调，不新建第二条写入路径。

- [x] 写 `testMoveCancelAndDelete`：用例自行建立今天 600 并重启；改到昨天取消后今天仍 600，再保存，昨天 600，切回今天 `XCTAssertEqual(app.staticTexts["day.known"].label, "—")`。昨天删除先取消仍为 600，确认后重启再看昨天，`XCTAssertFalse(row.exists)` 且合计「—」。
- [x] `run01 ui` → 红：点明细无编辑或确认行为。
- [x] 区分首页 `day.previous` / `day.next` 和表单 `draft.previous` / `draft.next`；编辑以独立草稿进入，`food.cancel` 不改变原选日。保存后切到归属日，原日再查时不再包含该笔。
- [x] 仅已存条目显示 `food.delete`，二次确认用 `delete.confirm` / `delete.cancel`；取消不写库。测试等待所选日的明细与合计加载完再断言，不以加载中的空白判定删除成功。`run01 all` → 绿。

## 验收与交接

| Spec 场景 | 对应任务 | 复核证据 |
| --- | --- | --- |
| 01、02 | 1、2 | 隔离路径、结构、约束、回滚与重开测试 |
| 03、04 | 4、6、9、10 | ID 与排序、双日重算、重启改日的界面结果 |
| 05、06、07、08 | 3、5、6 | 非法输入、未知和零、目标版本、分级边界、有效天数 |
| 09 | 3、5、7、9 | 可控时钟、跨日、选择与草稿保留 |
| 10 | 2、4、7、8、10 | 迁移中断、删除确认、失败后安全重试 |

**2026-12-18 首轮验证（自查，非独立评审）：** Xcode 27.3，iPhone 17 模拟器，iOS 26.5。Debug、Release 模拟器构建成功。Testing 全量复测：Swift Testing 21 项、XCUIAutomation 3 项，均通过；另核对了 13 笔长列表、切日保留输入、连续添加和误双击。修复了非今天录入日期被键盘遮挡、SQLite 接受年份 0000、Debug 模拟器与依赖构建架构不一致的问题。一次界面测试等待动画超时，随后全量重跑通过。SwiftLint 严格模式及三个目标的编译参数类型检查通过。模拟器自查不涉及真实数据，未覆盖 iOS 17 运行时。

**2026-12-18 真机与工具复核：** 用户确认 App 已在本人 iPhone 上启动并可运行。未确认真机系统版本或完整功能验收结果。配置 `xcode-build-server` 后，pi-lens 重新检查全部 31 个 Swift 文件，未再报告错误。

**2026-12-18 自动验收复测：** 在独立的 `Testing` 沙盒中操作 App，不要求用户手动复现。iPhone 17（iOS 26.5）26/26 通过，iPhone 16e（iOS 26.2）27/27 通过，均无跳过。两台模拟器共用 21 项 Swift Testing 和 5 项界面测试，16e 另执行一次长列表截图检查。未操作用户真机或读取日常库。

- 新增两项可重复的界面测试：仅填名称显示未知，补为 80 后保留原 ID；两笔 150 合计 300，只改一笔份量合计不变，手改该笔为 300 后合计 450。移到昨天并重启，今天 150、昨天 300，两笔 ID 不变。
- 16e 通过界面录入 12 笔 50 和一笔长名称，给最后一笔补 80 后滚动核对合计 680，重启后仍有 13 笔。截图中键盘弹出时非今天提示、输入框和保存按钮可见。
- 待定位：两台模拟器在编辑已有记录、聚焦份量或热量输入框时均报告 SwiftUI `Invalid frame dimension (negative or non-finite)`。未观察到遮挡、保存失败或合计错误；不能据此认定警告已修复。

- [x] 从仓库根运行 `run01 all`，核对两个测试 target 都执行并通过，列出实际系统版本、设备型号、用例数、失败与未测项。没有 iOS 17 运行时就明确记录，不能用新版模拟器代称已验证最低版本。
- [x] 在隔离的 iPhone 模拟器人工对照两张蓝印图：长名称和 13 笔可滚动，数字与操作不遮挡；切到非今天提示明确，表单切日保留原文，连续提交两笔同内容与误双击的结果不同。
- [x] 检查 `git diff --check`、`git status --short -uall` 和新增文件，按 Review Focus 对照测试及 Spec 自查。已在隔离库演示「记 600 → 重启 → 改昨天 → 今天无值 → 昨天删除」。
- [x] 按用户要求以模拟器自动验证和截图核对代替手动操作；用户在获知布局警告后要求封存。该警告作为已知问题保留，不计为已修复。
- [x] 更新 `docs/current/architecture.md` 和 `docs/current/data-model.md`，归档计划 01 的 Spec 与 Plan 并修正链接。总路线图留在 `changes/`，计划 02 另行设计。
