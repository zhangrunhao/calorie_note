# Calorie Note｜iOS 饮食录入优化实施计划（第一批）

**状态（2026-12-26）：FE01–FE10 已完成并封存。** S09 修正后，经用户授权在原模拟器追加一次全量回归，213/213 通过。参见[模拟器截图](2026-12-26-ios-food-entry.png)及文末验收记录。开发前基线为 `f71a7e9`，以[已确认的设计规格](./2026-12-26-ios-food-entry-spec.md)为准。下文 Q1–Q14 指该规格的局部题号，S01–S15 按规格第 6 节原序编号。

**目标：** 首页进入独立的搜索页和新建页。普通录入一笔成功即回原选日；连续录入可逐笔接着记，保存期间不接受下一笔。复用历史不让当前行换位，每次添加的结果独立上推。

**边界：** 只改本次录入流程及其测试。首页编辑仍用弹框，保留模板管理、改日、删除、热量计算与分级、恢复保护。不改 SQLite v5、备份 v3 或账本偏好，不做邮件备份、粘贴权限、首页改版或 AI。只用虚构数据，不接触日常账本、真机或 Notion。

## 顺序与代码边界

| 顺序 | 交付物 | 前置条件 |
| --- | --- | --- |
| FE01 | 录入来源、模式、返回目标与选日 | 无 |
| FE02 → FE03 → FE04 | 单笔保存、候选快照、逐笔反馈 | 基于 FE01，按顺序调整共用的 `FoodEntryModel` 和旧测试 |
| FE05 → FE06 → FE07 → FE08 | 原生导航、搜索与预填、表单与常用、加载与提示 | 先接通一笔回首页，再完善两页交互，不交付中间状态 |
| FE09 → FE10 | 跨流程验收、一次统一回归与交付记录 | FE01–08 定向验证完成 |

`A/`、`T/`、`U/` 分别指 `apps/ios/` 下的 [CalorieNote](../../../apps/ios/CalorieNote/App/CalorieNoteApp.swift)、[CalorieNoteTests](../../../apps/ios/CalorieNoteTests/TestDatabase.swift)、[CalorieNoteUITests](../../../apps/ios/CalorieNoteUITests/TestApp.swift)。以下新增文件名、类型名与测试标识为实现建议，不另加依赖。[工程](../../../apps/ios/CalorieNote.xcodeproj/project.pbxproj)按目录同步，单测排除 `CalorieNoteApp.swift`、`*View.swift`、`FoodForm.swift` 和 `DayBar.swift`。可单测的规则不要写在这些文件里。

三处不能沿用旧逻辑：

- [FoodEntryModel](../../../apps/ios/CalorieNote/Food/FoodEntryModel.swift) 原先用有无表单回调决定是否清词。预填和首行新建都走表单，必须按**入口**区分。账本重读、候选更新、页面返回是三个不同动作。
- [LedgerWrites](../../../apps/ios/CalorieNote/App/LedgerWrites.swift) 负责恢复期间的写入保护，不负责防止用户连点。取消的是录入页的 `pending` 排队，不是全局写入登记。
- [记饮食](../../../apps/ios/CalorieNote/Food/FoodEntryView.swift) 原先只有一条提示，离开页面就不可见。普通成功提示要交给首页；连续结果不能复用同一个文本槽。

## 共用验证方法

获准实施后先核对工作区和基线，保留已有修改。按[测试约定 Q82](../../current/architecture.md)，用 `xcrun simctl list devices available` 选择一台本地 iPhone 模拟器，整份计划复用同一个 `SIM_ID`。在仓库根目录的 Bash 会话中设置该变量后定义：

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

每项先写或改行为断言，确认旧实现的失败原因，再实现并定向复验；重叠套件可合并。接口调整时同步修改调用方，保持测试目标可编译。不以零用例、跳过、编译失败或模拟器故障作为验收通过。单元和集成用 `TestDatabase`，界面用 `TestApp.launch(id:)` 的隔离 UUID。异步操作按状态有界等待，不靠重复点击或固定延时碰运气。

