# Calorie Note｜打开 App 自动备份 · 实施计划

**需求 13 · 2026-12-26 [本机验收通过](#验收记录)，2026-12-27 [主站已上线](#云端接入与取回校验)。** 依据[已确认的设计规格](2026-12-26-ios-open-backup-spec.md)，只验收 OB01–OB05。开发期自用：打开 App 时尝试发一份完整账本，服务器按快照时间留存，取回后走现有导入。客户端不确认服务器是否保存成功。

**起点：** `main` / `3f4fa67`，工作区已有第二批数据安全改动。保留已有改动，不继续做每日邮件，不依赖快捷指令。沿用 SQLite v5、[完整 JSON v3](../current/data-model.md#完整备份-json-v3可读-v1v2)及原有升级、手动导出、恢复和回退流程。

## 1. 接收并保存原始 JSON｜OB04

新增 [receiver.py](../../tools/open_backup/receiver.py) 和 [test_receiver.py](../../tools/open_backup/test_receiver.py)。用 Python 3 标准库写一个小接收服务，监听本机回环地址。本次验收使用 `POST /v1/backups`，不作为公网部署方案。

- [x] 只接收匿名 POST，正文就是 JSON。收齐后读取顶层 `createdAt`（UTC 毫秒），按 `2026-12-26_080530_123.json` 的格式命名，原始字节直接写入指定的私有目录，不重新编码。
- [x] 用独占创建方式新增文件，重名依次加 `_1`、`_2` 等后缀。不覆盖已有文件，不自动清理。不提供列表、下载或删除，日志不记录正文。
- [x] 在临时目录测试：无需凭证；两次请求倒序完成仍按各自快照时间保存；同一时间两份都在，内容各自与请求一致；中断或写入失败不破坏已有文件；接口不能读、删文件。

定向验证：`python3 -B -m unittest discover -s tools/open_backup -p 'test_*.py'`。

## 2. 加入本机开关｜OB01

修改 [HomeDial.swift](../../apps/ios/CalorieNote/Daily/HomeDial.swift)、[OtherSettingsView.swift](../../apps/ios/CalorieNote/Daily/OtherSettingsView.swift) 和[本机偏好测试](../../apps/ios/CalorieNoteTests/HomeStyleTests.swift)，新增 `apps/ios/CalorieNoteUITests/OpenBackupTests.swift`。

- [x] 在 `HomePreference` 增加 `autoUpload`，沿用 `currentKey` 按测试账本 UUID 隔离。用 `@AppStorage` 在「其他设置」睡眠开关下方直接显示「自动上传」，默认 `false`。切换只保存偏好，不触发上传。
- [x] 用 `TestApp.openSettings` 验证默认关闭、开启后重开仍开启、关闭后重开仍关闭。扩展 `styleOutsideLedger`，验证导入和回退不改变开关，它也不进入备份。

定向验证：`CalorieNoteTests/HomeStyleTests`、`CalorieNoteTests/RestoreTests/styleOutsideLedger`、`CalorieNoteUITests/OpenBackupTests`。实际发送次数在第 3 步核对。

## 3. 每次打开独立发送一次｜OB01–OB03

修改 [CalorieNoteApp.swift](../../apps/ios/CalorieNote/App/CalorieNoteApp.swift)，新增 [OpenBackup.swift](../../apps/ios/CalorieNote/Transfer/OpenBackup.swift) 和 [OpenBackupTests.swift](../../apps/ios/CalorieNoteTests/OpenBackupTests.swift)。把打开次数判断和发送逻辑放在 `OpenBackup.swift`，便于单测直接传入事件和测试发送函数。

- [x] **认定一次打开。** 在账本就绪后用 `onChange(of: scenePhase, initial: true)` 统一处理首次激活和后续变化，标记保存在 App 层：初始允许触发，首次 `.active` 消耗一次，只有 `.background` 才重新允许触发。忽略 `.inactive` 和重复回调。开关关闭时也消耗本次机会，避免刚开启就上传。
- [x] **等账本可读。** 冷启动在本次 `openDatabase()` 成功后执行，打开失败就结束；从后台返回直接使用现有 `store`。不在通用 `install(_:)`、页面出现或保存记录时触发，避免恢复重建会话也算一次打开。
- [x] **生成当次快照。** 开关开启且当前 `session.writes.canExport` 时，用 [BackupCodec.snapshot(store.days.queue)](../../apps/ios/CalorieNote/Transfer/BackupModel.swift) 一次读取六类数据，异步调用 [LedgerBackup.encoded()](../../apps/ios/CalorieNote/Transfer/LedgerBackup.swift)。沿用快照里的 `createdAt`。不能安全读取或编码失败就跳过，不用空文件或旧文件替代。
- [x] **独立发送。** 每次启动一个异步任务，用普通 `URLSession`（`waitsForConnectivity = false`）向 App 预置的 HTTPS 地址 POST，`Content-Type: application/json`，正文直接用上一步的 `Data`。不等上次上传，不处理保存回执。断网、超时或失败都不重试、不补发，不阻塞记账。
- [x] **定向验证。** 用可控的测试发送函数记录请求。开关关闭、刚开启、短暂失焦、重复激活、翻页及编辑均不增加请求；开启后冷启动一次、从后台返回两次，共三份。挂起首个请求，后一次仍可发出。模拟断网后新增一笔，恢复网络不补发，下次打开只发一份含新记录的账本。打开失败、恢复中不可读或读取失败均无请求。

定向验证：`CalorieNoteTests/OpenBackupTests`、`CalorieNoteUITests/OpenBackupTests`、`CalorieNoteUITests/UpgradeTests`。测试使用隔离地址或替身，真实地址不写进文档和测试。

## 4. 用实际收到的文件恢复｜OB01、OB02、OB05

- [x] 用 `python3 -B tools/open_backup/receiver.py --directory "$(mktemp -d)" --port 8765` 启动本机测试服务，启动时显示接收目录。模拟器 `Testing` 构建通过启动环境 `CALORIE_TEST_BACKUP_URL=http://127.0.0.1:8765/v1/backups` 指向该服务，账本 A、B 分别使用不同的 `CALORIE_TEST_ID`。
- [x] 在 A 导入[虚构样例](../../apps/ios/CalorieNoteTests/Fixtures/backup-v1.json)准备六类数据。开启开关时目录仍为空；冷启动、两次从后台返回后依次有 1、2、3 份 v3。新增一笔仍为 3 份，再次从后台返回，只有第 4 份包含新记录。关闭后重开仍为 4 份。
- [x] 从接收目录取第 3 份原件，在 B 走「数据管理 → 导入 → 从备份文件恢复」，核对预览、二次确认、安全副本和整体覆盖。重开 B 后再导出，与第 3 份逐项比对饮食、模板与顺序、体重、每日详情、历史热量规则和账本偏好。只忽略顶层生成时间，确认没有第 4 份才新增的记录。
- [x] 按下方约定完成统一回归，在本计划记录 OB01–OB05 各自结果及验证环境。原邮件方案的测试结果不计入本次验收。

## 验证与交付

按 [Q82](../current/architecture.md#q82首版自动化测试范围)，只用隔离虚构账本和测试服务。实施开始时用 `xcrun simctl list devices available` 选定一台本地 iPhone 模拟器，整份计划沿用其 `SIM_ID`。在仓库根目录使用 Bash：

```bash
xc=(-project apps/ios/CalorieNote.xcodeproj -scheme CalorieNote
    -destination "platform=iOS Simulator,id=${SIM_ID:?请先设置 SIM_ID}"
    -configuration Testing -parallel-testing-enabled NO)

# 各步只跑对应套件，按上文替换或追加 -only-testing 参数
xcodebuild "${xc[@]}" -only-testing:CalorieNoteTests/OpenBackupTests test

# 全部开发任务完成后、交付前只运行一次
xcodebuild "${xc[@]}" test
```

## 云端接入与取回校验

2026-12-27，[主站后端与私有 OSS](2026-12-26-ios-open-backup-spec.md#上传与保存)已上线，第 1–4 步中的旧路径只适用于原本机接收器。自用构建需将完整 HTTPS 地址单独写一行到 `apps/ios/CalorieNote/OpenBackup.local.txt`。该文件由工程打包，Git 忽略；缺失或地址无效时不发送。已核对本机未签名 Debug 真机构建产物包含正确的地址资源。

用户提供了控制台新增记录及取回的文件。使用 [App 备份解码器](../../apps/ios/CalorieNote/Transfer/LedgerBackup.swift)在本机只读校验，确认为完整 JSON v3，六类数据重新编码后与原件逐字节一致。未将该文件导入任何账本。待在隔离账本完成导入、重开和六类数据比对，不覆盖日常账本。

## 主站新路径联调

2026-12-27，`zhangrh.shop` 自动备份计划 CB05。Xcode 27.3，同一台 iPhone 17 模拟器（iOS 26.5），仅用虚构账本。未接入云端、真机或日常数据库。

- [地址校验](../../apps/ios/CalorieNote/Transfer/OpenBackup.swift)和[请求测试](../../apps/ios/CalorieNoteTests/OpenBackupTests.swift)改为精确匹配 `/api/calorienote/v1/backups`。定向测试 7 项单元与集成、1 项 UI 通过；断网不补传、下次只发当前账本及不可安全读取时跳过由单测验证。
- 主站 `node backend/tools/calorienote-local.mjs` 在回环临时端口运行真实 Express 路由，替身保存原件。`Testing` 的 `CALORIE_TEST_BACKUP_URL` 指向该端口的新路径。隔离账本 A 默认关闭、刚开启均未上传；冷启动和两次后台返回依次收到 1、2、3 份，新增记录和关闭后重开仍为 3 份。
- 将第 3 份原件用系统文件面板导入独立账本 B，核对预览、二次确认及覆盖成功。B 的安全副本只有覆盖前的记录；重开 B 再导出，除顶层 `createdAt` 外六类数据与第 3 份一致，不含 A 后续新增或 B 原有的记录。联调后已停止服务并移除临时 UI 探针。
- 在同一模拟器按 Q82 串行运行一次 `Testing` 全量回归，`xcresult` 确认 **265/265 通过**（193 项单元与集成、72 项 UI），零失败、零跳过。两份改动的 Swift 文件通过 SwiftLint 严格检查。CB05 的临时联调单独计，不包含在 265 项中。
- 回环联调使用 `127.0.0.1`。额外探查发现该模拟器下 IPv6 回环地址未通过既有主机校验；本次只调整路径，不扩展主机白名单。

## 验收记录

2026-12-26，Xcode 27.3，单台 iPhone 17 模拟器（iOS 26.5），Python 3.15.3 本机回环服务。仅用虚构数据和隔离目录，未接入真实服务器或真机。

| 场景 | 结果 | 验证依据 |
| --- | --- | --- |
| OB01 | 通过 | 直接可见、默认关闭、重开保留，导入和回退不改变开关。开启瞬间目录为空，关闭后重开仍为 4 份。 |
| OB02 | 通过 | 冷启动和两次后台返回依次收到 1、2、3 份，前三份除生成时间外内容一致。翻页和新增不增加文件，下一次返回才收到含新增记录的第 4 份。单测覆盖短暂失焦、重复激活和前次请求未完成。 |
| OB03 | 通过 | 开启开关后模拟开库失败，目录仍为空。单测注入断网后正常保存，联网不补发，下次只发最新一份；恢复中、读取出错不发占位或旧文件。 |
| OB04 | 通过 | 接收端 7 项测试通过，覆盖匿名、乱序、重名、中断、写失败和禁止读取删除。联调逐份核对文件名与正文 `createdAt` 的 UTC 毫秒一致。 |
| OB05 | 通过 | 用系统文件面板将第 3 份原件导入 B，完成预览、二次确认和整体覆盖。核实安全副本是原 B；重开后实际导出，除顶层 `createdAt` 外六类数据逐项一致，不含第 4 份的新增记录。 |

独立只读审查未发现阻塞项。两项建议（打开失败无请求、逐份核对时间）已用上述联调确认。开关界面首次定向测试因模拟器占用中断，释放后补跑通过。移除临时探针后，在同一台模拟器串行统一回归一次：单元与集成 187 项、界面 68 项，**255/255 通过**，零失败、零跳过、零运行时警告。Debug 构建与改动文件 SwiftLint 严格检查通过，使用无效示例地址核实了打包资源。
