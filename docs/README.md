# Calorie Note 文档

**计划 03「日常记录完善」已在 `main` 完成并通过模拟器验收，下一步讨论计划 04「统计与复盘」。** 可离线记录饮食、复用模板与历史、填写每日详情、设置热量目标、从月历选日和记录晨晚重。未迁入真实数据；正式切换前仍以 Notion 为准。

## 下次会话从这里继续

先看[首版路线图 T11–T13](changes/2026-12-18-ios-v1-plan.md)和[产品需求第 4、7 节](current/requirements.md)，讨论热量统计表图与复盘导出。路线图草稿不直接执行。

[测试约定（Q82）](current/architecture.md)：助手只用一台本地 iPhone 模拟器，日常开发只跑相关测试，每个开发任务完成时在同一台上完整回归。发布前由用户通过 TestFlight 测试。

用 Xcode 打开 `apps/ios/CalorieNote.xcodeproj`，选择 `CalorieNote` 和 iPhone 模拟器，按 `⌘R` 运行；`⌘U` 运行隔离测试。见[当前实现和验证边界](current/architecture.md)。

[打开蓝印食单](../prototypes/blue-ledger.html) · [日常记录与月历](../prototypes/blue-ledger.png) · [编辑、缺项与目标设置](../prototypes/blue-panels.png) · [下载已确认版本](../prototypes/blue-ledger-2026-12-18.zip)

原型可离线打开，使用虚构数据，刷新重置。桌面可切换两组画面，各台演示机独立操作；窄屏从首页进入。原型中的撤销入口和体重「无标签」选项不进入 App。历史按创建时间倒序，添加后只给轻提示；每笔体重必选晨重或晚重（Q131）。

## 当前依据

1. [产品需求与首版边界](current/requirements.md) — 先看 Q73 的九项首版范围，再按题号查阅详细规则与计算示例。
2. [首版技术方案](current/architecture.md) — 工程组织、客户端、数据、测试和备份恢复的有效决定。
3. [首版数据模型](current/data-model.md) — 表结构、体重唯一性、复用列表去重与热量合计。

## 归档（按需查阅）

- 计划 03「日常记录完善」：[设计规格](archive/2026-12/2026-12-19-ios-03-daily-records-spec.md) · [实施与自动验收记录](archive/2026-12/2026-12-19-ios-03-daily-records-plan.md)。
- 计划 02「食物库与快捷录入」：[设计规格](archive/2026-12/2026-12-19-ios-02-food-library-spec.md) · [实施与自动验收记录](archive/2026-12/2026-12-19-ios-02-food-library-plan.md)。
- 计划 01「工程基础与饮食记录」：[设计规格](archive/2026-12/2026-12-18-ios-01-food-log-spec.md) · [实施与自动验收记录](archive/2026-12/2026-12-18-ios-01-food-log-plan.md)。

- [蓝印食单选型与封存](archive/2026-12/2026-12-18-blue-ledger.md) — 三版对比、确认范围和浏览器验证边界。
- [第二版交互原型](archive/2026-12/2026-12-18-daily-entry.md) — 封存反馈、试用路径、验证范围及原型边界。
- [饮食记录与首版简化](archive/2026-12/2026-12-18-food-entry.md) — Q112–Q125 的讨论过程与最终取舍，现行规则以 `current/` 为准。
- [数据模型讨论](archive/2026-12/2026-12-17-data-model.md) — Q87–Q111 的边界案例、迁入映射和逐表复核。
- [客户端选型记录](archive/2026-12/2026-12-17-client.md) — 技术方案对比及取舍依据。
- [首版取舍记录](archive/2026-12/2026-12-17-priorities.md) — 已归档的分期依据和建议验收场景。
- [前期调研依据](archive/2026-12/2026-12-17-discovery.md) — 为什么优先保留搜索复用、独立记录和按周回看。

`current/` 保存有效决定，`changes/` 保存还在讨论的材料，`archive/` 保存已结束的调研和讨论。产品需求不代表实现进度。