## FE01 · 一轮录入的状态与去向｜Q1、Q5、Q7–Q9、Q11–Q12

**文件：** `A/Food/FoodEntryModel.swift`、`A/App/LedgerSession.swift`，新增 `A/Food/FoodEntryFlow.swift`、`T/FoodEntryFlowTests.swift`；扩展 `T/LedgerSessionTests.swift`。

- [x] 先用表驱动测试区分「首行新建 / 常用预填 / 历史预填 / 常用直接加 / 历史直接加」与普通、连续两种模式。即使新建名称与候选完全相同，也按实际入口判断。取消、失败、加入常用都不走饮食成功分支。
- [x] 每次 `beginEntry()` 只创建一轮状态，复用 `entryDay`，初始普通、空搜索、成功数 0。两页共享开关，切换不重建草稿或改变焦点。保留表单来源、首次焦点、进入前的搜索状态；仅真正退出至首页时 `finishEntry()` 并重置本轮状态。
- [x] 普通成功直回首页；连续直接加留在列表，预填提交回原结果，首行新建成功才清空、回顶并聚焦。新建页返回只取消草稿。用 `refreshToday` 模拟午夜和后台换日，验证锁定选日、重入和零笔退出。
- [x] 定向：`check T/FoodEntryFlowTests T/LedgerSessionTests`。

## FE02 · 一次只受理一笔，保留恢复保护｜Q6、Q7、Q13–Q14

**文件：** `A/Food/{FoodEntryModel,FoodSubmission,FoodForm,FoodEntryView}.swift`、`A/App/CalorieNoteApp.swift`；复用 `A/App/LedgerWrites.swift`；`T/{FoodEntryModelTests,FoodSubmissionTests,RestoreModelTests}.swift`。

- [x] 用可控保存回调暂停第一笔。改写 `twoTapsOneForm`、`queuedQuickFailure`、`failedReuseThenForm` 对排队的旧预期：同一行、其他行、提交和加入常用互斥。释放后仓储只被调用一次，等待期间的点击不补执行；恢复可用后主动再点才接受第二笔。
- [x] 在主线程点按入口、创建异步任务之前同步判断并登记本次操作，记录来源、目标行或按钮、模式、日期和草稿快照。移除录入页的 `pending` 循环及仅为排队使用的表单续体。快捷添加、新建提交、表单及长按加入常用共用录入页保护；首页编辑继续走原有独立提交保护。
- [x] 每次实际写入只通过 `LedgerWrites` 登记一次，不在 `FoodForm` 和模型双重登记。拒绝登记、校验失败、模板重复、写入失败和成功均正确解除忙态，只有已登记的操作才释放一次。更新 `queuedWritesDrainBeforeSwitch`：用独立已登记操作保留恢复等待覆盖，不能靠重复点录入按钮制造队列。
- [x] 饮食只调用一次 `FoodRepository.save(..., id: nil)`，成功只通知一次 `session.didWrite`。在接受下一笔前取本笔 `DayRepository.rise`；分级、重读或页面刷新失败不能把已提交变成未提交。失败保留可重试的原输入。防止同一草稿再次成功提交。
- [x] 定向：`check T/FoodEntryModelTests T/FoodSubmissionTests T/RestoreModelTests T/FoodRepositoryTests`。

## FE03 · 搜索结果与账本刷新分开｜Q2、Q5–Q6、Q10–Q12

**文件：** `A/Food/{FoodEntryModel,FoodEntryView}.swift`、`A/Library/{ReuseQuery,FoodSpec,TemplateListView}.swift`、`A/App/CalorieNoteApp.swift`；`T/{ReuseQueryTests,FoodEntryModelTests,TemplateTests}.swift`。

