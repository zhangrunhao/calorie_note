# Calorie Note 文档

**iOS 首版已进入日常试用（2026-12-20）。** 计划 01–06 已完成并封存。用户已在本人 iPhone 上使用 App，计划与 Notion 并行记录一段时间，观察实际体验。正式切换前仍以 Notion 为准。

## 下次会话从这里继续

**热量笔记 iOS 1.0（1）已提审（2027-01-02 14:25，北京时间）。** [Apple 审核详情](https://appstoreconnect.apple.com/apps/6855360880/distribution/reviewsubmissions)显示等待审核。免费，选择中国大陆以外 174 个地区，审核通过后手动发布。已邀请账号持有人参加 TestFlight，待本人试用。正式版与原自用版分开，原手机安装和账本未变。[上线计划](changes/2027-01-02-ios-app-store-release-plan.md) · [发布记录与材料](../release/ios/1.0/README.md)。

**需求 13 · 手动备份（2027-01-02）。** 已从 iOS 工程移除服务器自动上传和本机测试接收器。保留「数据管理 → 导出 → 导出完整备份」、整体恢复、回退与本地升级保护。[当前规则 Q86](current/architecture.md#q86日常备份仅由用户手动触发) · [已取消的原方案](archive/2027-01/2027-01-02-ios-open-backup-spec.md) · [历史验收记录](archive/2027-01/2027-01-02-ios-open-backup-plan.md)。

**第二批 · iOS 数据安全（未封存）。** [原设计规格](changes/2026-12-26-ios-data-safety-spec.md) · [DS01–DS10 实施与验收记录](changes/2026-12-26-ios-data-safety-plan.md)。数据库升级保护、导入高版本提示和本地导出动作已实现。[12 月 26 日试用反馈](changes/2026-12-26-ios-trial-feedback.md)第 1 项改为手动备份，原邮件和服务器自动上传方案停止执行。

**第三批 · iOS 首页与热量反馈 HF01–HF09 已封存（2026-12-26）。** [设计规格](archive/2026-12/2026-12-26-ios-home-feedback-spec.md) · [实施与验收记录](archive/2026-12/2026-12-26-ios-home-feedback-plan.md) · [原反馈第 1–4、9 项](archive/2026-12/2026-12-24-ios-trial-feedback.md)。单台 iPhone 17 模拟器全量回归 222 项通过，Debug 构建成功，未安装到真机。SQLite v5、备份 v3 不变。

[首页与明细](archive/2026-12/2026-12-26-ios-home-feedback.png) · [两款表盘边界](archive/2026-12/2026-12-26-ios-home-feedback-dials.png) · [普通月历和周月历](archive/2026-12/2026-12-26-ios-home-feedback-calendar.png)。全天分级改为「减脂范围 / 平稳体重 / 热量超标」，历史仍按归属日目标与差值计算。只填名称按 0 kcal 计，编辑仍为空；无饮食的日期仅首页显示 0，不影响日均。单笔底纹改为 40% / 60% 分界，体重和睡眠单行对齐。下方记录描述此前版本。

**第一批 · iOS 饮食录入优化 FE01–FE10 已封存（2026-12-26）。** [设计规格](archive/2026-12/2026-12-26-ios-food-entry-spec.md) · [实施与验收记录](archive/2026-12/2026-12-26-ios-food-entry-plan.md) · [模拟器实测](archive/2026-12/2026-12-26-ios-food-entry.png)。搜索和新建用独立页面，默认一笔回首页；连续模式逐笔保存，历史复用不换位，提示逐条上推。修正键盘恢复问题后，原 iPhone 17 模拟器全量回归 213 项通过，Debug 构建成功，未安装到真机。下方封存记录描述此前版本。

**iOS 首页与热量统计 HS01–HS10 已封存（2026-12-24）。** [设计规格](archive/2026-12/2026-12-24-ios-home-stats-spec.md) · [实施与验收记录](archive/2026-12/2026-12-24-ios-home-stats-plan.md)。单台 iPhone 17 模拟器统一回归 191 项通过，Debug 构建成功，未安装到真机。账本和备份格式不变。

[首页与体重试算实测](archive/2026-12/2026-12-24-ios-home-stats-home.png) · [年图与跨年周月历实测](archive/2026-12/2026-12-24-ios-home-stats-weeks.png)。首页单行卡片将体重与选日的上周均值比较，睡眠可隐藏。表盘隐藏目标数值与等级标识，在「其他设置」点预览即切换样式。统计默认最近 8 周，点周直达月历；年图一屏最多 52 周，拖动选周后点摘要看月历。两档都按实际跨度铺满。

[首页交互原型](../design-demos/home-compact/index.html) · [两款表盘](../design-demos/home-compact/ab.png) · [热量超出](../design-demos/home-compact/ab-over.png) · [年图选周](../design-demos/home-compact/week-selection.png) · [横屏年图](../design-demos/home-compact/week-wide.png) · [原始 7 项反馈](archive/2026-12/2026-12-23-ios-home-stats-feedback.md)。下方封存记录描述此前实现。

**iOS 日常记录与统计体验优化 DR01–DR13 已封存（2026-12-23）。** [设计规格](archive/2026-12/2026-12-23-ios-daily-review-spec.md) · [实施与验收记录](archive/2026-12/2026-12-23-ios-daily-review-plan.md)。已通过模拟器验收，未安装到真机。 搜索支持逐字乱序，列表首行 `›` 新建、行尾 `＋` 复用；首页并排记体重和睡眠，统一热量目标。点周图经月历回首页改记录。单台 iPhone 17 统一回归 172 项通过，Debug 构建成功，另用虚构账本完成系统文件导入、导出和回退。

**升级前请将旧版完整备份另存到设备外。** SQLite v5 升级及旧版文件导入只去除明确的晚重，保留晨重与无标签体重；旧统计选择全部重置为未排除。新导出和安全副本为 v3，可读合规的 v1、v2。回退不能撤销这次升级。详见[升级与恢复边界](current/architecture.md)。

[交互原型](../prototypes/blue-daily-review.html) · [三屏预览](../prototypes/blue-daily-review.png) · [编辑、搜索与跨月选周](../prototypes/blue-daily-review-detail.png) · [横屏趋势](../prototypes/blue-daily-review-wide.png) · [原始反馈](archive/2026-12/2026-12-22-ios-trial-feedback.md)。

用浏览器打开单个 HTML 文件。桌面各屏共用虚构账本，窄屏从首页进入。试搜「鸡蛋番茄」，对比 `›` 新建和 `＋` 复用；点周图的 11/30，再点月历中的 12/2 回首页。导入、导出和回退仅在页面内模拟，刷新还原。下方封存记录描述的是此前实现。

**iOS 饮食录入、复用与首页明细已封存（2026-12-22）。** 当时支持乱序搜索、标题栏新建和编辑饮食时加入常用。常用、历史只点行尾 `＋` 原样添加；改模板走「管理」，改饮食走首页对应日期的明细。明细底纹按单笔占当日目标的比例显示，超过 50% 转黄、超过 65% 转红，不影响顶部汇总。

[搜索、常用与列表优化](archive/2026-12/2026-12-22-ios-food-entry.md) · [新建入口调整](archive/2026-12/2026-12-22-food-search-mistap.md) · [复用入口与明细底纹](archive/2026-12/2026-12-22-food-reuse-details.md)。最终单台 iPhone 17 模拟器统一回归 152 项通过，Debug 构建成功，未安装到真机。上述 9 项试用反馈不在本次开发范围内。

**iOS 首页样式与连续录入 HE01–HE07 已封存（2026-12-22）。** 首页默认「餐盘圆环」，在「⋯ → 其他设置 → 首页样式」可切换为「半弧刻度」。样式仅存本机，恢复或回退账本不改变选择。已接入餐叉 C 图标和秤面体重行。连续复用保留搜索词，滚动收键盘。

[交互原型](../prototypes/blue-home.html) · [设计规格](archive/2026-12/2026-12-21-ios-home-entry-spec.md) · [实施与验收记录](archive/2026-12/2026-12-21-ios-home-entry-plan.md)。单台 iPhone 17 模拟器统一回归 146 项通过，Debug 构建成功，未安装到真机。

**[首页空白日样式优化](archive/2026-12/2026-12-21-ios-empty-day-plan.md)已封存（2026-12-21）。**无饮食记录时显示居中提示，热量未填与 0 kcal 仍分别展示。移走或删除最后一笔后的界面已在模拟器验证，未安装到真机。

**日常体验优化 UX01–UX09 已封存（2026-12-20）。** 新版已通过单台 iPhone 模拟器验收，尚未安装到真机。 首页汇总前置，体重每天一笔；饮食分两层弹框，名称必填，热量选填。建议升级前先将现有 App 完整备份另存到设备外。新备份为 v2，新版可读取符合规范的 v1 文件。

[已确认的日常体验原型](../prototypes/blue-daily-ux.html) · [设计规格](archive/2026-12/2026-12-20-ios-daily-ux-spec.md) · [UX01–UX09 实施与验收记录](archive/2026-12/2026-12-20-ios-daily-ux-plan.md)。原型使用虚构数据，刷新还原。

**先根据日常使用反馈优化体验，再准备正式发布。** 暂不执行[正式切换清单](current/architecture.md#正式切换清单)。两端不会自动同步，恢复是整体覆盖，不合并。此前已生成并核对 Notion 迁入备份，但不能用它直接覆盖 App 中新增的日常记录。

[隔离演练与验证边界 Q157–Q158](current/architecture.md) · [迁入范围与统一分级 Q64、Q102](current/requirements.md) · [快照和完整备份的区别](current/data-model.md)。

[产品需求 Q146–Q153](current/requirements.md) · [备份与恢复原型](../prototypes/blue-backup.html) · [备份与对比](../prototypes/blue-backup.png) · [恢复与回退](../prototypes/blue-rollback.png)。原型只使用虚构账本，刷新重置，示例文件不能用于正式 App。

[统计与复盘原型](../prototypes/blue-review.html) · [三屏预览](../prototypes/blue-review.png) · [产品需求 Q133–Q145](current/requirements.md)。桌面三屏共用虚构记录，窄屏从周图开始；刷新还原示例。

[测试约定（Q82）](current/architecture.md)：助手只用一台本地 iPhone 模拟器，各子任务只跑相关测试，同一开发计划的全部任务完成后统一做一次全量回归。发布前由用户通过 TestFlight 测试。

用 Xcode 打开 `apps/ios/CalorieNote.xcodeproj`，选择 `CalorieNote` 和 iPhone 模拟器，按 `⌘R` 运行；`⌘U` 运行隔离测试。见[当前实现和验证边界](current/architecture.md)。

[早期蓝印食单原型](../prototypes/blue-ledger.html) · [日常记录与月历](../prototypes/blue-ledger.png) · [编辑、缺项与目标设置](../prototypes/blue-panels.png) · [下载已确认版本](../prototypes/blue-ledger-2026-12-18.zip)

早期原型仅供追溯；份量、晨晚重、录入与设置入口以新版日常体验和现行需求为准。

## 当前依据

1. [产品需求与首版边界](current/requirements.md) — 见 Q73 首版范围及[首版后的需求优先级（P1–P3）](current/requirements.md#首版后的需求优先级)，各项规则按题号查阅。
2. [首版技术方案](current/architecture.md) — 工程组织、客户端、数据、测试和备份恢复。见[数据库升级与备份兼容](current/architecture.md#版本管理与升级保护)，含现状与已确认的后续要求。
3. [首版数据模型](current/data-model.md) — 表结构、体重唯一性、复用列表去重与热量合计。
4. [AI 记账与多端同步](current/ai-sync.md) — 首版后优先级为 P1，分三阶段：A 本地账本 + AI → B 云端副本与只读 Web → C 多端双向同步。尚未开发，见[分阶段待确认事项](changes/2026-12-23-ai-sync.md)。

## 归档（按需查阅）

[第四批 · iOS 粘贴权限申请](archive/2026-12/2026-12-24-ios-paste-permission.md)已撤销（2026-12-26），未实施。

[首版开发路线图与封存记录（T01–T16）](archive/2026-12/2026-12-18-ios-v1-plan.md)

- 计划 06「Notion 历史迁入」：[设计规格](archive/2026-12/2026-12-20-ios-06-notion-import-spec.md) · [实施与验收记录](archive/2026-12/2026-12-20-ios-06-notion-import-plan.md)。
- 计划 05「备份与恢复」：[设计规格](archive/2026-12/2026-12-19-ios-05-backup-restore-spec.md) · [实施与验收记录](archive/2026-12/2026-12-19-ios-05-backup-restore-plan.md)。
- 计划 04「统计与复盘」：[设计规格](archive/2026-12/2026-12-19-ios-04-statistics-review-spec.md) · [实施与验收记录](archive/2026-12/2026-12-19-ios-04-statistics-review-plan.md)。
- 计划 03「日常记录完善」：[设计规格](archive/2026-12/2026-12-19-ios-03-daily-records-spec.md) · [实施与自动验收记录](archive/2026-12/2026-12-19-ios-03-daily-records-plan.md)。
- 计划 02「食物库与快捷录入」：[设计规格](archive/2026-12/2026-12-19-ios-02-food-library-spec.md) · [实施与自动验收记录](archive/2026-12/2026-12-19-ios-02-food-library-plan.md)。
- 计划 01「工程基础与饮食记录」：[设计规格](archive/2026-12/2026-12-18-ios-01-food-log-spec.md) · [实施与自动验收记录](archive/2026-12/2026-12-18-ios-01-food-log-plan.md)。

- [备份与恢复原型确认记录](archive/2026-12/2026-12-19-blue-backup.md) — 三入口、覆盖预览、回退与异常演练的确认范围。
- [统计与复盘原型确认记录](archive/2026-12/2026-12-19-blue-review.md) — 单屏确认范围与浏览器验证边界。
- [蓝印食单选型与封存](archive/2026-12/2026-12-18-blue-ledger.md) — 三版对比、确认范围和浏览器验证边界。
- [第二版交互原型](archive/2026-12/2026-12-18-daily-entry.md) — 封存反馈、试用路径、验证范围及原型边界。
- [饮食记录与首版简化](archive/2026-12/2026-12-18-food-entry.md) — Q112–Q125 的讨论过程与最终取舍，现行规则以 `current/` 为准。
- [数据模型讨论](archive/2026-12/2026-12-17-data-model.md) — Q87–Q111 的边界案例、迁入映射和逐表复核。
- [客户端选型记录](archive/2026-12/2026-12-17-client.md) — 技术方案对比及取舍依据。
- [首版取舍记录](archive/2026-12/2026-12-17-priorities.md) — 已归档的分期依据和建议验收场景。
- [前期调研依据](archive/2026-12/2026-12-17-discovery.md) — 为什么优先保留搜索复用、独立记录和按周回看。

`current/` 保存有效决定，`changes/` 保存进行中的讨论、设计规格和实施计划，`archive/` 保存已结束的过程材料。产品需求不代表实现进度。
