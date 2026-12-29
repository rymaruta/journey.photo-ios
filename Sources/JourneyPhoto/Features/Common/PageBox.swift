import SwiftUI

/// 箱に入れて積む画面（`PageBox`）。値は「どこを開いたか」、`Input` は開いたあとにも変わる中身（索引や写真）
protocol BoxedPage: Equatable {
    associatedtype Input: Equatable
    associatedtype Page: View
    @MainActor @ViewBuilder func page(_ input: Input) -> Page
}

/// 積む画面の箱。**押した時に1回だけ作り、`boxedDestination` の値にする**（2026-12-28）。
///
/// 県の一覧から観光スポットの頁を開いた直後に、主スレッドが数秒から90秒返らないことがあった。起動して間もない間は、
/// SwiftUI が型ごとの比べ方の表をまだ作り終えていない。その間は `==` が呼ばれず、配列や `@State` を持つ画面の値は、
/// 同じ中身でも「違う」になる。すると、一覧の body → 一覧の行き先の届け直し → 開いた側の行き先のクロージャ →
/// 一覧の値の作り直し → 一覧の body … の輪が、表ができるまで止まらない（Mac の試験 52235025878）。
/// 積む画面が参照1つだけなら（`PageHost`）、表が無くてもバイトが同じなので輪が切れる。
///
/// 開いたあとに届いた中身は `update` で渡し、薄い画面の中身（`PageContent`）が受け取る
@MainActor
final class PageBox<Target: BoxedPage>: ObservableObject {
    /// 薄い画面の中身の印。別の箱に替わったら、中身を状態ごと作り直す（前の画面の絞り込みや位置を残さない）
    nonisolated let id = UUID()
    let target: Target
    @Published private(set) var input: Target.Input

    init(target: Target, input: Target.Input) {
        self.target = target
        self.input = input
    }

    /// 押した所の箱。もう同じ所を開いていれば、その箱のまま（続けて2回押しても積み直さない）
    static func opening(_ target: Target, over current: PageBox?, with input: Target.Input) -> PageBox {
        if let current, current.target == target { return current }
        return PageBox(target: target, input: input)
    }

    /// 同じ中身なら知らせない（描き直さない）
    func update(_ next: Target.Input) {
        guard next != input else { return }
        input = next
    }
}

/// 箱の `Input` に入れる、比べない値（クロージャ）。クロージャは比べられず、描き直すたびに別の値になるので、
/// 変わったとは見なさない。**いつ呼んでも同じことをするクロージャだけに使う**（押した時の値を抱えたものを入れない）
struct Uncompared<Value>: Equatable {
    let value: Value
    init(_ value: Value) { self.value = value }
    static func == (lhs: Self, rhs: Self) -> Bool { true }
}

extension PageBox: Hashable {
    nonisolated static func == (lhs: PageBox, rhs: PageBox) -> Bool { lhs === rhs }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// 積む薄い画面。**参照1つのほかに何も持たせない**（状態、環境、Bool、クロージャを足すと、上の輪が戻る・`PageBoxTests`）
struct PageHost<Target: BoxedPage>: View {
    let box: PageBox<Target>

    var body: some View { PageContent(box: box).id(box.id) }
}

/// 薄い画面の中身。箱の中身が替わったときだけ描き直す
struct PageContent<Target: BoxedPage>: View {
    @ObservedObject var box: PageBox<Target>

    var body: some View { box.target.page(box.input) }
}

extension View {
    /// 箱の画面を積む。`input` は呼ぶ画面の今の値——開いたあとに替わった分も、箱を通して開いた画面に届く
    func boxedDestination<Target: BoxedPage>(item: Binding<PageBox<Target>?>, input: Target.Input) -> some View {
        navigationDestination(item: item) { PageHost(box: $0) }
            .feeds({ item.wrappedValue }, input: input)
    }

    /// 呼ぶ画面の今の値を、開いている箱へ届ける**ただ1つの配線**（ここが無いと、箱は押した時の値のまま）
    func feeds<Target: BoxedPage>(_ box: @escaping () -> PageBox<Target>?, input: Target.Input) -> some View {
        onChange(of: input) { _, next in box()?.update(next) }
    }
}
