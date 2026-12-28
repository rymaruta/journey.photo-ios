import Foundation
import SwiftUI
#if os(iOS) && DEBUG
import Darwin
#endif

/// **画面の body が「なぜ」評価し直されたか**を数える（2026-11-14・札 #594 の下調べ。直しではなく、直す前の事実取り）。
///
/// run 1231（`testUsageSurveyProbe`）で、ホームにいない段（地図・DM・投稿）でもホームの格子（`home.tile.body`）が
/// 60〜135 回、ホームの body が数回評価し直されていた。どの状態（`@EnvironmentObject`・`@State`・親から渡された値）
/// の変化が引き金かを、SwiftUI 自身の答え（`View._printChanges()`・body の評価ごとに
/// `GalleryView: @self, _auth changed.` を標準出力に書く）から取る。
///
/// - 画面の body の頭で `let _ = PerfChangeLog.note(Self.self)` を呼ぶ（UI テストのときだけ `_printChanges` を呼ぶ）
/// - 標準出力を管（pipe）につなぎ替え、行を読んで `PerfTimeline` に `chg.<画面>.<理由>` で数える。
///   読んだ行は元の標準出力にもそのまま書く（消さない）
///
/// **UI テストのときだけ**（`-JPPreviewPerfProbe YES`・Debug のみ）。本番は `note` が何もしない
enum PerfChangeLog {

    /// body の評価の理由を書かせる（無効なら何もしない）
    @MainActor
    static func note<V: View>(_ type: V.Type) {
        guard PerfRecorder.shared.isEnabled else { return }
        // 測り用の枝だけ: `_printChanges` は標準出力の管が詰まると主スレッドを待たせる（run 52164897440 の周2）ので使わない。
        // 回数と、頁を開いたあとの分だけ `_printChanges` をファイルに残す（`start`）
        let name = "\(type)"
        PlaceListProbe.shared.hit("b.\(name)")
        #if DEBUG
        if PlaceListProbe.shared.shouldLog(name) { _ = V._printChanges() }
        #endif
    }

    /// `.equatable()` の `==` が「違う」と答えたとき、**渡された値のどれが違ったか**を `chg.<画面>.neq.<値>` で数える
    /// （2026-11-28・札 #594 の2回目の事実取り。`_printChanges` は `@self` としか言わない）。
    /// 写真のような値は1段だけ中まで見る（`chg.HomeFeedTile.neq.photo.likes`）。**UI テストのときだけ**動く。本番は何もしない
    nonisolated static func noteDifferences<T>(_ view: String, _ lhs: T, _ rhs: T) {
        guard PerfRecorder.shared.isEnabled else { return }
        for key in differences(lhs, rhs, depth: 1) { PerfTimeline.shared.count("chg.\(view).neq.\(key)") }
    }

    /// 2つの値で違う所の名前（`photo.likes`・`large`・`siblings.count`）。1回の比較で、名前ごとに1回だけ。
    ///
    /// 2026-11-28（確かめ役の指摘）: 前は値を `String(reflecting:)` で文字にして比べていて、数百枚の写真の並びを
    /// 1枚ずつ文字にしていた（測りたい速さそのものを乱す）。いまは値の `==` で比べ、並びは数が違えば `.count`、
    /// 同じ数なら最初の違いで止まる（`Array` の `==`）。並びの中へは入らない。`==` を持たない値は数えない
    nonisolated static func differences(_ lhs: Any, _ rhs: Any, depth: Int) -> [String] {
        let left = Mirror(reflecting: lhs), right = Mirror(reflecting: rhs)
        var out: [String] = []
        func add(_ name: String) { if !out.contains(name) { out.append(name) } }
        for (a, b) in zip(left.children, right.children) {
            guard let label = a.label, let same = sameValue(a.value, b.value), !same else { continue }
            let child = Mirror(reflecting: a.value)
            if child.displayStyle == .collection || child.displayStyle == .set || child.displayStyle == .dictionary {
                add(child.children.count != Mirror(reflecting: b.value).children.count ? "\(label).count" : label)
                continue
            }
            let inner = depth > 0 && child.displayStyle == .struct ? differences(a.value, b.value, depth: depth - 1) : []
            if inner.isEmpty { add(label) } else { inner.forEach { add("\(label).\($0)") } }
        }
        return out
    }

