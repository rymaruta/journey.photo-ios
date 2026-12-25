import Foundation

/// 画素を読む試験で、「部品が描けなかった」（1 点も書かれていない絵）と「部品の見た目が違う」を分ける道具。
/// 2026-12-25 判断（札 #817）: `ImageRenderer` が、白の下地まで透明な絵を返した回が Mac で2回あった（run 2141・2213）。
/// 試験は「地が無い」と、部品のせいのような文で落ちていた。全部が透明な絵だけを作り直し、
/// それでも描けなければ、1回ごとの理由を付けて投げる（通したことにはしない）。1 点でも描けていれば、そのまま試験が見る
enum BlankDrawing {
    struct Drawn {
        let rgba: [UInt8]
        /// 描く関数に渡された大きさ。描く関数が呼ばれなければ nil
        let size: CGSize?
    }

    struct Failure: Error, CustomStringConvertible {
        let reasons: [String]
        var description: String {
            "絵が \(reasons.count) 回とも空で、部品の見た目を確かめられない（部品の色の違いではない）。" + reasons.joined(separator: "。")
        }
    }

    static func isBlank(_ rgba: [UInt8]) -> Bool {
        !stride(from: 3, to: rgba.count, by: 4).contains { rgba[$0] != 0 }
    }

    static func retry(attempts: Int = 3, _ draw: () throws -> Drawn) throws -> Drawn {
        var reasons: [String] = []
        for attempt in 1...attempts {
            let drawn = try draw()
            if !isBlank(drawn.rgba) {
                if !reasons.isEmpty { print("BlankDrawing: \(attempt) 回目で描けた。" + reasons.joined(separator: "。")) }
                return drawn
            }
            if let size = drawn.size {
                reasons.append("\(attempt) 回目は \(Int(size.width))×\(Int(size.height)) で描く関数が呼ばれたが、1 点も書かれていない")
            } else {
                reasons.append("\(attempt) 回目は描く関数が呼ばれなかった")
            }
        }
        throw Failure(reasons: reasons)
    }
}