- [x] 先用隔离库造出「牛奶500ml、牛奶250ml」两行历史。直接添加第二行、从历史预填修改后提交，分别断言已入账、列表未重新查询或换位；清空重搜才看到最新排序。另测空白、纯空格、只有一个组命中、无命中、未填与 0、同名不同分类及 A→B→A 迟到结果。
- [x] 搜索页按当前查询持有结果快照。空白只展示新建和常用管理，有词隐藏未命中组。保留 `ReuseQuery` 的原文、逐字乱序匹配、去重及创建时间排序；不要为了隐藏历史破坏其他调用方对 `search("")` 的查询契约。
- [x] 分开处理主动搜索、模板变更和饮食保存。历史复用成功不调用全量 `invalidate()`，从新建页返回也不能因 `.task` 重启而重查同一批历史。保留输入版本和请求序号校验，旧结果不得回填已清空的词或改变新焦点。
- [x] 模板变更及时更新常用，按 `FoodSpec.historyID` 去除完全相同的历史项，保留其他行的相对位置并重算分类副标题。兼顾管理页改名或删除后原先被模板隐藏的历史可再出现；必要时分开保留查询时的历史候选和模板过滤后的展示结果。读取失败提供重读，不伪装成无匹配。
- [x] 定向：`check T/ReuseQueryTests T/FoodEntryModelTests T/TemplateTests`。

## FE04 · 逐笔结果、计数与重试｜Q13–Q14

**文件：** `A/Food/FoodEntryModel.swift`、`A/Food/FoodEntryView.swift`，新增 `A/Food/FoodEntryNotices.swift`；`T/FoodEntryModelTests.swift`、新增 `T/FoodEntryNoticesTests.swift`。

- [x] 将 `singleNotice` 的覆盖改成按事件验证，保留跨级、同级不重复提醒、补记不提醒和旧计时器不误删新提示的断言。使用可控时间或显式按 ID 到期，不要求测试等待真实动画。
- [x] 每个受理的添加结果有独立 ID、食物、成功序号或失败原因、可选的本笔跨级说明。仅确认写入成功时计数一次。加入常用、取消和忙态点击不产生饮食提示或笔数。普通成功先交接首页提示再释放本轮，连续模式保留各条结果。
- [x] 模拟鸡蛋成功、牛奶失败、面包成功，验证顺序为第 1 笔、牛奶失败、第 2 笔。保留失败项身份，重试只写牛奶，成功为第 3 笔。覆盖写入后刷新失败只重读、同名两条提示、回首页再开从 1 开始及上一轮迟到回调失效。
- [x] 定向：`check T/FoodEntryNoticesTests T/FoodEntryModelTests T/LedgerSessionTests`。

## FE05 · 原生导航与本轮开关｜Q1、Q7–Q8、Q13

**文件：** `A/App/{CalorieNoteApp,LedgerSession}.swift`、`A/Daily/LedgerView.swift`、`A/Food/{FoodEntryView,FoodForm,FoodEntryModel}.swift`；`U/{TestApp,LedgerTests,ContinuousEntryTests}.swift`。

- [x] 先把 `TestApp.addFood` 改为普通提交后等待原选日首页可操作，不再点 `entry.close`。将主动退出、开启连续录入、等待本笔保存结束拆为明确助手；不以「按钮存在就顺手关闭」掩盖错误跳转。
- [x] 复用根 `NavigationStack`，把两个录入 `sheet` 改为搜索与新建两级目的地。由本轮持有稳定的 `store.makeEntry()` 实例和草稿标识，不在视图重绘时重建。普通成功一次清空录入路径，不逐页 `dismiss()`；保留首页编辑弹框、常用管理和其他设置路径。
- [x] 两页右上角共用「连续录入 / ✓ 连续录入」开关、选中状态与浅蓝底，保留收键盘入口。新建页底部只显示「提交」或「提交并继续」。返回新建的上一级不结束本轮，右滑中断不丢草稿；不用 `onDisappear` 单独判断退出。
- [x] 保存时同时保护导航栏返回和原生交互式返回，空闲时恢复原生右滑。不能只沿用弹框的 `interactiveDismissDisabled`。确认返回首页只结束一次，不改变其他页面返回手势。
- [x] 定向：`check U/LedgerTests/testCreateAndRelaunch U/LedgerTests/testNewEntryInheritsTomorrowWithoutDateField U/ContinuousEntryTests/testDismissWithoutSaving U/ContinuousEntryTests/testDiscardSecondLayer`。原下拉关闭用例迁移为返回、右滑完成与中止。

