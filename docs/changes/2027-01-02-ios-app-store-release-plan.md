# 热量笔记 iOS 1.0 上线计划

**2027-01-02 14:25（北京时间）**　[App Store Connect](https://appstoreconnect.apple.com/apps/6855360880/distribution/reviewsubmissions) 已接收热量笔记 iOS 1.0（1），显示一个提交项目，状态为「等待审核」。当前未公开上架。TestFlight 用户试用和 Apple 审核可并行，完成后再手动发布。

## 目标与边界

- 免费公开分发，首批选择中国大陆以外 174 个国家或地区，关闭自动加入未来新地区。仅提供简体中文 App 界面，商店说明有简体中文和英语（美国）两种。
- [首版功能](../current/requirements.md#q73首版范围已确认)包括离线录入、目标、体重、睡眠质量、月历和周统计。用户自行设置目标，App 不提供诊断、治疗或减重承诺。
- [日常备份仅由用户手动触发](../current/architecture.md#q86日常备份仅由用户手动触发)。不操作现有手机安装、日常记录或服务器上的历史备份。旧版如已开启自动上传，需要单独关闭旧版开关。
- [交付资料](../../release/ios/1.0/README.md)包含商店文本、审核路径、虚构账本截图和网站副本。审核联系方式只在后台维护。

## 01　代码与验证

- [x] 删除 App 自动上传入口、启动及回前台触发、网络发送和仓库内的测试接收器。旧偏好设为开启也不会出现开关。[工程配置](../../apps/ios/Config/Project.xcconfig)排除本机配置，检查归档不含旧地址和自动上传资源。
- [x] 保留「数据管理 → 导出 → 导出完整备份」和[本地快捷指令导出](../../apps/ios/CalorieNote/Transfer/ExportLedgerIntent.swift)，用户选择保存位置。保留导入预览、整体恢复、回退、升级保护。明文 JSON v3 和 SQLite v5 不变。
- [x] 新增[离线隐私政策](../../apps/ios/CalorieNote/Daily/PrivacyPolicyView.swift)，说明本机记录、软删除、备份、分享和保留范围。加入 GRDB 许可、中文显示名及主 App 隐私清单。核查主程序与 GRDB 清单，偏好和容器元数据用途分别为 CA92.1、C617.1。
- [x] 按 [Q82](../current/architecture.md#q82首版自动化测试范围)在同一台 iPhone 17（iOS 26.5）模拟器上完成一次全量测试。186 项单元与集成、72 项界面测试通过，零失败、零跳过。随后补充隐私政策的删除说明，调整 Release 的标识和签名。原模拟器两项备份界面测试复测通过。SwiftLint 严格检查通过。没有在日常手机或 iOS 17 运行时测试。

## 02　签名、上传与商店页面

- [x] 账号持有人确认身份、版权、联系方式使用范围、普通健康记录用途、定价、地区和手动发布。无需更改账号信息或签署新协议。
- [x] 注册明确的 App ID `com.heji.CalorieNote`。创建 [App Store Connect 记录](https://appstoreconnect.apple.com/apps/6855360880/distribution/info)，Apple ID `6855360880`，SKU `calorie-note-ios-001`。Debug 和 Testing 保留原标识，Release 使用正式标识，安装后账本分开。
- [x] 用 Xcode 27.3 归档 iPhone、iOS 17+ 版本，核查签名、图标、dSYM、隐私清单和资源。Xcode 上传成功，Apple 处理完成，已把构建 1 关联到 iOS 1.0。[上传构建](https://developer.apple.com/cn/help/app-store-connect/manage-builds/upload-builds/)
- [x] 保存[中英文资料与审核备注](../../release/ios/1.0/listing/README.md)和[六张截图](../../release/ios/1.0/screenshots/zh-Hans/)。无需登录。英文商店沿用简体中文界面截图，描述中注明界面语言。版权为 2027 Jing He。审核联系信息已保存，刷新后复核。
- [x] 按 ShotMarker 的公开支持邮箱发布[双语隐私政策和技术支持](../../release/ios/1.0/web/README.md)。四个地址均匿名返回 HTTP 200，Chrome 中已核对标题、联系链接、样式和图标。官网项目 246 项测试通过。
- [x] 2027-01-02 SSH 恢复后已同步[主站介绍页](https://zhangrh.shop/calorienote/)及中英文技术支持和隐私政策。主站五页、商店原有四页与三项资源均返回 HTTP 200，内容核对一致。Chrome 已验证两种视口下的页面往返。两个商店语言的可选营销网址维持留空，未修改送审记录。官网 Git 远端可访问，已核对主分支基线。

## 03　发行与合规

| 核查项 | 2027-01-02 后台结果 |
| --- | --- |
| [价格与地区](https://developer.apple.com/cn/help/app-store-connect/manage-your-apps-availability/manage-availability-for-your-app-on-the-app-store/) | 以美国为基准定价 0 美元，175 个价格均为零。单独核对了地区列表，174 个标记为发布后可用，包含港澳台。只有中国大陆不可用。未提交大陆所需的备案及专项资料 |
| [隐私](https://developer.apple.com/cn/app-store/app-privacy-details/) | 记录保存在本机，无跟踪或开发者服务器上传。已发布「不收集数据」。中英文隐私网址已分别保存 |
| [分级](https://developer.apple.com/cn/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/) | 健康健美，包含健康或保健主题，无医疗或治疗信息。Apple 计算常规分级 9+，部分地区或系统版本不同 |
| [医疗设备](https://developer.apple.com/cn/help/app-store-connect/manage-app-information/declare-regulated-medical-device-status/) | 已按持有人确认，声明在所有国家或地区均不属于受监管医疗设备 |
| [欧盟 DSA](https://developer.apple.com/cn/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/) | 后台已显示此 App 的开发者为非交易商，未改动 |
| [出口合规](https://developer.apple.com/cn/help/app-store-connect/manage-app-information/overview-of-export-compliance/) | 未实现自有或额外加密算法，设备文件保护使用操作系统能力。已回答构建 1 的加密问卷，后台缺项消失。后续构建按实际依赖和功能复核 |

## 04　试用、审核与发布

- [x] [TestFlight](https://appstoreconnect.apple.com/apps/6855360880/testflight) 内部组 Calorie Note 1.0 仅关联构建 1。已填写中英文测试信息和测试内容，只邀请了账号持有人，后台显示 Invited。未开启未来构建自动分发。
- [x] 选择手动发布。核对草稿中仅有热量笔记 1.0（1）后[提交以供审核](https://developer.apple.com/cn/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/)，并打开审核详情核实版本和状态。
- [ ] 用户按[测试路径](../../release/ios/1.0/listing/zh-Hans/what-to-test.txt)试用同一构建。用虚构账本断网录入、编辑、删除和复用，跨日查看周统计，重开后核对目标、体重与睡眠。导出备份后添加辨识记录，先取消导入，再测试整体恢复和回退。记录系统、构建、结果和未解决问题。
- [ ] 跟进审核消息。资料问题按反馈补齐，构建问题记录复现条件并修复，递增构建号并复测后再上传、提审。涉及启动崩溃、数据丢失或意外传输时暂停发布。
- [ ] 试用验收和审核通过后，在「等待开发者发布」状态复核获批构建、免费价格和 174 个目标地区，点「发布此版本」。[手动发布说明](https://developer.apple.com/cn/help/app-store-connect/manage-your-apps-availability/select-an-app-store-version-release-option/)

## 05　上线验证与收尾

- [ ] 发布当天检查每个地区的后台状态，确认继续排除中国大陆。核对公开链接、名称、截图、价格、支持和隐私网址。在目标商店验证下载安装、离线保存、重开和导出。记录未实测的地区。
- [ ] 次日和首周查看审核消息、崩溃信息和支持反馈，工单只记录脱敏问题。若发生丢数、意外传输或大面积崩溃，评估暂停新增下载，保留证据、提示用户保护账本并准备修复版本。不要建议先卸载再重装。
- [ ] 记录审核反馈、发布日期、地区状态和后续维护人。将长期有效结论更新至 `docs/current/`，再按项目约定归档过程材料并修正链接。