    /// 同じ型どうしで `==` を持つ値なら比べた結果。持たなければ nil
    private nonisolated static func sameValue(_ lhs: Any, _ rhs: Any) -> Bool? {
        guard let left = lhs as? any Equatable else { return nil }
        return left.isEqual(toAny: rhs)
    }

    /// `_printChanges` の 1 行から数える名前を作る（`chg.GalleryView._auth` など）。形が違えば空。
    ///
    ///     "GalleryView: @self, _auth changed." → ["chg.GalleryView.@self", "chg.GalleryView._auth"]
    ///     "HomeFeedTile: unchanged."           → ["chg.HomeFeedTile.unchanged"]
    static func keys(fromLine line: String) -> [String] {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = text.range(of: ": ") else { return [] }
        let rawView = String(text[..<colon.lowerBound])
        // 総称の型は `<` の前まで（`Foo<Bar>` → `Foo`）。空白を含むものは別の出力
        let view = rawView.split(separator: "<").first.map(String.init) ?? rawView
        guard !view.isEmpty, !view.contains(" ") else { return [] }
        let rest = String(text[colon.upperBound...])
        if rest == "unchanged." { return ["chg.\(view).unchanged"] }
        guard rest.hasSuffix(" changed.") else { return [] }
        let names = rest.dropLast(" changed.".count).components(separatedBy: ", ").filter { !$0.isEmpty }
        return names.map { "chg.\(view).\($0)" }
    }

    #if os(iOS) && DEBUG
    nonisolated(unsafe) private static var started = false

    /// 標準出力を読み始める（`PerfStallWatcher.start` から・主スレッド）
    static func start() {
        guard PerfRecorder.shared.isEnabled, !started else { return }
        started = true
        guard PlaceListProbe.usesPipe else {
            // 標準出力をファイルにつなぎ替える（書く側は待たない）
            fflush(stdout)
            let file = open(PlaceListProbe.changesFile, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
            guard file >= 0 else { return }
            setvbuf(stdout, nil, _IOLBF, 0)
            dup2(file, STDOUT_FILENO)
            close(file)
            return
        }
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return }
        let original = dup(STDOUT_FILENO)
        fflush(stdout)
        // 管につなぐと標準出力は既定でまとめ書きになり、行が遅れて届く（段の境目をまたぐ）。1 行ずつにする
        setvbuf(stdout, nil, _IOLBF, 0)
        guard original >= 0, dup2(fds[1], STDOUT_FILENO) >= 0 else { return }
        close(fds[1])
        let readEnd = fds[0]
        let thread = Thread {
            var pending = Data()
            var buffer = [UInt8](repeating: 0, count: 8192)
            while true {
                let n = read(readEnd, &buffer, buffer.count)
                if n <= 0 { break }
                _ = buffer.withUnsafeBytes { write(original, $0.baseAddress, n) }
                pending.append(contentsOf: buffer[0..<n])
                while let newline = pending.firstIndex(of: 0x0A) {
                    let lineData = pending[pending.startIndex..<newline]
                    pending.removeSubrange(pending.startIndex...newline)
                    guard let line = String(data: lineData, encoding: .utf8) else { continue }
                    for key in keys(fromLine: line) { PerfTimeline.shared.count(key) }
                }
            }
        }
        thread.name = "perf.changes"
        thread.qualityOfService = .utility
        thread.start()
    }
    #else
    static func start() {}
    #endif
}

private extension Equatable {
    /// 型の分からない値と比べる（違う型なら違う）。`PerfChangeLog.differences` だけが使う
    func isEqual(toAny other: Any) -> Bool { (other as? Self).map { $0 == self } ?? false }
}