## FE06 · 搜索热区、预填与键盘｜Q2–Q5、Q8–Q12

**文件：** `A/Food/{FoodEntryView,FoodForm,FoodDraft}.swift`、`A/Library/FoodSpec.swift`；`U/{ContinuousEntryTests,TemplateTests}.swift`、`T/FoodDraftTests.swift`。

- [x] 首次进入自动聚焦搜索，保留拖动收键盘和清空按钮。首行文字与蓝色 `＋` 分别可点，留白不响应；始终只打开草稿。空白名称留空，有词原样带入，数字只作名称。常用管理在清空后可达，即使没有模板。
- [x] 将常用、历史行的名称、热量和行尾 `＋` 分成可区分的触控及辅助功能目标，保留原加号热区、长按历史加入常用、大字号与分类辨认。点正文用 `FoodSpec.draft(on:)` 构造新草稿，不带旧 ID、备注、份量或日期；只有候选行尾 `＋` 直接记账。
- [x] 新建或点名称首次聚焦名称末尾；点热量直接打开数字键盘，有数值全选，未填保持空。沿用兼容 iOS 17 的首次定位方式，限制到目标输入框，不让后续重绘再次全选。用实际键入替换验证，不能只看键盘存在。
- [x] 以来源和返回原因恢复搜索。取消返回，或连续模式下预填提交、直接添加，保留原词、位置和键盘状态；从首行新建并「提交并继续」成功才清词、回顶、聚焦。模板去重导致原行消失时保留相邻可见项。更新 `testRawQueryOnlyCreatesFromArrow` 等旧预期，不删除误触保护断言。
- [x] 定向：`check T/FoodDraftTests U/ContinuousEntryTests/testSearchWithoutMistappingNewAtLargeSize U/ContinuousEntryTests/testNumericName U/ContinuousEntryTests/testScrollDismissesSearchAndClearRefocuses`，另运行本项新加的预填、空组和历史不换位用例。

## FE07 · 新建时独立保存模板｜Q5–Q6、Q8、Q11、Q13

**文件：** `A/Food/{FoodForm,FoodSubmission,FoodEntryModel,FoodEntryView}.swift`、`A/Library/TemplateListView.swift`；`T/{FoodSubmissionTests,TemplateTests}.swift`、`U/TemplateTests.swift`。

- [x] 「更多信息」旁始终可见「加入常用」，保留名称与热量校验。用点按时的名称、热量、分类创建模板，复用 `TemplateRepository.save` 的查重和置顶。模板成功、重复、失败均不提交饮食、不退出表单、不改变模式。编辑页原有日期、删除和保存修改行为不变。
- [x] 只有实际保存了模板才通知 FE03 更新候选。测试新建 150、加入后改为 120，取消或提交两条路径：模板都为 150，饮食分别为零笔或一笔 120。测试从历史原样加入后取消，匹配项只在常用出现，搜索和邻近行位置保留。
- [x] 同步迁移旧的「新建无加入常用」、默认展示历史和空组文案断言。保留模板管理的重排、冲突、重启、长按与原饮食独立性验证。
- [x] 定向：`check T/FoodSubmissionTests T/TemplateTests U/TemplateTests`。

## FE08 · 加载保护与逐条上推的提示｜Q7–Q8、Q13–Q14

