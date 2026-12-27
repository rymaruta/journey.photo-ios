import SwiftUI

/// 設定の「プライバシー」の1行: **AI への送信に同意する**（2026-11-22 判断・審査 5.1.2(i)・決まりは `AIServerConsent`）。
///
/// - オフにすると同意を取り消す。次にサーバーの AI へ送る前に、同意のシートでまた聞く
/// - オンにすると、送る前と同じ同意のシートを出す（ここで黙って同意にしない。何を送るかを読んでから決める）
/// - 確かめのダイアログは出さない（取り消しは戻せる操作。CLAUDE.md「聞く、選ばせるのは最小に」）
/// - 置き場は「Google などの検索に出さない」の下（自分の情報をどこへ出すかの札）。入切は同じ `JPToggleRow`
struct AIServerConsentSettingRow: View {

    @ObservedObject private var consent = AIServerConsent.shared

    var body: some View {
        JPCardDivider()
        JPToggleRow(title: AIServerConsentText.settingTitle, detail: AIServerConsentText.settingDetail, isOn: binding)
            .accessibilityIdentifier("settings.aiConsent")
    }

    private var binding: Binding<Bool> {
        Binding(get: { consent.isAccepted }, set: { on in
            if on {
                Task { _ = await consent.request() }
            } else {
                consent.revoke()
            }
        })
    }
}

/// 設定の「プライバシー」の1行: **撮影地を探すときに、写真を AI に見せる**（2026-12-26・決まりは `PhotoPlaceConsent`）。
/// オンにすると、投稿の画面と同じ聞くシートを出す。オフにしたら以後送らない
struct PhotoPlaceConsentSettingRow: View {

    @ObservedObject private var consent = PhotoPlaceConsent.shared

    var body: some View {
        JPCardDivider()
        JPToggleRow(title: PhotoPlaceConsentText.settingTitle, detail: PhotoPlaceConsentText.settingDetail, isOn: binding)
            .accessibilityIdentifier("settings.photoPlaceAI")
    }

    private var binding: Binding<Bool> {
        Binding(get: { consent.answer == .accepted }, set: { on in
            if on {
                Task { _ = await consent.request() }
            } else {
                consent.decline()
            }
        })
    }
}

/// 設定の「プライバシー」の1行: 端末に落とした、撮影地を探す部品の大きさと削除（2026-12-27・`PlacePartsCenter`）。
/// 落とす前と、落としていない人には出さない
struct PlacePartsSettingRow: View {

    @ObservedObject private var parts = PlacePartsCenter.shared
    @State private var isConfirming = false

    var body: some View {
        if parts.size > 0 {
            JPCardDivider()
            Button { isConfirming = true } label: {
                JPRowLabel(title: PlacePartsText.title, detail: PlacePartsText.detail, value: OfflineTripBytes.label(Int64(parts.size)), chevron: false,
                           accessory: AnyView(Text(PlacePartsText.remove).font(.subheadline).foregroundStyle(WebTheme.accent)))
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("settings.placeParts")
            .confirmationDialog(PlacePartsText.confirm, isPresented: $isConfirming, titleVisibility: .visible) {
                Button(PlacePartsText.remove, role: .destructive) { parts.removeByUser() }
                Button(L("キャンセル", "Cancel"), role: .cancel) {}
            } message: {
                Text(PlacePartsText.confirmDetail)
            }
        }
    }
}

enum PlacePartsText {
    static var title: String { L("撮影地を探す部品", "Place matching files") }
    static var detail: String { L("iPhone の中で、観光スポットの写真と見比べます", "Compares your photo with spot photos on this iPhone") }
    static var remove: String { L("削除", "Delete") }
    static var confirm: String { L("撮影地を探す部品を削除しますか？", "Delete the place matching files?") }
    /// 削除したあとの動きと、戻し方
    static var confirmDetail: String {
        L("撮影地の候補は、これからも出ます。もう一度使うときは、「\(PhotoPlaceConsentText.settingTitle)」をオフにしてから、オンにしてください。",
          "You\u{2019}ll still get place ideas. To use the files again, turn \u{201C}\(PhotoPlaceConsentText.settingTitle)\u{201D} off and on.")
    }
}
