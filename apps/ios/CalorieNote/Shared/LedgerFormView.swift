import SwiftUI

struct LedgerFormHeader: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let cancelID: String
    let hideKeyboard: (() -> Void)?

    var body: some View {
        HStack {
            Text(title).font(.custom("STSongti-SC-Bold", size: 26, relativeTo: .title2))
            Spacer()
            if let hideKeyboard {
                Button(action: hideKeyboard) {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .foregroundStyle(LedgerInk.blue).frame(width: 44, height: 44)
                }.accessibilityLabel("收起键盘")
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .accessibilityLabel("取消")
            .accessibilityIdentifier(cancelID)
        }
    }
}

extension View {
    func ledgerField() -> some View {
        self.padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(LedgerInk.muted.opacity(0.6)))
    }
}