**文件：** `A/Food/{FoodEntryView,FoodForm,FoodEntryModel}.swift`、新增 `A/Food/FoodEntryNoticeView.swift`、`A/Daily/LedgerView.swift`、`A/App/CalorieNoteApp.swift`；`U/{TestApp,ContinuousEntryTests,EntrySaveTests,FoodFormTests}.swift`。

- [x] 绑定 FE02 的同一个忙态。仅触发按钮原位显示加载指示且不改行高，同时禁止切换模式、两种返回、进入另一份草稿、所有行添加、提交和加入常用。完成或失败即解除保护，无需等待提示消失；不强制收起键盘。
- [x] 普通成功在首页显示「已添加 · 食物名」。连续结果在可见区域底部、键盘上方叠放；新条从下进入，旧条向上移，不合并、不覆盖、各自到期。提示不推移列表、不拦截操作、不抢焦点。失败项标明食物与重试方式，不能用后一笔成功抹掉失败。
- [x] 慢写、单次失败优先用可控依赖测试。界面若需专门触发，在 `CALORIE_TESTING` 下由隔离测试启动参数控制，设置有限等待和退出路径，默认关闭，正常构建不引入人为延迟。分别验证保存中右滑无效、恢复操作后可右滑、同一食物两条提示同时可见及逐条消失。
- [x] 在跑整套 `ContinuousEntryTests` 前迁移 `testHistoryTaps`、`testReuseKeepsExactQuery` 和 `testScrollHistory`：显式开启连续模式、搜索后再找历史项、逐笔等保存结束。分别断言等待中连点只记一次、完成后原位再点记两次，不能用提示消失代替保存结束。
- [x] 定向范围（分次运行）：`check T/FoodEntryNoticesTests U/ContinuousEntryTests U/EntrySaveTests U/FoodFormTests`。保留截图或短录屏核对提示方向、失败夹在两次成功之间、键盘上方空间及点击期间行位置。

## FE09 · 跨流程验收与旧用例迁移｜规格第 6 节

**文件：** `T/{FoodEntryModelTests,LedgerSessionTests,RestoreModelTests}.swift`、`U/{TestApp,LedgerTests,HomeStyleTests,ContinuousEntryTests,TemplateTests}.swift`；核对以下共用助手调用方。

- [x] 按下表逐项记录实际测试名、数据断言或手势证据。跨午夜用 `refreshToday` 与显式日期，在同一隔离账本查两天明细，覆盖已有一笔、未提交草稿和换日后新加一笔；不更改系统时钟。检查重启、切换账本不会带回旧开关、计数、草稿或提示。
- [x] 排查仍假设默认显示历史、默认连续、提交后需关面板和忙时连点可排队的用例。重点迁移 `LedgerTests.addLongDay`、`testDuplicateEditsAndMoveRemainIndependent`、`HomeStyleTests.checkReuseList` 和长读数用例：先搜索再复用，需多笔时显式开连续，每笔等恢复可操作。保留原始笔数、总量、明细位置和独立编辑断言。
- [x] 定向：`check U/LedgerTests U/HomeStyleTests/testLargeReadingsDoNotOverflow U/HomeStyleTests/testFiveMealsAndLargeText T/FoodEntryModelTests T/LedgerSessionTests T/RestoreModelTests`。共用助手另抽查 `check U/CalendarTests/testChangeDayOnlyWhenEditingSavedEntry U/DailyMetricsTests/testCompactRowAndLargeReadings U/DaySettingsTests/testExclusionPersistsWithoutChangingGradeOrIntake U/RestoreTests/testNewLedgerHasNoRollback U/StatisticsTests/testCorrectionFromWeekAndExclusionChangesOnlyCalories`。已覆盖且未受后续改动影响的定向检查不重复执行。

### 15 项验收索引

