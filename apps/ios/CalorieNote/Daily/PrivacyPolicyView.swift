import SwiftUI

struct PrivacyPolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("热量笔记 · 1.0")
                    .font(.subheadline)
                    .foregroundStyle(LedgerInk.muted)
                section("你的账本保存在本机", """
                    你无需注册或登录。你输入的饮食、热量、体重、睡眠质量、备注、目标和常用食物保存在设备上，用于显示记录和计算统计。你可以自行决定填写哪些可选项目。
                    """)
                section("数据何时会离开设备", """
                    热量笔记不会把账本上传给开发者，也没有广告或第三方跟踪。系统可能根据你的设置备份应用数据。你选择的存储服务和分享对象会按各自的规则处理你主动交给它们的文件。
                    """)
                section("导出和恢复", """
                    在「数据管理」导出，或调用「导出完整备份」快捷指令，会生成未加密的 JSON 文件。能打开文件的人可以看到其中的记录。请妥善保管，并检查你自己的快捷指令如何使用文件。

                    从备份恢复会整体替换当前账本，不会合并。恢复、回退和数据库升级时，应用会在本机保留用于保护数据的副本。
                    """)
                section("修改和删除", """
                    删除饮食记录或常用食物后，列表和新导出的备份不再包含该条目。本机数据库可能仍保留标记为已删除的记录。旧副本也可能保留原内容。

                    如要移除应用及其本机数据，请在系统设置中选择「删除 App」。已导出的文件、分享出去的副本和系统备份需另行管理。
                    """)
                section("联系我们", """
                    如有隐私问题，请通过热量笔记 App Store 页面中的「App 支持」联系开发者。请勿发送完整账本或带有个人记录的截屏。
                    """)
                if let license = Self.license {
                    DisclosureGroup("开源许可 · GRDB.swift") {
                        Text(verbatim: license)
                            .font(.footnote)
                            .padding(.top, 8)
                    }
                }
            }
            .foregroundStyle(LedgerInk.navy)
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(LedgerInk.paper.ignoresSafeArea())
        .navigationTitle("隐私政策")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(body).font(.body).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        }
    }

    private static let license = Bundle.main.url(forResource: "GRDB-LICENSE", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
}
