# 热量笔记 1.0 · 发布记录

**2027-01-02 14:25（北京时间）**　Apple 已收到 iOS 1.0（1）。[审核详情](https://appstoreconnect.apple.com/apps/6855360880/distribution/reviewsubmissions)显示 1 个提交项目，状态为 **Waiting for Review（等待审核）**。本次选择手动发布，尚未开放下载。

## 发布前待办

1. 已向账号持有人发出内部测试邀请，后台显示 Invited。按[试用步骤](listing/zh-Hans/what-to-test.txt)在 TestFlight 核对 1.0（1），只使用虚构数据。若出现数据丢失、启动崩溃或异常传输，暂停发布并记录复现流程。
2. 查看 [App Review](https://appstoreconnect.apple.com/apps/6855360880/distribution/reviewsubmissions) 的反馈。若需要更换二进制，递增构建号，复测受影响的功能并重新上传、选择和提交构建。
3. 用户试用确认且 Apple 审核通过后，核对版本和 174 个地区，执行「发布此版本」。检查目标商店的下载、离线录入、重启和手动导出。记录实际开放地区和时间。

## 提交内容

| 项目 | 结果 |
| --- | --- |
| 版本 | iPhone、iOS 17 起。正式标识 `com.heji.CalorieNote`，Apple ID `6855360880`，SKU `calorie-note-ios-001` |
| 发行 | 公开、免费、无内购。除中国大陆外 174 个国家或地区，包含港澳台。关闭自动加入未来新地区 |
| 资料 | [中英文商店信息](listing/README.md) · [审核备注](listing/review-notes.txt) · [六张原图](screenshots/zh-Hans/)。主要语言简体中文，英文商店沿用中文界面截图 |
| 隐私与支持 | [中文隐私政策](https://static.zhangrh.shop/zhangrh-shop/calorienote/static/app-store/privacy.html) · [中文技术支持](https://static.zhangrh.shop/zhangrh-shop/calorienote/static/app-store/support.html) · [双语链接和离线副本](web/README.md)。在 App 内可通过「其他设置 → 隐私政策」离线阅读 |
| TestFlight | 内部组 Calorie Note 1.0 仅邀请账号持有人，已关联构建 1，未开启未来构建自动分发。已填中英文测试信息 |
| 测试 | 同一台 iPhone 17（iOS 26.5）模拟器一次全量回归通过 258 项，其中单元及集成 186 项、界面 72 项，零跳过。补充删除说明后，两项备份界面测试复测通过。SwiftLint 严格检查通过 |
| 上传 | Xcode 已签名、归档并上传，Apple 已处理构建。归档时基于 `4fd6147` 和当时的工作区改动，相关源码与构建配置随后分别提交为 `a1def19`、`0e013e6`。签名归档、dSYM 和测试报告仅保留在本机，不随素材包分发 |

## 手机和网站

- 原自用版与正式版分别存储。没有备份、覆盖或迁移手机账本，没有删除既有服务或历史备份。原自用版如曾开启「自动上传」，请在旧版「其他设置」中关闭。安装新版不会改变旧版的设置。
- 本次送审包移除了自动上传，保留「数据管理 → 导出 → 导出完整备份」、本地导入与回退、升级保护和快捷指令导出。手动备份为明文 JSON，请自行保管。
- 2027-01-02 已同步[主站介绍页](https://zhangrh.shop/calorienote/)和四个中英文支持与隐私页面，标明已提交审核、暂未上架。五个主站入口和实际提交给 Apple 的四个静态网址均已通过匿名访问验证。商店可选营销网址维持留空。

## 本地复核

在本目录执行 `python3 -B check.py` 校验商店文字、六张截图和四个网页副本。在开发机执行 `python3 -B check.py --archive build/CalorieNote-1.0.xcarchive` 可另行核对签名、标识、版本、隐私清单和旧自动上传资源排除情况。审查状态以 Apple 后台为准。