| 场景 | 责任任务 | 通过依据 |
| --- | --- | --- |
| S01 直接添加 | FE02、FE05 | 昨天新增恰好一笔，合计正确，直达昨天首页 |
| S02 修改后再记 | FE01、FE06 | 150 改为 120 只增一笔，来源仍 150，取消零写入 |
| S03 从零新建 | FE05、FE06 | 自动聚焦；新建文字和加号只开草稿，失败保留 |
| S04 独立保存模板 | FE02、FE07 | 模板取点按时的值，取消不撤销，重复不覆盖 |
| S05 中途开启连续录入 | FE01、FE05 | 开关跨页同步，两笔即时保存，退出重开为普通 |
| S06 最后一笔切回普通 | FE05、FE08 | 主按钮改回「提交」，直接回首页，不闪过搜索页 |
| S07 取消和键盘 | FE05、FE06 | 右滑中止保留草稿，完成恢复搜索，点数值可直接替换 |
| S08 搜索结果 | FE03、FE06 | 空白无历史，空组隐藏，无命中只有新建，清空恢复管理 |
| S09 同词不同入口 | FE01、FE06 | 直接加与预填保留搜索上下文，首行成功清词回顶聚焦 |
| S10 历史行不换位 | FE03、FE06 | 第二行 250ml 保存完成后原位置再点，均记 250ml，重搜才重排 |
| S11 历史转常用后取消 | FE03、FE07 | 模板保留、同项历史隐藏、列表不突跳、不新增饮食 |
| S12 保存保护 | FE02、FE05、FE08 | 两种模式下慢写仅一次，加载可见，不可返回或排队，失败解锁 |
| S13 提示逐条上推 | FE04、FE08 | 前次保存完成即能再点，两个独立 ID，旧上新下，键盘不动 |
| S14 计数与重试 | FE02、FE04、FE08 | 成功、失败、成功计 2，只重试失败项得 3，刷新不重写，重开从 1 计 |
| S15 跨午夜连续录入 | FE01、FE09 | 三笔都在原日，新日零笔，计数不断，首页仍在原日 |

## FE10 · 统一回归与交付记录

- [x] FE01–09 完成后核对 S01–S15 的证据。在同一台本地 iPhone 模拟器串行执行**一次**全部单元、集成和界面测试。以下第一条只在此处使用，不作子任务检查。

```bash
xcodebuild "${xc[@]}" -configuration Testing -parallel-testing-enabled NO test
xcodebuild "${xc[@]}" -configuration Debug build
swiftlint lint --strict --quiet apps/ios/CalorieNote apps/ios/CalorieNoteTests apps/ios/CalorieNoteUITests
git diff --check
```

- [x] 记录实际基线、Xcode、模拟器机型与系统、`.xcresult`、单元/集成与界面结果、失败、跳过、运行时警告、Debug 构建及静态检查。不要累加定向次数或沿用旧测试总数。失败或受阻时标明原因、影响和未验证项，不将局部复验称为全量通过。
- [x] 验收后同步[产品需求](../../current/requirements.md)、[技术方案](../../current/architecture.md)及[文档入口](../../README.md)，明确产品决定和实际实现，`docs/current/` 每份不超过 300 行。变更结束时再归档规格与计划并修正链接；原反馈仍有其他待讨论项，不随本批整份归档。本次仅在计划完成、验证和独立审查均通过且仍在原分支时，允许一次本地提交；不推送。

## 实施与验证记录（2026-12-26）

**环境：** `main`，基线 `f71a7e9`，Xcode 27.3（27C47），单台 iPhone 17 模拟器，iOS 26.5（23F77）。`Testing` 配置仅用隔离库，未接触日常数据、真机或 Notion。未实测 iOS 17 运行时。SQLite v5、备份 v3 不变。

**定向验证：** FE01–04 的 9 套单元/集成共 40 项通过。FE05–08 核对键盘全选、返回手势、保存保护和提示位置，修正热量未全选、加入常用后失焦和测试助手过早判定回首页等问题。FE09 迁移首页旧历史入口后，两组选测分别为 35/35、5/5。以下记录实际用例，定向次数不计入全量结果。

