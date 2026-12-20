# 计划 05｜备份与恢复 · 实施计划

**已按用户指示在 `main` 完成 T14、T15 并通过同台模拟器验收。** [设计规格](2026-12-19-ios-05-backup-restore-spec.md) · [实际结果与验证边界](#实际结果与验证边界)。保留下方开工时的文件和测试约定，实际拆分与补充验证见文末。

[产品需求 Q146–Q153](../../current/requirements.md) · [技术方案 Q82–Q86](../../current/architecture.md) · [Q111 与完整备份 JSON v1](../../current/data-model.md) · [已确认原型](../../../prototypes/blue-backup.html) · [路线图](./2026-12-18-ios-v1-plan.md)

**交付标准：** 在隔离账本导出 A，继续记录得到 B，恢复 A 后只看到 A，重启后能从安全副本找回 B。每次取消或恢复失败均要核对账本和此前的安全副本。若无法判明提交结果，先停止写入和清理，不能提示「原数据未变」或自动重试。

## 0. 开工检查与验证方式

- [x] 开工时检查 `git status --short --branch`、`git log -1 --oneline` 和 `xcrun simctl list devices available`。编写计划时 `main` 的 HEAD 为 `aa49d2e`，**计划 04 的实现、测试、原型和文档仍在工作区，含未跟踪文件**。以届时工作区为准，不重置、不覆盖，不把 [04 的 84 项通过记录](2026-12-19-ios-04-statistics-review-plan.md)当作本期结果。
- [x] 仅用一台本地 iPhone 模拟器。`SIM_ID` 只设在终端；需要安装运行时、改签名或换设备时停下确认。沿用 [Testing scheme](../../../apps/ios/CalorieNote.xcodeproj/xcshareddata/xcschemes/CalorieNote.xcscheme)、[TestDatabase](../../../apps/ios/CalorieNoteTests/TestDatabase.swift) 和 [TestApp.launch(id:)](../../../apps/ios/CalorieNoteUITests/TestApp.swift)。测试今天为 2026-12-18；每例独立 UUID，同例重启复用原 ID。数据库、试装目录、副本与导出文件全部隔离，不访问日常账本。
- [x] `A/`、`T/`、`U/` 分别是 `apps/ios/` 下的 `CalorieNote/`、`CalorieNoteTests/`、`CalorieNoteUITests/`。[工程](../../../apps/ios/CalorieNote.xcodeproj/project.pbxproj)使用同步目录；界面与文件面板适配放 `*View.swift`，不要让单测依赖被排除的 `CalorieNoteApp.swift` 或视图。Swift 6、iOS 17 起，沿用 GRDB，不新增依赖。

在仓库根目录的 Bash 定义一次；以下 `check` 均指这个函数：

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

每组先写行为测试，必要时只补能编译的接口。确认断言因目标行为缺失而失败，再最小实现、复测、重构。编译失败、零用例和环境错误不算红灯。开发中只跑相关类或方法；**T14、T15 各自结束时运行 `check all`**。核对 `.xcresult` 的实际用例、失败、跳过、运行时警告和 `** TEST SUCCEEDED **`。有未解决失败就停在当前任务，不换设备绕过。

## T14｜完整备份 v1、摘要与手动导出

**拟新增：** `A/Transfer/{BackupV1,BackupCodec,BackupModel,BackupView}.swift`、`T/{BackupTests,BackupModelTests}.swift`、`T/Fixtures/backup-v1.json`、`U/BackupTests.swift`。**调整：** `A/Transfer/DataView.swift`、`A/App/CalorieNoteApp.swift`、`U/ReviewTests.swift`。T14 不开放覆盖入口，不改数据库版本。

### 14.1 固定文件与独立往返

- [x] **先测 `backupRoundTrip` 和 `rejectInvalidBackup`。** 运行 `check CalorieNoteTests/BackupTests`。手写一份虚构的固定 v1 文件，验证它只进入测试资源且能从测试 bundle 读取。不用待测编码器生成期望文件。另从临时库构造包含历史规则启停、模板顺序空档、同日多笔、未命名、未知与零、晨晚重、各统计模式及不同偏好的样本。三张可删除表均加入已删除行。
- [x] **编码与捕获。** 使用[规格第 3 节](2026-12-19-ios-05-backup-restore-spec.md)的九个顶层键，六类共 41 个行字段。用一次 `queue.read` 得到不可变业务快照，在同一份内容上生成摘要和 JSON。按稳定键排序，保留 ID、原始字符串、UTC 毫秒、`addedOrder`、整数 `weightG`、枚举代码与历史规则。用独立 JSON 解析断言 `null` 键存在，`0` 不丢失，文件不含已删除行及其 ID、`deletedAt`、技术表、汇总、演示字段或安全副本。
- [x] **严格解码。** 先判类型和版本，逐层核对键集合、数值范围、公历日、UUID、枚举及唯一性，拒绝用布尔值或小数冒充整数。不依赖默认 `Codable` 对缺失可空键或额外键的宽容。改名的复盘、原型文件、截断、未知版本、缺键、多键、重复主键、模板键或顺序冲突、非法克数、体重无标签或同日同标签重复、偏好非单对象均拒绝。对照 [FoodSpec](../../../apps/ios/CalorieNote/Library/FoodSpec.swift) 与 SQLite 的原文语义，不能把不同 UTF-8 表示的合法模板误合并。
- [x] **验证往返。** `BackupCodec` 的读写原语接收调用方传入的 `Database`，不能在现有事务里另开队列读写。插入只面向已清空的业务表，不用 `REPLACE`、忽略冲突或逐行跳过。T14 仅在第二个临时库清空迁移生成的默认业务行、插入、重开并回读。对照源库逐字段核对，比较时仅忽略顶层文件生成时间，保留每行时间。另查搜索、模板排序、历史目标、分级和周均。固定样例留给 T16 验证互通。

### 14.2 摘要、导航与文件保存

- [x] **先测 `summaryBounds`、`staleCapture` 和保存结果。** `check CalorieNoteTests/BackupModelTests`。新装、仅模板或规则显示「暂无记录」但仍可备份；仅体重、仅详情、目标或统计选择、未来日都参与日期范围。摘要取饮食、体重、详情有效归属日并集，按行计数。内容修改但数量相同也须刷新并再次确认，取消不报成功，失败可重试，重复点击只交给系统一次。
- [x] **先测界面再迁移入口。** `check CalorieNoteUITests/BackupTests` 先证实没有完整备份入口。将 [DataView](../../../apps/ios/CalorieNote/Transfer/DataView.swift) 现有复盘表单移到「复盘导出」子页，保留首页「⋯」目的地和周、月快捷导出。更新 [ReviewTests](../../../apps/ios/CalorieNoteUITests/ReviewTests.swift) 的两条进出路径，保留原日期、预览、文件名和反向范围断言。T15 接入第三项「恢复数据」，不留可点击的占位按钮。
- [x] **导出。** 对照[备份与对比](../../../prototypes/blue-backup.png)展示记录范围、五类数量、偏好和明文提示。保存前用同一业务比较逻辑复核内容；过期快照不能保存。借鉴[现有系统导出](../../../apps/ios/CalorieNote/Transfer/ReviewExportView.swift)处理保存、取消与错误，使用 `calorie-note-backup_YYYY-MM-DD_HHmmss.json`，不复用复盘模型。手动导出不得生成或替换安全副本。
- [x] **T14 验收。** 重跑上述测试及 `check CalorieNoteUITests/ReviewTests`、`check CalorieNoteTests/ReviewExportTests`。同台模拟器验证实际保存与取消，独立解析文件核对摘要、字段和删除边界。执行 `check all`，确认文件可独立还原后才进入 T15。

## T15｜校验、保护、整体恢复与回退

**拟新增：** `A/Transfer/{SafetyCopy,RestoreService,RestoreModel,RestoreView}.swift`、`T/{SafetyCopyTests,RestoreTests,RestoreModelTests}.swift`、`U/RestoreTests.swift`。**调整：** `A/Storage/{Migrations,StoreLocation,AppDatabase}.swift`、`A/App/CalorieNoteApp.swift`、`A/Transfer/DataView.swift`、相关写入路径和 `T/{StorageTests,StoreLocationTests}.swift`。测试可注入时钟、文件读写、提交前后故障，正式界面不提供故障开关。

### 15.1 技术表与副本文件

- [x] **先测升级与隔离。** `check CalorieNoteTests/StorageTests`、`check CalorieNoteTests/StoreLocationTests`。覆盖新装、带数据的 `v2` 升级、失败回滚及重开；保留原 `v1` 空体重标签拒绝升级测试。`freshAndReopen` 目前严格比对全部表名，改为明确断言六张原业务表、44 个原字段、五个原索引及唯一新增的技术表，不放宽为「至少六表」。
- [x] **新增 `v3`。** 在[现有迁移](../../../apps/ios/CalorieNote/Storage/Migrations.swift)后增加单行引用表，固定主键 1，当前文件标识初始为空。只保存本机生成的文件 ID，不保存外部路径。六类数据的清空、试装和导出使用显式名单，不清空技术表或 `grdb_migrations`，不执行外部文件提供的 SQL。
- [x] **先测 `candidateDoesNotReplaceCurrent`。** `check CalorieNoteTests/SafetyCopyTests`。从[账本位置](../../../apps/ios/CalorieNote/Storage/StoreLocation.swift)派生隔离的私有持久目录，测试 ID 不能回落日常目录。候选用新 UUID 和新路径，启用系统文件保护并排除系统备份；原子写入并回读解码，核对与源快照相同。验证空间不足、目录不可写、回读损坏及 ID 冲突时旧文件和旧引用均不变。文件标识不合法或文件不可用时不得回退到猜测的文件。

### 15.2 只读准备与预览

- [x] **先测 `prepareIsReadOnly`。** `check CalorieNoteTests/RestoreTests`。外部文件只读一次，及时释放文件权限。回退只读当前引用的安全副本。两者统一执行 T14 校验，在独立临时库运行正式迁移、仅清空临时业务行、试装、回读并比较全部业务值和摘要。失败、取消和退出均关闭临时库、清理临时文件；此阶段正式库只读且不创建候选副本。
- [x] **锁定内容。** `RestorePreview` 保留不可变目标内容、来源时间、当前业务快照与有效副本标识。预览后外部文件被改写只可恢复当时看过的内容，不能二次按路径读取。若当前账本改动、源副本内容或标识变化，拒绝沿用确认。用同数量、同时间戳但字段不同的样本验证，不只比较条数或 `session.revision`。
- [x] **先测 `latestSelectionWins` 和 `confirmOnlyOnce`。** `check CalorieNoteTests/RestoreModelTests`。让第一次选取的成功或错误在第二次后才返回；丢弃过期结果。文件预览、取消、重复确认、重新选择、重试、重开和恢复后仅界面刷新失败均须有独立断言。失败重试不得复用已消费的确认。

### 15.3 写入隔离与提交顺序

- [x] **先测并发。** 由 [LedgerStore](../../../apps/ios/CalorieNote/App/CalorieNoteApp.swift) 为同一账本注入共享的写入协调器，在保存入队时登记，完成或失败时释放。确认后先禁止新增保存、重复恢复和导出旧内容，再等待已接受的保存结束。包括 [FoodEntryModel.pending](../../../apps/ios/CalorieNote/Food/FoodEntryModel.swift) 尚未提交给 GRDB 的连续添加、饮食编辑删除、模板、详情和规则、称重、统计菜单。用受控挂起与释放验证旧任务不能越过切换点；不能只禁用恢复按钮或只检查单个页面的保存状态。
- [x] **事务内复核。** 在同一 `DatabaseQueue` 的串行写事务内重新读取当前有效业务值和旧引用。与预览任一不符即停止，提示重新核对。对回退来源再次核对当前副本仍有效。此处不重新读取外部文件。
- [x] **先保护。** 将事务内捕获的当前账本编码为完整备份，写到新的受保护位置并回读核对。候选文件未验证成功前，不删业务数据，不动旧引用或旧文件。
- [x] **再替换。** 删除六张业务表中的原行，包括旧删除行和原偏好；按原标识插入已试装的目标，逐项回读核对。将候选 ID 写入技术表，和六表业务内容一次提交。文件系统与数据库不是同一事务；提交前绝不覆盖旧副本，尤其不能覆盖本次回退来源。
- [x] **提交后收尾。** 仅按已提交引用清理本账本专属目录内未引用的候选或旧文件，清理失败留到下次成功开库，不将已提交恢复报为失败。提交结果不明时保持禁止写入，重开并核实新旧引用及业务状态；无法确认时停止清理和重试。启动时也只认已提交引用，不取「最新文件」。缺失或损坏的副本不影响使用当前账本和另选有效备份。

### 15.4 故障验收与界面接入

本表以 `A` 为操作前账本、`B` 为所选备份、`S` 为此前的安全副本（可无）、`C` 为恢复 B 后又编辑过的账本。先在 `RestoreTests` 中写 `failureLeavesOriginal`、`replaceAndRecover` 等用例，用 `check CalorieNoteTests/RestoreTests` 验证。每例**关闭并重开库**后同时比较全部有效业务值、技术表引用和对应文件内容，不能只检查返回值或内存对象。

| 验收场景 | 重开后的账本 / 有效副本 |
| --- | --- |
| 取消、校验失败、重复或过期确认被拒绝 | 操作前状态不变；无副本时不产生副本 |
| A → B 时写候选或回读失败，或写完候选但尚未替换时退出 | A / S |
| A → B 时清表后、插入中途、更新引用后提交前抛错，或明确提交失败 | A / S；允许重新预览后重试 |
| A → B 成功，提交后清理前退出 | B / A；不得把残留 S 当作有效副本 |
| 有效副本文件被移走、损坏或与预览不同 | 不应用该副本，不改动当前账本，不把其他文件当作回退来源；外部备份仍可选择 |
| 在 B 上新增、修改得到 C，再手动导出 | C / A；日常写入与导出均不轮换安全副本 |
| C → A 回退中断，随后重新预览并成功回退 | 失败为 C / A；成功为 A / C，仅一份可用 |
| 提交结果暂不明确、提交成功但首页刷新失败 | 先核实提交状态；已提交只重读，不能重复覆盖或删除在用文件 |

- [x] **实现恢复入口。** `check CalorieNoteUITests/RestoreTests` 先验证缺少第三入口。参照[恢复与回退](../../../prototypes/blue-rollback.png)接入系统文件选取，有可用副本时才显示回退。对比双方日期范围、五类数量、偏好和来源时间；提示整体覆盖、不合并、同数量不代表相同内容，空账本单独警告。系统弹窗提供取消及红色确认恢复或确认回退，明确旧副本何时被替换。
- [x] **重建会话。** 成功后使旧异步结果、导航、草稿、统计选择位置和导出预览失效，使用同一账本队列和当前本地今天重建会话，返回首页轻提示「数据恢复成功」。保留恢复后的逐日统计设置。失败时区分选择文件、备份校验、副本保护、正式替换和刷新错误；只在已核实未提交时告知原账本未变。
- [x] **T15 验收。** 重跑上述存储、恢复和界面测试及 `check CalorieNoteTests/BackupTests`、`check CalorieNoteUITests/ReviewTests`。运行 `check all`。同台模拟器用虚构数据完成「导出 A → 产生 B → 选 A 并取消 → 重新确认恢复 A → 重启 → 从副本回退 B」，核对模板可用性、原始明细、晨晚重、历史分级与周均。系统选取、实际保存、真实进程中断若未验证须分开记录，不能以注入测试替代实测结论。

## 交付检查

- [x] 核对工作区、`git diff --check`、新增文件、SwiftLint、LSP 诊断和 Debug 模拟器构建。记录同台环境、两个阶段的测试数、失败与修复、系统面板验证及未测边界。验收后改代码须复测相关用例并完整回归。
- [x] 只保留手写虚构测试资源，临时账本和导出文件不进仓库。不记录文件正文、私有路径、设备编号或凭据。先更新 `docs/current/` 的实现和验证事实，再归档本规格与计划，修正入口和路线图链接。
- [x] 未验证回退路径，不进行真实覆盖。T16 转换器、真实数据读取与迁入、提交、推送、委派、真机和发布不在本次计划授权内。正式切换前仍以 Notion 为准。

## 实际结果与验证边界

2026-12-19，Xcode 27.3，单台 iPhone 17（iOS 26.5）模拟器。基线 `aa49d2e`，保留了工作区中计划 04 的实现、测试、原型和文档。两个阶段的 `Testing` 全量 `.xcresult` 均为 Passed，零失败、零跳过、零运行时警告。Debug 模拟器构建成功；仍有无需 AppIntents 的元数据提取跳过提示。本次涉及的 37 份 Swift 文件通过严格 SwiftLint 和主语言服务器诊断。

| 阶段 | 先复现的缺口与修复 | 完整回归（单元/集成 + 界面） |
| --- | --- | --- |
| T14 | 先复现往返和拒绝非法文件失败、无摘要与保存状态、无入口。补齐字段白名单、原文比较、显式空值和保存复核。测试资源只进入测试包。 | 68 + 22 = **90/90** |
| T15 | 先复现无技术表、候选保护与事务替换缺失、旧请求覆盖、在途写入未等待、无恢复入口。补齐验证、切换及会话重建。最后定向复测 42 项通过。 | 87 + 23 = **110/110** |

**实现与自查。** [备份格式](../../../apps/ios/CalorieNote/Transfer/LedgerBackup.swift)另拆[字段校验](../../../apps/ios/CalorieNote/Transfer/BackupValidation.swift)；[虚构样例](../../../apps/ios/CalorieNoteTests/Fixtures/backup-v1.json)与独立 SQL 数据互验。复盘与备份仅共用系统文档包装。自查先复现再修复小写 UUID 恢复后无法编辑、复核期间快速写入已结束却交付旧文件，以及无 BOM 的 UTF-16 和非公历闰日被宽松解析的问题。

[恢复服务](../../../apps/ios/CalorieNote/Transfer/RestoreService.swift)用独立内存库试装，不产生试装文件。[写入协调器](../../../apps/ios/CalorieNote/App/LedgerWrites.swift)在界面提交和连续添加入队时登记。事务异常后按需用独立只读连接核对，不调用带清理的开库流程。[故障测试](../../../apps/ios/CalorieNoteTests/RestoreTests.swift)包含空间及回读故障、清表后中断、插入失败、回读不符、更新引用后中断、延迟外键约束导致提交失败、丢失提交回执和清理失败。另验证失效预览、损坏副本、回退失败后重新预览、只重读首页和无法判定时停写。

**同台补充验收（不计入上表）。** 通过系统文件面板取消并保存 A，独立解析文件，核对六类业务数据、原文、未知值和零、已删除行排除。新增得到 B，选 A 后在二次确认窗取消，仍为 B 且无副本。重新选取并确认后为 A/B，重启回退后为 B/A。逐次独立读取隔离库、已提交引用及对应文件核对。验证返回今天、空白日、模板可打开、逐笔明细、晨晚重、历史分级和周均。首次补充检查将计入天数误查为静态文字，改用实际无障碍容器后恢复与回退均重跑通过。另实测空账本覆盖警告和改名复盘被拒绝，账本与原副本不变。

**中断实测。** 在该隔离账本用临时数据库触发器延长提交前窗口，通过回退确认后终止测试 App 进程。重启前观察到原副本、候选文件和 SQLite 回滚日志；重启后原账本和引用不变，原副本可用，未提交候选已清理。移除临时触发器和补充验收程序。提交后、清理前退出仅通过注入和重开验证，没有在该时点实际杀进程。

**边界。** 副本请求完整文件保护并排除系统备份；模拟器实测排除标志生效，但保护级别回报首次解锁后可用，未验证真机锁屏效果。未实际填满磁盘、测试极大文件或 iOS 17 运行时。未接触日常账本和真实数据，未做 T16、提交、推送、真机或发布。
