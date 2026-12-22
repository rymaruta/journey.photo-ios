import SwiftUI

/// 「地図で囲む」の状態（`TripMapPickView`）。作る流れの状態（`TripCreateModel.map`）が持つので、
/// タブを替えても、日付の段から戻っても、見ていた所と選んだ所が残る
@MainActor
final class TripMapPickModel: ObservableObject {

    /// 地図に置ける観光スポットの全部（描くのは間引いた分・`TripMapLasso.thinned`）
    @Published private(set) var dots: [TripMapLasso.Dot] = []
    /// 指で囲む間（地図は止まる）
    @Published var isDrawing = false {
        didSet { if isDrawing != oldValue { note = nil } }
    }
    @Published private(set) var note: TripMapLasso.Note?
    /// ここで選んだ場所の鍵（「やり直す」で外すのはこれだけ。行きたい場所のタブで選んだ分は残す）
    @Published private(set) var added: Set<String> = []
    /// 外したばかりの点（間引かずに描いておき、押し直せるようにする）
    @Published private(set) var removed: Set<String> = []
    /// いま見えている範囲。まだ地図を出していなければ nil
    @Published var frame: MapFraming.Frame?
    /// 初めの範囲を合わせ終えたか（点が読めてから1度だけ。あとは見ていた所を残す）
    var isPlaced = false
    /// 「やり直す」の回数。変わると、描いた輪も消える（描く層を作り直す）
    @Published private(set) var round = 0

    func setDots(_ dots: [TripMapLasso.Dot]) { self.dots = dots }

    /// 輪の中を選ぶ（もう選んである所に足す）。`loop` は地図の座標（x が経度、y が緯度）。
    /// 中を調べるのは四角で落とした残りだけなので、その場で数えてよい
    func select(inside loop: [CGPoint], trip: TripCreateModel, wished: Set<String>) {
        guard let box = TripMapLasso.bounds(of: loop) else { return }
        apply(TripMapLasso.enclosed(dots, by: loop), center: CGPoint(x: box.midX, y: box.midY), ifEmpty: .nothingInside,
              trip: trip, wished: wished)
    }

    /// 見えている範囲を選ぶ（指で描けないとき、読み上げのとき）
    func selectVisible(trip: TripCreateModel, wished: Set<String>) {
        guard let frame else { return }
        apply(TripMapLasso.visible(dots, in: frame), center: CGPoint(x: frame.longitude, y: frame.latitude),
              ifEmpty: .nothingInView, trip: trip, wished: wished)
    }

    private func apply(_ inside: [TripMapLasso.Dot], center: CGPoint, ifEmpty: TripMapLasso.Note,
                       trip: TripCreateModel, wished: Set<String>) {
        guard !inside.isEmpty else { return note = ifEmpty }
        let choice = TripMapLasso.choose(inside, selected: Set(trip.selected), wished: wished, center: center,
                                         room: TripPicker.pickMax - trip.count)
        for dot in choice.added {
            trip.add(dot.place)
            added.insert(dot.id)
            removed.remove(dot.id)
        }
        note = choice.isCut ? .cut : nil
    }

    func tooSmall() { note = .tooSmall }

    /// 点を押した。選んであれば外し、なければ足す
    func toggle(_ dot: TripMapLasso.Dot, trip: TripCreateModel) {
        let wasOn = trip.isSelected(dot.id)
        guard trip.toggle(dot.place) else { return note = .full }
        if wasOn {
            added.remove(dot.id)
            removed.insert(dot.id)
            note = .removed(dot.place.name)
        } else {
            added.insert(dot.id)
            removed.remove(dot.id)
            note = .added(dot.place.name)
        }
    }

    /// ここで選んだ分が残っているか（「やり直す」を押せるか）
    func canClear(trip: TripCreateModel) -> Bool { trip.selected.contains(where: added.contains) }

    /// ここで選んだ分を全部外す
    func clear(trip: TripCreateModel) {
        for id in trip.selected where added.contains(id) { trip.remove(id) }
        added = []
        removed = []
        note = nil
        round += 1
    }
}
