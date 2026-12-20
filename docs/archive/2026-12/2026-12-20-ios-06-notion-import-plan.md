# 计划 06｜Notion 历史迁入 · 实施计划

**已按确认的[设计规格](./2026-12-20-ios-06-notion-import-spec.md)完成[路线图 T16](./2026-12-18-ios-v1-plan.md)的开发与虚构数据验收。** 下方保留实施步骤，[实际结果与验证边界](#实际结果与验证边界)见文末。未读取或迁入真实记录。

[产品需求 Q64、Q99–Q103、Q131](../../current/requirements.md) · [技术方案 Q82–Q84、Q157–Q158](../../current/architecture.md) · [完整备份 JSON v1](../../current/data-model.md) · [计划 05 交付边界](2026-12-19-ios-05-backup-restore-plan.md)

**交付标准：** 用虚构的两表分页响应生成完整快照，离线转换成 App 能恢复的备份。在隔离账本中恢复、重开、逐日核对，修改一笔不影响其他记录，最后能回退。漏页、关联不符或对账失败不得交付备份。**本计划止于虚构数据验收，不接触真实记录。**

## 0. 开工检查与验证方式

- [x] 开工时运行 `git status --short --branch`、`git log -1 --oneline`、`python3 --version`、`xcrun simctl list devices available`。编写计划时 `main` 的 HEAD 为 `aa49d2e`，计划 04、05 和本期文档仍有未提交及未跟踪文件。保留现有工作区，不重置、不覆盖，不把上期 110 项通过当成本期结果。
- [x] 只用 Python 3 标准库、现有 iOS 工程和一台本地 iPhone 模拟器。沿用 [Testing scheme](../../../apps/ios/CalorieNote.xcodeproj/xcshareddata/xcschemes/CalorieNote.xcscheme) 和 [TestDatabase](../../../apps/ios/CalorieNoteTests/TestDatabase.swift)。`SIM_ID` 只设在终端。需要安装、改签名或换设备时停止确认。
- [x] 采集测试注入虚构响应，未注册请求立即失败。禁止回退到本机 `ntn`、读取登录态或发起网络请求。CLI 测试使用隔离临时目录和替身进程；无任何真实来源参数。Swift 测试不访问日常账本。

在仓库根目录的 Bash 中使用以下函数。每组先写行为测试，必要时仅补可加载的接口。红灯必须来自目标断言失败，不是导入失败、环境错误或零用例。最小实现后复测、重构，再检查差异。已有 App 行为先做基线验证，不为制造红灯改坏现有实现。

```bash
pycheck() {
  python3 -B -m unittest discover -s tools/notion -p "${1:-test_*.py}" -v
}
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

## T16｜一次性采集、离线转换与跨程序对账

`N/` = `tools/notion/`，`T/` = `apps/ios/CalorieNoteTests/`。16.1–16.6 是同一个开发任务的检查点，开发中仅跑相关测试，T16 完成时执行 Python 全量和同台模拟器 `check all`。

| 新增或调整 | 职责 |
| --- | --- |
| 新增 `N/snapshot.py`、`N/test_snapshot.py` | 快照 v1 严格读写、日期、计数与双向关联校验；采集和离线转换共用。 |
| 新增 `N/convert.py`、`N/test_convert.py`、`N/fixtures/source.json` | 虚构快照、六类业务数据转换、每日侧独立验算与离线入口。不导入采集模块。 |
| 新增 `N/capture.py`、`N/test_capture.py` | 唯一可调用 `ntn` 的入口。分离只读请求、分页、字段提取和快照组装，可注入请求函数。 |
| 新增 `N/files.py`、`N/test_files.py` | 两个入口共用的私有临时文件、校验后发布、不覆盖已有文件及脱敏错误输出。 |
| 新增 `T/Fixtures/notion-v1.json`，调整 [T/RestoreTests.swift](../../../apps/ios/CalorieNoteTests/RestoreTests.swift) | 独立手写的预期备份与 Swift 互通验收。只加入测试资源；不改 App 入口、业务表、迁移、备份格式或既有样例。 |

### 16.1 先固定跨程序样例

- [x] **独立编写输入与期望。** 按[规格第 4、5 节](./2026-12-20-ios-06-notion-import-spec.md)手写两份虚构文件。参考[现有备份样例](../../../apps/ios/CalorieNoteTests/Fixtures/backup-v1.json)的格式，不调用转换器或 Swift 编码器生成期望。明确固定的测试 UUID、采集时刻与不同的转换时刻。
- [x] **固定数量和边界。** 五个连续日期：首日只有日期，次日只有晨晚重，后三日关联同一个「牛奶500ml」，每笔 150 kcal。16.4 的模拟响应将其中一个每日页标为归档；快照中保留该日但不加归档字段。后三日分别有原备注和饮品、仅饮品、仅原备注。另一条食物无关联。预期 `dayCount=5`、`foodCount=2`、`linkCount=3`；备份有三笔独立摄入、零模板、两笔体重、三行详情、一条从次日生效的规则和一个偏好对象。
- [x] **先测 Swift 基线。** 在 `notionFixtureRestores` 中按 [BackupTests](../../../apps/ios/CalorieNoteTests/BackupTests.swift) 的测试 bundle 方式加载手写备份。用 `check CalorieNoteTests/RestoreTests` 证明现有 [RestoreService.prepare(.file)](../../../apps/ios/CalorieNote/Transfer/RestoreService.swift) 可试装且不更改原库。核对预览的起止日、数量和三笔不同 ID。若文件不兼容先纠正样例，不放宽 App 校验。

### 16.2 先拒绝残缺快照，再做业务转换

- [x] **先测 `test_refuse_partial_source`、`test_links_are_bidirectional`。** 运行 `pycheck test_snapshot.py`。从手写输入分别制造未完成标志、计数不符、重复标识、同侧重复关联、断链、两侧同数但对象不同。均须失败；双向各有一次只算一对，真正的空关联允许通过。
- [x] **实现 `read_snapshot(path)` 与共用校验。** 严格校验 UTF-8、类型、版本、每层键集合和显式 `null`。解码时拒绝重复键、非有限值和布尔冒充数字，十进制使用 `Decimal`，不经二进制浮点。日期必须是有效且唯一的 `YYYY-MM-DD`，拒绝时间、范围和空日期。先查重，再分别构建 `(dayId, foodId)` 集合并复算三项计数。不以标志代替关系检查。
- [x] **回归 `test_snapshot_round_trip`。** 快照写回后再严格解码，kg 等十进制值仍为精确的 JSON 数字，不是字符串。覆盖无关联行的三个空业务字段、同内容不同 ID、未知版本、截断、缺键和多键。`pycheck test_snapshot.py` 通过后进入转换。

### 16.3 离线转换与独立对账

- [x] **先测 `test_contract`、`test_links_and_notes`。** 运行 `pycheck test_convert.py`，先看到转换结果不符合手写预期。给 `convert(snapshot, created_at, ...)` 注入测试 UUID 序列；正式转换只取一次当前 UTC 毫秒，每笔用新 UUID。严格比较输出与手写期望的键、数值类型、数组顺序、空值、原文和行时间。使用相同 JSON 排版再做文件字节比对，确保 Swift 测的是同一份内容。
- [x] **生成摄入。** 仅遍历食物侧已验证的日期关联。名称原文保留，纯空白按未填，份量、单笔备注留空；每对一笔，无关联跳过。按 [FoodCategory](../../../apps/ios/CalorieNote/Shared/Codes.swift) 验证八类和未分类。拒绝名称与热量同时空、负数、小数 kcal、超出 `Int64` 或未知枚举。另测两条同名同值食物关联同一天：两笔不同 ID、共 300 kcal，不生成模板。
- [x] **生成每日信息。** 两列 kg 分别写 `morning`、`night`，精确换算正整数克且为 10 的倍数；标签不明、同日同标签重复或精度不符报错。测试五档睡眠、运动原文、三种备注组合和全空。只有睡眠、运动或合成后的备注至少一项有值才写详情，`targetOverrideKcal=null`、`calorieStatsMode=auto`。从饮食、体重和每日详情的最早归属日起写入唯一规则（`targetKcal=2200`、`thresholdDeltaKcal=600`）；偏好 `id=1`、两项均为 `morning`。只有空白日时不出备份。
- [x] **独立验算 `test_reconcile_days`。** 从每日侧按关联取原始食物，逐日核对内容及出现次数、笔数、已知合计、未知与零值笔数，不用生成摄入的循环兼做期望。另查 `Total Calorie`：全未知允许源汇总空或 0，输出仍未知；`0 + 未知` 为 0，`0 + 150 + 未知` 为 150。测试跨日调换等热量的不同食物、漏一笔零、篡改汇总、体重标签或备注，均须拒绝输出。核对详情、规则、偏好及所有行时间等于备份的 `createdAt`；旧目标、旧状态和旧公式不参与对账。
- [x] **输出约束。** 对照 [v1 备份解析](../../../apps/ios/CalorieNote/Transfer/LedgerBackup.swift) 和 [BackupValidation](../../../apps/ios/CalorieNote/Transfer/BackupValidation.swift) 核对九个顶层键、六项结构、整数语法、日期和唯一性，数组按主键排序。禁止写入快照标识、采集时间、关联、汇总和源元数据。复跑 `pycheck test_convert.py` 与 `pycheck test_snapshot.py`。

### 16.4 只读采集器：全程用虚构响应验证

每一行先写负例和成功例，用 `pycheck test_capture.py` 逐组验证。请求替身记录方法、字段和游标；以捕获的参数断言范围，不访问在线接口。接口约束见[规格第 3 节](./2026-12-20-ios-06-notion-import-spec.md)。

| 测试 | 最小实现与通过条件 |
| --- | --- |
| `test_read_only_source` | 仅接受显式指定的两表。`ntn api` 请求限定为读取数据源定义、查询行、读取页面属性；只有查询可用 POST，不允许写入或任意 URL。固定 `2026-12-01` 版，每次查询显式 `archive_status=all` 和所需 `filter_properties`。验证归档保留、回收站不进快照，不取旧目标和状态。错表、权限不足、类型或汇总配置变化即停。 |
| `test_query_pages` | 分表推进游标，短页仍继续；缺游标、重复游标、部分响应、重复页或请求失败即停。每页查 `request_status.type`；即使末页显示结束，也不能接受 `incomplete`。遇查询上限丢弃该段全部结果，以创建时间拆为相邻不重叠区间重取。验证边界记录恰好一次，无法继续拆分时失败。 |
| `test_property_pages` | 两侧各构造超过 25 项的关联。完整属性结果替代内嵌前缀，不追加两次；标题、富文本按顺序拼接，汇总只取末页最终值。覆盖中间页缺失、仍在计算、空值与零值。 |
| `test_source_changed` | 结束时复查字段定义、页面集合和最后编辑时间。增删、编辑、权限变化时整轮作废，不从旧游标续接。即使关联数量相等也逐对核对。 |
| `test_capture_matches_fixture` | 用虚构源页重建 16.1 的快照。两个方向共用临时代号，真无关联食物只保留标识和关联结构，业务键写 `null`。核对通过才置完整标志；注入固定时钟和代号后与手写输入逐字段相等，源 ID、链接和游标不出现。 |

- [x] 全部用例通过后，用采集器生成的虚构快照再跑 16.3 的对账与文件比对，证明采集器和转换器对空值、单位、归档范围及完整性的理解一致。

### 16.5 命令行、失败保护与隐私

- [x] **先测 `test_no_partial_output`、`test_no_overwrite` 和 `test_redacted_errors`。** 运行 `pycheck test_files.py`。覆盖输入损坏、超时、采集或核对失败、磁盘写满、回读不符、目标已存在和发布时被抢占。断言非零退出、未发布半份文件、原文件逐字节不变。用虚构敏感标记检查标准输出和错误输出均不泄露正文、日期、标识、路径、凭据或子进程原始错误。
- [x] **分开两个入口。** 采集必须显式启动，不按库名猜测，不自动触发转换或恢复。转换只读本地快照，缺文件不联网补取。真实文件限制在仓库外的私有目录；解析实际路径，拒绝指向仓库、输入文件或已有目标的输出。用同目录仅本人可读写的临时文件，写完关闭、回读校验后原子发布到不存在的目标，不用会覆盖的重命名。失败清理本次临时文件，重跑不复用残片。
- [x] **离线试转。** 下列命令仅用于 16.1 的虚构输入，不能替换为真实文件。独立解析结果，核对笔数、时间、规则及空模板，确保没有源标识。将实际生成的文件用于 16.6 的文件面板验收，结束后清理本次临时文件。

```bash
out=$(mktemp -d) && python3 -B tools/notion/convert.py \
  --input tools/notion/fixtures/source.json --output "$out/backup.json"
```

### 16.6 Swift 恢复、回退与交付

- [x] **跨程序往返。** 运行 `check CalorieNoteTests/RestoreTests`。用隔离账本 A 执行 `prepare(.file)`、`replace(with:)` 得到 B。关闭重开，用 [BackupCodec.capture](../../../apps/ios/CalorieNote/Transfer/BackupCodec.swift) 捕获账本，再经 `encoded()` 导出和 `BackupV1.decode` 解码，逐项比较六类业务值和行时间；仅新的文件生成时间可变。快照与复盘文件都应拒绝，原账本及安全副本不变。
- [x] **业务结果。** 用 [ReuseQuery](../../../apps/ios/CalorieNote/Library/ReuseQuery.swift) 验证同规格历史只显示一项、模板为空。用 [FoodRepository](../../../apps/ios/CalorieNote/Food/FoodRepository.swift) 只改三日中的一笔，另两日不变；另测同日两笔各 150，删一笔余 150。用 [DayRepository](../../../apps/ios/CalorieNote/Daily/DayRepository.swift) 核对原日期、晨晚重、备注和新日期默认值。补充虚构边界样本：2200、2201、2799、2800 依次绿、黄、黄、红；全未知不分级，自动模式仅计入非今天且合计为正的日期。
- [x] **回退与人工核对。** 修改后得 C，经 `prepare(.safety)` 和确认回退，重开后为 A，唯一可用副本为 C。另用 16.5 的文件在同台模拟器的隔离账本走系统选取、取消、预览、二次确认、重启与回退。注入测试和真实文件面板操作分开记录，未测项不写成通过。
- [x] **最终回归。** 运行 `pycheck`、`check CalorieNoteTests/BackupTests`、`check CalorieNoteTests/RestoreTests` 和同台 `check all`。核对 Python 实跑数与 `OK`、`.xcresult` 中的实际测试数、跳过、失败和运行时警告及 `** TEST SUCCEEDED **`。检查新增文件、`git diff --check`、诊断及测试资源隔离；修改后复测相关用例并重新完整回归。
- [x] **交付记录。** 记录环境、红绿灯证据、实际结果、自查结论及未测边界。先更新 `docs/current/` 的实现事实，再归档规格与计划、修正链接。技术验收不证明真实来源可完整读取；不在本任务中执行[正式切换清单](../../current/architecture.md#正式切换清单)。

## 实际结果与验证边界

2026-12-20，在 `main` 工作区保留原有改动，使用 Python 3.15.3、Xcode 27.3 和一台 iPhone 17（iOS 26.5）模拟器。以下结果来自虚构数据和隔离账本，自查，未委派或提交。

| 验证 | 结果 |
| --- | --- |
| 手写样例 | [虚构快照](../../../tools/notion/fixtures/source.json)和[预期备份](../../../apps/ios/CalorieNoteTests/Fixtures/notion-v1.json)独立编写。Swift 恢复基线 9/9；最终备份与恢复定向测试 12/12。测试资源仅见于 `CalorieNoteTests.xctest`，App 不含脚本或快照。 |
| Python 全量 | **31/31**。覆盖[快照](../../../tools/notion/test_snapshot.py)、[转换](../../../tools/notion/test_convert.py)、[采集](../../../tools/notion/test_capture.py)及[文件和命令行](../../../tools/notion/test_files.py)。CLI 试转后独立核对六项结构、五个独立 UUID、统一操作时间和文件权限。 |
| iOS 全量 | **111/111**，88 项单元/集成、23 项界面，零失败、零跳过、零运行时警告。`notionFixtureRestores` 覆盖重开、再导出、编辑、逐日结果及回退。严格 SwiftLint、Ruff、主语言服务器诊断和差异空白检查通过。 |

**失败与修复。** 先复现浮点精度损失、缺失关联未拒绝、转换结果与预期不同、采集未分页及 CLI 未发布成功文件等缺口。自查另用三条失败测试复现并修复：分段重读丢失已看到的页面、完整关联重读反而变空、编辑时间未变但复查时关联消失。现均拒绝生成快照。

**同台补充验收，不计入 111 项。** 临时 UI 测试通过系统文件面板选取实际 CLI 产物，预览、取消确认后再恢复，饮食数由 0 变 3，重启仍为 3，回退恢复为 0。首次探针按文字命中两个「取消」控件，改用控件标识后完整重跑通过。已移除探针及模拟器中的虚构文件。

**未测边界。** 采集器只通过虚构分页响应和替身进程验证，未用真实 `ntn` 验证在线查询、权限、数量或数据质量。空间不足、超时、回读损坏用注入测试，未实际填满磁盘。未进行真机验证、读取真实记录、迁入演练或覆盖。

## 不随 T16 执行的事项

真实记录读取、隔离迁入演练、正式覆盖各自另行授权。正式切换前暂停旧端录入，独立核对两表数量、最终快照和试用期差异，先有设备外备份和可用回退路径。未完成切换验证前以 Notion 为准，不删除原库。本计划不包含委派、提交、推送、真机或发布。