| 场景 | 对应验证 |
| --- | --- |
| S01、S05、S13 | `EntrySaveTests.testModeSwitchAndStackedNotices`；`FoodEntryNoticesTests.sameNameExpiresByID`；截图核对旧上新下、键盘及按钮位置 |
| S02、S07 | `EntrySaveTests.testCancelAndSubmitEditedHistoryOnAnotherDay`、`ContinuousEntryTests.testDiscardSecondLayer`，核对原 ID、取消与中断右滑 |
| S03、S04 | `TemplateTests.testRawQueryCreatesFromTextOrPlus`、`testSaveTemplateThenCancelOrSubmit`；`FoodEntryModelTests.independentTemplate` |
| S06、S10 | `EntrySaveTests.testHistoryPositionAndPrefill`；`FoodEntryModelTests.stableHistoryAcrossWritesAndTemplateChanges`。核对转场录屏，切回普通提交直接回原选日，未见搜索页闪回 |
| S08、S09 | `ContinuousEntryTests.testScrollDismissesSearchAndClearRefocuses`、`EntrySaveTests.testSameQueryResetsOnlyAfterFirstRowSubmission`，另见下方复验 |
| S11 | `TemplateTests.testPromoteHistoryThenCancel`、`EntrySaveTests.testPromoteScrolledHistoryKeepsNeighborAndCount` |
| S12 | `FoodEntryModelTests.twoTapsOneForm`、`RestoreModelTests.independentWritesDrainBeforeSwitch`、`EntrySaveTests.testSlowFormAndQuickSave`、`FoodFormTests.testSlowSubmitKeepsSubmittedDraft` |
| S14 | `EntrySaveTests.testFailureBetweenSuccesses`、`testRelaunchAndNewLedgerDiscardUnfinishedRound`；`FoodEntryModelTests.failedReuseThenForm`、`retryByPhase` |
| S15 | `FoodEntryModelTests.midnightDuringDraftAndReentry`，显式换日后原日 3 笔、450 kcal，新日零笔 |

**独立审查：** 审查包含未跟踪的新文件。修正了普通成功回首页提前清除失败提示、慢写时键入改变草稿、长按加入常用与饮食提示重叠、同名候选失败时缺少规格四项。保留未过期失败提示的 ID 和原截止时间，提交时保留草稿快照；单测、慢写键入和提示布局定向复验及只读复审通过。

**首次统一回归（`finalall.xcresult`）：未通过。** 151/151 单元与集成、61/62 界面，共 212/213，1 失败、0 跳过、0 运行时警告。S09 从历史预填提交后，已收起的搜索键盘被恢复。单纯增加有界等待仍可复现；隔离录屏及焦点跟踪确认是返回时系统恢复了旧焦点。

**修正与定向复验：** 仅在进入表单前搜索框已失焦时更换该输入框的视图标识，不重建列表或查询。移除诊断输出后，`focusVerify.xcresult` 的 8 项相关界面测试全部通过，0 跳过、0 运行时警告。独立复审、Debug 构建、SwiftLint 0.65.1 严格检查及差异检查通过。

**最终全量回归（`approved-full.xcresult`）：通过。** 经用户单独授权，在原 iPhone 17 模拟器上使用 `Testing` 串行追加一次全量测试。151 项单元与集成测试、62 项界面测试全部通过，共 213 项，0 失败、0 跳过、0 运行时警告。单独核对 S09 的 `testSameQueryResetsOnlyAfterFirstRowSubmission` 为 Passed。计数不叠加参数组合或此前的定向测试。

[本轮模拟器截图](2026-12-26-ios-food-entry.png)从左至右为预填热量全选、原位加载、同名两笔的提示、两次成功间的失败提示。均取自本次全量测试的隔离账本。
