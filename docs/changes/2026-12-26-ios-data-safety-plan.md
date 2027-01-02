# Calorie Note｜iOS 数据安全实施计划（第二批）· Implementation Plan

> **范围更新（2027-01-02）。** 需求 13 改为[用户手动备份](../current/architecture.md#q86日常备份仅由用户手动触发)。每日邮件和[打开 App 自动上传](../archive/2027-01/2027-01-02-ios-open-backup-spec.md)均已取消，相关实施及验收步骤仅作历史记录。需求 15 数据库升级保护、需求 16 备份版本兼容继续保留。

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让用户能从每日邮件附件恢复完整账本，在数据库升级失败时保住原始数据，并在导入高版本备份时知道需要更新 App。

**Architecture:** 导入在现有解析器区分高版本，保留原恢复事务。数据库先保存原库，再在独立工作库完成全部迁移，最后通过 SQLite 备份事务写回。App 只向快捷指令返回完整 JSON 文件，系统个人自动化负责定时，系统邮件负责发送。

**Tech Stack:** iPhone、iOS 17+、Swift 6、SwiftUI、App Intents、GRDB 7.12.1、SQLite、Swift Testing、XCUIAutomation、系统快捷指令。无新依赖。

**Spec:** [第二批设计规格 · Q1–Q14、S01–S11](2026-12-26-ios-data-safety-spec.md) · [现行 Q159](../current/requirements.md#q159数据库升级与备份兼容) · [测试约定 Q82](../current/architecture.md#q82首版自动化测试范围)。执行前同读。

**原计划执行记录（2026-12-26，基线 `main` / `3f4fa67`）。** DS01–07 已在同一工作区实施，DS09 模拟器统一回归 248 项通过。见下方[验收记录](#验收记录)。DS08 受阻，不能将 App 动作当作可导入的快捷指令成品。S09–S11 尚未真机验收，未签名共享、未安装到真机、未发信。本批尚未封存，全部验收和审查通过前不提交。

## Global Constraints

- 不改业务规则、SQLite v5、完整备份 v3 或兼容的 v1/v2。新附件是 UTF-8 明文 `calorie-note-backup_YYYY-MM-DD_HHmmss.json`，`type = calorie-note.backup`，`version = 3`。
- 每天由用户设置的一个时间触发一次，无变化也发；不补历史、不在打开 App 时发送。无账号、自建服务、iCloud Drive、文件密码、App 内配置页或发送台账。
- 升级前原库与恢复前安全副本各留最近一份，互不覆盖，不放入邮件。保留现有手动导出、恢复预览、二次确认、整体覆盖和回退。不清库、不跳过保护、不增加降级入口。
- 开发只用隔离虚构账本，不读日常库、不发真实邮件，不在日志、模板、仓库或报告中存真实地址、凭据或账本。禁止为锁屏运行降低文件保护。
- 保留工作区已有修改。每项结束检查差异；仅另获提交授权时按任务文件分次提交，不混入其他改动。不开多个模拟器，不按子任务跑全量。

## Review Focus

1. **R1** · 旧库有已提交但仍在 WAL 的记录，副本必须连同晚重、旧统计选项和软删除行一起保留（DS03）。
2. **R2** · 最终写回中断或提交后丢失返回值，重开只见完整旧库或完整新库，不能再用新库覆盖升级起点（DS04）。
3. **R3** · 导出期间恢复完成，新旧会话恰好修订号相同，旧附件仍不能交付（DS06）。
4. **R4** · 冷启动导出碰上前台打开，不能建空库、触发迁移或把另一个会话的结果发走（DS06–07）。
5. **R5** · 未来文件正文新增浮点字段仍应提示更新；转义拼写的重复版本键、`4.0`、`4e0` 不能冒充高版本（DS01）。

---

## 文件与顺序

`A/`、`T/`、`U/` 分别代表 `apps/ios/CalorieNote/`、`apps/ios/CalorieNoteTests/`、`apps/ios/CalorieNoteUITests/`。文件清单中 `+` 表示新增，花括号表示同目录多个文件。[工程](../../apps/ios/CalorieNote.xcodeproj/project.pbxproj)按目录同步；单测直接编译业务源码，排除 `CalorieNoteApp.swift`、`*View.swift`、`FoodForm.swift`、`DayBar.swift`。可测逻辑不依赖 `LedgerStore` 或 View。

| 任务 | 文件与责任 | 前置 |
| --- | --- | --- |
| DS01–02 | `A/Transfer/`：识别格式、传递错误、导入反馈 | 无 |
| DS03–05 | `A/Storage/`、`A/App/CalorieNoteApp.swift`：旧库识别、保护、迁移、启动重试 | 独立于导入；DS04 复核 S07 |
| DS06–07 | `A/Transfer/`、`A/App/CalorieNoteApp.swift`：只读导出、会话切换、系统动作 | 复用 DS03 的版本判断；在 DS05 后接启动流程 |
| DS08 | `apps/ios/Shortcuts/`：可导入成品，不加入 App 构建资源 | DS07 |
| DS09–10 | 本计划：统一回归、用户真机验收、结果与文档 | 代码定稿后统一验证；真机另记 |

## 共用验证方法

获准实施后，在仓库根目录执行 `git status --short --branch`、`git rev-parse --short HEAD`，对照基线核实已有修改。用 `xcrun simctl list devices available` 选定一台本地 iPhone，设置 `SIM_ID`；同一个 Bash 会话使用：

```bash
xc=(-project apps/ios/CalorieNote.xcodeproj -scheme CalorieNote
    -destination "platform=iOS Simulator,id=${SIM_ID:?先选定一台本地 iPhone 模拟器}")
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

每个开发任务先写下列测试。新增接口可先给最小可编译声明，红灯只跑本项新增或修改的套件，核对失败断言，再实现并用列出的 `check` 复验。绿灯要求命中指定用例、零失败、零跳过；编译错误、零用例或环境故障不算行为验证。异步竞态用可控回调和有界等待，不靠固定延时。

## DS01 · 识别高版本，不放宽旧格式｜S07、S08

**文件：** `A/Transfer/{LedgerBackup,+BackupHeader}.swift`、`T/BackupCompatibilityTests.swift`。

**接口：** 保持 `LedgerBackup.decodeSource(_ data: Data) throws -> (version: Version, ledger: Self)`；新增 `LedgerBackup.TooNew: Error`。内部 `BackupHeader.version(in data: Data, root: [String: Any]) throws -> Int64` 只判断顶层版本。

- [x] 新增 `futureHeaderIsNotSchemaValidation`：对 `{"type":"calorie-note.backup","version":4,"new":{"value":1.5}}` 断言 `#expect(throws: LedgerBackup.TooNew.self) { try LedgerBackup.decodeSource(data) }`。同步修改 `currentFormatRejectsLegacyValues` 中仅针对 v4 的旧断言，保留 v3 非法值断言。
- [x] 新增 `ambiguousHeaderIsInvalid`（R5）：`"4"`、`4.0`、`4e0`、`true`、零、缺键、重复 `type`、`version` 与 `ver\u0073ion` 同现、尾逗号、截断或 `calorie-note.review` 均不得抛 `TooNew`。用原始 UTF-8 构造重复键，不通过字典重编码。
- [x] 运行 `check T/BackupCompatibilityTests`，确认未来版本仍被旧逻辑归为 `Invalid`。
- [x] 在原 UTF-8、JSON 对象及 `type` 检查后、匹配六表字段前识别版本。结合原始字节检查顶层键重复及版本整数词法，按层级跳过字符串、转义及嵌套值，不用 `NSNumber.intValue` 或正则猜测。只有合法且超出 `Version.version3.rawValue` 的版本抛 `TooNew`；已支持版本仍执行原 `countKeys`、原行校验、转换及复核。
- [x] 运行 `check T/BackupCompatibilityTests T/BackupTests`，确认未来正文不套 v3 规则，旧版过滤前校验、空账本及 v3 往返仍通过。

## DS02 · 在导入页说明下一步｜S07、S08

**文件：** `A/Transfer/{RestoreService,RestoreView}.swift`、`T/{RestoreTests,RestoreModelTests}.swift`、`U/{TestApp,RestoreTests}.swift`。

**接口：** `RestoreService.prepare(_ source: RestoreSource) async throws -> RestorePreview` 将 DS01 的错误映射为新增 `RestoreFailure.newerVersion`；复用 `RestoreModel.select(_:)` 和 `restore.failure`。

- [x] `futureFileDoesNotReplaceAnything`：在已有恢复前安全副本的隔离库上，`await #expect(throws: RestoreFailure.newerVersion) { try await service.prepare(.file(url)) }`；比对六表、安全副本、`restore_state.file_id` 和输入字节不变。损坏文件、不可读文件和不可用回退副本分别为 `.invalid`、`.selection`、`.unavailable`。有真实升级副本时的联测见 DS04。
- [x] 扩展 `latestSelectionWins`：迟到的 `.newerVersion` 不得覆盖后选文件的预览；取消后 `preview == nil && failure == nil`。运行 `check T/RestoreTests T/RestoreModelTests`，确认旧 `try?` 丢掉版本原因。
- [x] 改用分支捕获，仅外部文件的 `TooNew` 映射到新错误；失败不试装、不进入确认。导入页显示「此备份由更高版本的 App 创建，请更新 App 后重试。」其他错误文案不变。
- [x] 新增 `testFutureBackupStaysOnImport` 和 `testOnlyNightWarnsBeforeOverwrite`。仅在 `CALORIE_TESTING` 下用 `TestApp.launch` 的可选 `restoreFixture: String? = nil` 设置 `CALORIE_RESTORE_FIXTURE`（`future` 或 `onlyNight`），以隔离目录内固定虚构文件替代选择器结果，仍调用真实 `model.select(.file(...))`。高版本只见更新提示、无 `restore.apply`、可重选；仅晚重的 v2 须显示 `restore.legacy` 和 `restore.empty`，取消不写库。正常构建不接受测试路径。
- [x] 运行 `check T/RestoreTests T/RestoreModelTests U/RestoreTests`，核对无回退的新账本、取消及原有校验失败提示未变。

## DS03 · 识别待升级账本并验证原始副本｜S03–S05

**文件：** `A/Storage/{StoreLocation,+UpgradeCopy}.swift`、`T/{StoreLocationTests,+UpgradeCopyTests}.swift`。

**接口：** `LedgerSchema.state(_ db: Database) throws -> LedgerSchema` 返回 `.fresh / .pending / .current`。`StoreLocation.upgradeDirectory(for ledger: URL) -> URL`；`UpgradeCopy.init(ledger: URL)` 与 `preserve(_ source: DatabaseQueue) throws -> URL` 返回合格副本的路径 `before.sqlite`。

- [x] `classifiesLedgerWithoutWriting`：全新库、v1–v4、v5 分别返回上述三态；缺失中间迁移、未知标识或已有业务表却无迁移记录时抛错，不当新库。`testStoreNeverFallsBack` 增加不同测试 UUID 与 `Safety/` 目录互斥断言。
- [x] `preservesCommittedWAL`（R1）：在 v4 上显式开启 WAL、关闭自动检查点，用 `BackupFixture.seedLegacy`、`addDailyWeight` 和有效安全副本引用写入后保留连接。断言候选重开后迁移止于 v4，原值、软删除行和引用逐项等于源库。`failedCandidateKeepsPrevious` 先修改源库，再分别注入空间不足、候选截断、同笔数改值，断言 `#expect(try Data(contentsOf: previous) == original)`。
- [x] 运行 `check T/UpgradeCopyTests T/StoreLocationTests`，确认未保护或只拷主文件不能满足上述断言。
- [x] 在 `UpgradeCopy.swift` 用 `Migrations.make().appliedIdentifiers(db)` 和 `migrations` 的连续前缀判断状态，不运行迁移。独立目录为账本同级 `Upgrade/<账本文件名>/`，设文件保护和排除系统备份；每次候选用独立临时路径。
- [x] 用 GRDB `source.backup(to: candidate)`，确保候选关闭后是独立单文件，再只读重开。检查 `PRAGMA integrity_check` 为 `ok`，对比 `sqlite_schema`、迁移标识、原始表内容及存在时的 `restore_state`，包括原始文本字节；不能用过滤后的 `BackupCodec` 验证。关闭连接后同卷原子替换 `before.sqlite`，校验或替换失败不得先删旧文件。重试时相同且有效的起点可直接复用。
- [x] 运行 `check T/UpgradeCopyTests T/StoreLocationTests T/SafetyCopyTests`。核对失败仅清理本次候选，无缓存目录依赖，现有 `SafetyCopy.clean` 不会触及升级目录。

## DS04 · 全部迁移成功才写回｜S03–S08

**文件：** `A/Storage/{AppDatabase,+LedgerUpgrade}.swift`、`T/{StorageTests,+LedgerUpgradeTests,BackupCompatibilityTests}.swift`。沿用 `Migrations.swift` 的 v1–v5，不重写历史迁移。

**接口：** 保留 `AppDatabase.open(at url: URL) throws -> DatabaseQueue`。新增 `LedgerUpgrade.run(on live: DatabaseQueue, at url: URL) throws`、`UpgradeFailure: Error, Equatable` 的 `.backup / .migration`。测试可注入 `preserve: (DatabaseQueue) throws -> URL`、`migrate: (DatabaseQueue) throws -> Void`、`publish: (DatabaseQueue, DatabaseQueue) throws -> Void`；生产分别调用 DS03、`Migrations.make().migrate(work)` 和 `work.backup(to: live)`。

- [x] `onlyPendingLedgerIsProtected`：新装、重开 v5、内存试装均不生成升级副本；v4 → v5 仅原库副本保留晚重和旧统计选项，重开不重置新排除选择。用真实 `SafetyCopy.create` 及 `SafetyCopy.reference(_:in:)` 建立有效回退点。升级后分别拒绝高版本文件、恢复、回退，逐次检查升级副本字节不变，恢复前安全副本仅在成功切换时替换。
- [x] `failureAfterFirstMigrationKeepsOrigin`：从 v2 起，在工作库完成 v3 后抛错，断言 `#expect(throws: UpgradeFailure.migration)`；独立连接确认原库和副本均止于 v2。备份阶段抛错则 `.backup` 且迁移调用数为 0。`StorageTests.upgradeFromV2` 的 `file.open()` 改断言 `.migration`，保留其后原始数据检查及直调迁移的错误类型测试。
- [x] `publicationIsAllOrNothing`（R2）：用 `pagesPerStep: 1` 在 `!progress.isCompleted` 时抛错，用原生 `DatabaseQueue(path:)` 重开验证仍为旧库，再经 `AppDatabase.open` 重试成功；另在完整写回返回后模拟丢失确认，重开为 v5，起点副本不变，迁移不重放。模拟中断遗留未发布的工作文件，不能将其视作正式库。
- [x] 运行 `check T/LedgerUpgradeTests T/StorageTests`，确认现有直接迁移没有起点副本，跨步失败保护缺失。
- [x] `AppDatabase.open` 按 DS03 三态分流：首次建库走原迁移；最新库不迁移；待升级库在交给业务层前独占执行 `run`。先 `preserve`，从只读原始副本用 `backup(to:)` 复制到独立受保护的工作库，迁移全部步骤并检查完整性、当前版本和安全副本引用。任何预发布故障不得写回；透传 `Migrations.Failure.untaggedWeights`。
- [x] 用 [SQLite 备份事务](https://www.sqlite.org/c3ref/backup_finish.html)一次写回正式队列，不替换打开中的主文件或手删 WAL。关闭旧连接后重新打开核对结果；提交返回异常时先区分已完整写回与仍为旧库，不盲目重放。无法核实则停止打开并保留副本。只在确认成功后执行原有安全副本清理；工作库与起点副本不得共用文件。工作连接关闭后清理本次临时目录，中断遗留只在下一次独占打开时按专用路径清理，不能误删 `before.sqlite`。
- [x] 将 `upgradeAndImportProduceSameLedger` 扩为 v1 JSON 对等旧库及 v2 JSON 对等 v4 库，走 `AppDatabase.open` 与 `LedgerBackup.decode` 两条实际路径，断言 `upgraded.sameLedger(as: imported)`。运行 `check T/LedgerUpgradeTests T/StorageTests T/BackupCompatibilityTests T/SafetyCopyTests`。

## DS05 · 启动阻断和原位重试｜S05、S06

**文件：** `A/App/CalorieNoteApp.swift`、`U/{TestApp,+UpgradeTests}.swift`。

**接口：** `openDatabase()` 捕获 DS04 错误，沿用 `openError` 与 `attempt`。给 `TestApp.launch` 追加 `upgradeFailure: String? = nil`，只在 Testing 首次尝试注入 `backup`、`migration` 或 `untagged`。

- [x] `testBackupRetry`、`testMigrationRetry`、`testUntaggedReason`：检查「无法打开本地记录」、各自的准确提示、`!app.buttons["food.open"].exists`，没有清空或跳过按钮。前两项点一次「重试」后 `TestApp.waitForHome(in:)`。运行 `check U/UpgradeTests` 验证旧通用提示不满足要求。
- [x] 备份失败显示「无法创建升级前备份，已停止升级。请检查可用空间后重试。」迁移失败显示「数据库升级失败，原数据已保留，请重试。」保留原缺标签提示。重试走同一受保护的打开流程，执行中不允许第二次打开。
- [x] 运行 `check U/UpgradeTests U/LedgerTests/testCreateAndRelaunch`。注入只测界面分支，真实故障与旧库保护以 DS03–04 为准。

## DS06 · 只读生成附件，拦截过期结果｜S01、S02

**文件：** `+A/Transfer/ShortcutExport.swift`、`+T/ShortcutExportTests.swift`。复用 `A/Transfer/{BackupModel,BackupCodec}.swift` 与 `A/App/LedgerWrites.swift`。

**接口：** `@MainActor final class ShortcutExport` 提供 `shared`、`beginOpening()`、`attach(queue: DatabaseQueue, writes: LedgerWrites)`、`block()`、`file(at url: URL) async throws -> BackupFile`。测试用独立实例及可注入的 `@Sendable (LedgerBackup) async throws -> BackupFile`，默认 `try await BackupFile($0)`。

- [x] `matchesManualAndRestores`：同一 `TestDatabase` 上用 `BackupFixture.seed` 写入六类样例；调用 `BackupModel.load()` 后从 `beginExport()` 的文件解出 `manualLedger`，对新入口断言 `#expect(try LedgerBackup.decode(attachment.data).sameLedger(as: manualLedger))`。用另一隔离库实际 `prepare`、`replace`、重开比较六类值。真实空账本能导出，读错、非法值或编码失败无附件。
- [x] `coldNeverCreatesOrMigrates`（R4）：不存在的路径仍不存在；v4 不升版、不生成任何副本；v5 冷读成功。暂停冷读后调用 `beginOpening()`，释放时旧请求失败。`opening`、`blocked` 不能回退到冷读。
- [x] `staleSessionCannotDeliver`（R3）：在编码处挂起，分别插入 `reserve/finish`、恢复切换至同修订号新会话和取消操作，断言原任务抛错。另测 `!writes.canExport`、`.restoring`、`.uncertain`、`.retired` 均不得返回文件。运行 `check T/ShortcutExportTests`，确认无守卫时出现错误交付。
- [x] 仅未初始化会话允许冷读：在主线程外设置 `var config = Configuration(); config.readonly = true` 打开现有路径，DS03 判定 `.current` 才调用 `BackupCodec.snapshot`，用后关闭。不得调用 `AppDatabase.open`，不得创建或清理任何副本。热路径必须使用同一路径的当前队列与原 `LedgerWrites`，不能自己构造空闲协调器。
- [x] 每次开始打开、绑定或阻断都更新会话代次。取快照前与交付前检查代次、取消状态，热路径另查 `canExport` 和 `revision` 未变。每次新建 `BackupFile`，不缓存旧附件。运行 `check T/ShortcutExportTests T/BackupModelTests T/RestoreModelTests`。

## DS07 · 接入 App Intent 与前后台切换｜S01、S02、S09

**文件：** `+A/Transfer/ExportLedgerIntent.swift`、`A/Transfer/ShortcutExport.swift`、`A/App/CalorieNoteApp.swift`、`+T/ExportLedgerIntentTests.swift`。

**接口：** `ExportLedgerIntent: AppIntent` 公开无参数「导出完整备份」，`perform() async throws -> some IntentResult & ReturnsValue<IntentFile>`。`@MainActor static func attachment(using access: ShortcutExport, at url: URL) async throws -> IntentFile` 供实际动作和隔离测试共用。

- [x] `returnsJSONFile`：调用 `attachment` 断言 `file.type == .json`、`file.filename` 符合全局命名、`try LedgerBackup.decodeSource(file.data).version == .version3`；DS06 抛错时无文件。`backgroundStartDoesNotOpenLedger`（R4）验证仅后台启动不走可写打开、首次激活只打开一次。运行 `check T/ExportLedgerIntentTests`。
- [x] 在 App target 内执行，保持后台运行，不唤起界面或文件面板。用 `StoreLocation.url(root:testID:)` 解析与 App 同一位置，Testing 缺 UUID 必须失败。同步将 DS06 结果包装为 `IntentFile(data: file.data, filename: file.filename, type: .json)`，失败抛出不含记录、路径或邮箱的错误，不返回空结果。
- [x] 在 `CalorieNoteApp` 的首次任务和切入活跃场景时共用 `ShortcutExport.shouldOpen(isActive: Bool) -> Bool`，仅活跃且尚未初始化时自动打开。失败后只响应显式重试。打开前 `beginOpening()`，成功及恢复后切换 store 时用 `days.queue` 和 `session.writes` 重新 `attach`，打开失败 `block()`。保留显式重试、跨日刷新和恢复后的停写保护，不能因前后台切换重复建会话。
- [x] 运行 `check T/ExportLedgerIntentTests T/StoreLocationTests U/UpgradeTests U/LedgerTests/testCreateAndRelaunch`。核对构建日志中 App Intents 元数据提取无错误；动作可发现性、锁屏和附件交付留给 DS08、DS10。

## DS08 · 交付可导入的快捷指令成品｜S09–S11

**受阻。** 未提供获准使用且能识别正式 App 动作的隔离制作环境，也未授权将模板副本交给 Apple 验证。未访问个人快捷指令库，未生成、共享或重新导入成品。

**产物：** `+apps/ios/Shortcuts/CalorieNote-Daily-Backup.shortcut`。不把说明文档、模拟器截图、单独的 Intent 或未签名草稿当成成品。

- [ ] 在有权使用、能识别正式 App 动作的隔离制作环境中，先核实「导出完整备份」可选且输出为文件。不能绑定 `app.calorienote.ios.testing` 或依赖 `CALORIE_TEST_ID`。无此环境时记录受阻条件，不访问用户的个人快捷指令库。
- [ ] 制作者在系统编辑器完成「导出完整备份 → 发送电子邮件」。把前一步的文件变量作为唯一附件，不转文本、不另存云盘，关闭发送前撰写界面；收件人用一次性导入问题，提示「附件为未加密的完整账本，请核对收件邮箱」。不预填真实地址，不加打开 App、去重、重试或补发逻辑。
- [ ] 核对模板不含隐私数据后，另获共享授权才按 [Apple 文件导出方式](https://support.apple.com/zh-cn/guide/shortcuts-mac/apdf01f8c054/mac)选「任何人」导出，Apple 会接收模板副本验证。`test -s apps/ios/Shortcuts/CalorieNote-Daily-Backup.shortcut` 仅证明文件非空；需用成品重新导入核对动作引用和收件人问题。不可签名或导入则记录受阻，不改用公开链接或要求用户自行拼装。

## DS09 · 同一台模拟器统一回归｜S01–S08

**定向验证（2026-12-26）。** 各项先确认行为红灯，再在同一台 iPhone 17（iOS 26.5）验证。下表为初审前的分项结果，审查修复另记；套件有交叉，不累加作为全量结果。

| 任务 | 单元/集成 | 界面 | 已核对 |
| --- | ---: | ---: | --- |
| DS01 | 11 | — | 高版本与歧义头、旧版转换和 v3 往返 |
| DS02 | 18 | 3 | 迟到结果、拒绝不覆盖、仅晚重空账本警告和取消 |
| DS03 | 7 | — | WAL、迁移前缀、候选损坏及等价 Unicode 不同原始字节 |
| DS04 | 25 | — | 跨步失败、分步写回中断、提交后丢失确认、恢复与回退 |
| DS05 | — | 4 | 三种启动错误、原位重试及重开 |
| DS06 | 18 | — | 只读和热会话导出、过期结果、实际恢复重开 |
| DS07 | 4 | 4 | JSON 文件、启动状态、App target 成功写出 `Metadata.appintents` |

- [x] 汇总 DS01–07 的定向证据。全部开发任务完成、代码定稿后，只在此处运行一次全量测试；DS08 如受外部条件限制须单独标注，不能宣称成品已交付。

```bash
xcodebuild "${xc[@]}" -configuration Testing -parallel-testing-enabled NO test
xcodebuild "${xc[@]}" -configuration Debug build
swiftlint lint --strict --quiet apps/ios/CalorieNote apps/ios/CalorieNoteTests apps/ios/CalorieNoteUITests
git diff --check
```

- [x] 记录基线、Xcode、模拟器机型与系统、`.xcresult`、实际单元/集成和界面数量、失败、跳过、运行时警告、构建与静态检查。预期全量测试和构建成功，零失败、零跳过，静态与差异检查无问题。检查新增未跟踪文件；不得沿用第一批数字或把定向次数相加。失败则记录原因和影响，不自行循环全量回归。

**独立审查与修复。** 审查覆盖 13 个已跟踪 Swift 文件的差异和 10 个新增 Swift 文件。采纳以下三项，存储相关 33 项、冷读与启动相关 14 项及 4 项 UI 通过。再补测未提交工作库不能作为重启时的数据来源，相关 6 套件 43 项通过。三项均经独立复审通过。

- 目录仍设置完整保护并核验排除系统备份，不依赖只适用于普通文件的保护等级读值。真机 SQLite 文件仍须核验 `.complete`，锁屏保护效果未实测。
- 已验证且关闭的工作库原子暂存为 `publishing.sqlite`，只在写回未核实时作为比对依据。重启若为完整旧库，丢弃遗留工作内容，从已核验的原始起点重新迁移；完整新库不重放。无法核实时阻断打开和冷导出，不清理安全副本。
- 前台打开先停止接收冷读并使旧结果失效，异步等待全部冷读连接释放，不等待 JSON 编码。非 WAL 环境覆盖两笔在途读事务与首笔写入。

**统一回归（2026-12-26）。** Xcode 27.3（27C47），iPhone 17 模拟器、iOS 26.5（23F77），`Testing` 禁并行执行一次。`DS09.xcresult` 报告单元/集成 181 项、界面 67 项，共 **248/248**，0 失败、0 跳过、1 条运行时警告；不重复计入参数组合。Debug 构建成功，生成 App Intents 元数据。SwiftLint 0.65.1 严格检查、`git diff --check` 及新增文件检查通过。

**全量后的单独复验。** 警告来自 `openingDrainsColdTransactions` 测试阻塞 GRDB 线程等待低优先级信号。仅修改测试：用只读快照持有真实读锁、异步放行，另用故障表验证读错，清理隔离目录前关闭测试连接。`ShortcutExportTests` 与 `ExportLedgerIntentTests` 定向 13/13 通过，0 跳过、0 运行时警告，无原先的 SQLite 连接误用日志（`Test-CalorieNote-2026.12.26_15-58-32-+0800.xcresult`）。未改 App 代码，未重复全量回归。

## DS10 · 用户真机验收与交付记录｜S09–S11

仅用户在明确隔离的测试环境用虚构账本和自选测试邮箱验证。未具备条件则保留「未验证」，不在日常账本试恢复。以下三项不属于模拟器自动化结果。

- [ ] **S09** 导入 DS08 成品，填收件人、首次授权，设置「特定时间 → 每天 → 直接运行」。确认无需搭建动作、App 无新增设置页，后续不要求逐次确认。
- [ ] **S10** 在非前台且锁屏时等到设定时间，核对实际收件及一个可打开的 JSON 附件。保存附件，在另一隔离账本通过「数据管理 → 导入」预览、二次确认、重开，对照六类原始值。仅有运行记录或发件箱记录不算成功。
- [ ] **S11** 未改账本的下一次定时仍收到一份；停用错过一次，再启用并打开 App 不补发，下次只收到当时最新的一份。若失败，记录实际限制，不擅自改为打开触发或更换传输渠道。
- [x] 在本计划逐项记录 S01–S11 的通过、失败、受阻或未验证及对应证据。
- [ ] 获准收尾时先同步 `docs/current/{requirements,architecture,data-model}.md` 的有效结论和实现边界（每份 ≤300 行），修正 Q86 与 Q159 的现状说明，再更新 `docs/README.md`。变更结束后才将规格、计划和已结束的原始反馈移入 `docs/archive/2026-12/` 并复核全部相对链接。

### 验收记录

| 场景 | 结果 | 证据与边界 |
| --- | --- | --- |
| S01 | 模拟器通过 | `matchesManualAndRestores` 对照手动导出、在另一隔离库实际恢复重开核对六类值；`returnsJSONFile` 核对文件类型、命名与 v3。 |
| S02 | 模拟器通过 | `ShortcutExportTests` 覆盖真实空库、读错、编码错误、取消、写入及恢复状态、同修订号换会话、冷读接管和待核验库。 |
| S03 | 模拟器通过 | `classifiesLedgerWithoutWriting`、`onlyPendingLedgerIsProtected`、`failureAfterFirstMigrationKeepsOrigin` 区分首次、重开、试装及跨版升级。 |
| S04 | 模拟器通过 | `preservesCommittedWAL`、`onlyPendingLedgerIsProtected` 对照原始行和转换结果；恢复、回退不改变升级副本。 |
| S05 | 模拟器通过 | `failedCandidateKeepsPrevious` 注入空间不足、截断与同笔数改值；备份失败迁移计数为零，`testBackupRetry` 验证原位重试。 |
| S06 | 模拟器通过 | `LedgerUpgradeTests` 跨步抛错、分步中断、提交后丢失确认、核验失败重开均覆盖；`UpgradeTests` 区分迁移与缺标签提示。 |
| S07 | 模拟器通过 | `BackupCompatibilityTests` 实测 v1/v2 对等升级、过滤前校验与 v3 往返；`testOnlyNightWarnsBeforeOverwrite` 验证警告和取消。 |
| S08 | 模拟器通过 | `ambiguousHeaderIsInvalid`、`testFutureBackupStaysOnImport` 与两副本联测覆盖高版本、类型错、版本非法、损坏及无读权限文件，拒绝后核对源文件、账本、引用及两副本。 |
| S09 | 受阻 | 未交付 DS08 成品，无法验证系统导入、一次性收件人问题、授权与每日直接运行。 |
| S10 | 未验证 | 需用户在隔离真机上验证锁屏定时、实际收件和用邮件附件恢复；模拟器本地 JSON 恢复不替代此项。 |
| S11 | 未验证 | 需用户在后续定时周期核实无变化仍发、停用漏发不补发及下一次只发最新一份。 |
