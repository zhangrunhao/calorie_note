# 热量笔记 1.0 · App Store Connect 提交记录

**2027-01-02 14:25（北京时间）**　iOS 1.0（构建 1）已提交，状态为 **Waiting for Review（等待审核）**。已选择手动发布，尚未上架。

- **TestFlight**　已保存中英文测试说明与反馈邮箱。测试组仅邀请了账号持有人，待本人试用。
- **发布前**　跟进 Apple 审核反馈，核对试用结果及获批构建。审核通过后，由发行方手动发布，再检查目标商店的下载状态。

## App 与发行设置

| 项目 | 已保存的设置 |
| --- | --- |
| Apple ID | `6855360880` |
| Bundle ID | `com.heji.CalorieNote` |
| SKU | `calorie-note-ios-001` |
| 主要语言与类别 | 简体中文，健康健美 |
| 价格与地区 | 免费，选择 174 个国家或地区，排除中国大陆，关闭自动加入新地区 |
| 版权与内容 | 账号持有人已确认本人身份、版权和定价，已声明无第三方内容源 |

## 已保存的文案与截图

两种语言的商店文案均已保存。英文描述注明 App 界面使用简体中文。中文已上传 [6 张截图](../screenshots/zh-Hans/)，英文沿用这组截图。

| 栏位 | 简体中文 | 英语（美国） |
| --- | --- | --- |
| 名称 | [热量笔记](zh-Hans/name.txt) | [Calorie Note – Meal Journal](en-US/name.txt) |
| 副标题 | [记录饮食和体重，按周回看变化](zh-Hans/subtitle.txt) | [Log meals and review your week](en-US/subtitle.txt) |
| 描述 | [中文描述](zh-Hans/description.txt) | [英文描述](en-US/description.txt) |
| 关键词 | [中文关键词](zh-Hans/keywords.txt) | [英文关键词](en-US/keywords.txt) |
| Beta 版 App 描述 | [中文版](zh-Hans/beta-description.txt) | [英文版](en-US/beta-description.txt) |
| 测试内容 | [中文版](zh-Hans/what-to-test.txt) | [英文版](en-US/what-to-test.txt) |
| 隐私政策 | [中文政策](https://static.zhangrh.shop/zhangrh-shop/calorienote/static/app-store/privacy.html) | [英文政策](https://static.zhangrh.shop/zhangrh-shop/calorienote/static/app-store/privacy-en.html) |
| 技术支持 | [中文支持页](https://static.zhangrh.shop/zhangrh-shop/calorienote/static/app-store/support.html) | [英文支持页](https://static.zhangrh.shop/zhangrh-shop/calorienote/static/app-store/support-en.html) |
| 营销网址 | 已清空 | 已清空 |

[英文审核备注](review-notes.txt)列出中文按钮路径，审核无需登录。联系人、电话和邮箱已保存在后台，本文不记录私人联系方式。

各栏位的用途及长度限制见 Apple 的 [App 信息](https://developer.apple.com/cn/help/app-store-connect/reference/app-information/app-information/)、[平台版本信息](https://developer.apple.com/cn/help/app-store-connect/reference/app-information/platform-version-information/) 和 [TestFlight 测试信息](https://developer.apple.com/cn/help/app-store-connect/test-a-beta-version/provide-test-information/)。

## 合规记录

- **年龄分级**　Apple 分级为 9+，不同地区和系统版本的显示可能有差异。[分级说明](https://developer.apple.com/cn/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/)
- **隐私**　已发布“不收集数据”（Data Not Collected）标签。账本保存在本机，用户可手动导出未加密的 JSON 文件。App 内可通过「⋯ → 其他设置 → 隐私政策」离线阅读。[Apple 的数据收集定义](https://developer.apple.com/cn/app-store/app-privacy-details/)
- **医疗设备**　账号持有人已确认并声明本 App 不属于受监管的医疗设备。[医疗设备状态声明](https://developer.apple.com/cn/help/app-store-connect/manage-app-information/declare-regulated-medical-device-status/)
- **欧盟 DSA**　沿用既有非交易商状态，未改动。[交易商身份要求](https://developer.apple.com/cn/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/)
- **出口合规**　仅使用 Apple 操作系统提供的加密，无自研或附加加密。[加密合规文稿](https://developer.apple.com/cn/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/) · [Info.plist 声明](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption)
