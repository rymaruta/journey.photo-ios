import SwiftUI

/// 写真に付ける曲の行（投稿の「詳しい設定」・写真の編集）。付いていれば押すと「曲を変える」「曲を外す」、
/// 無ければ押すと曲を選ぶ画面。選ぶ画面（`SongPickerView`）を開くのは呼ぶ側（`onPick`）
struct SongChoiceRow: View {

    @Binding var song: Photo.Song?
    let onPick: () -> Void

    var body: some View {
        if let song {
            Menu {
                Button { onPick() } label: { Label(L("曲を変える", "Change song"), systemImage: StoryTool.songEntrySymbol) }
                Button(role: .destructive) { self.song = nil } label: { Label(L("曲を外す", "Remove song"), systemImage: "xmark") }
            } label: {
                JPRowLabel(title: L("曲（任意）", "Song (optional)"), systemImage: StoryTool.songEntrySymbol, value: song.title)
            }
            .buttonStyle(JPRowButtonStyle())
        } else {
            Button { onPick() } label: {
                JPRowLabel(title: L("曲（任意）", "Song (optional)"), systemImage: StoryTool.songEntrySymbol,
                           value: L("曲を付ける", "Add a song"))
            }
            .buttonStyle(JPRowButtonStyle())
        }
    }
}
