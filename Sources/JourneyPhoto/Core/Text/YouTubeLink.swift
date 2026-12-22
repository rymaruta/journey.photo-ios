import Foundation

/// マイページの曲の「フル尺」（YouTube）の決まり（2026-12-16 owner「曲は30秒の中からじゃなくフル尺の中から選べるように」
/// 「今のもできるし、フル尺もできる」）。
///
/// - 動画は持ち主が YouTube のアプリの「共有」で写したリンクを貼って付ける。**API の鍵は使わない**
///   （検索は YouTube のアプリか Safari で開くだけ。費用と1日の上限が無い）
/// - 流すのは YouTube の埋め込みの再生器（IFrame Player API）。**再生器は見える大きさで出す**
///   （YouTube の決まり: 音だけにしない・200×200 以上・広告をそのまま出す）
/// - ID と流し始めの確かめはサーバーと同じ（`api-user/src/mediaHosts.ts` の `safeYoutubeId`・`safeYoutubeStart`）
enum YouTubeLink {

    /// 流し始めの上限（秒）。サーバーと同じ 24 時間
    static let maxStart = 86_400

    /// 動画の ID の形（YouTube の ID は英数字と - _ の 11 字。幅を持たせてサーバーと同じ 6〜20 字）
    static func validID(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (6...20).contains(id.count),
              id.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return id
    }

    private static let allowed = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

    /// 流し始めの丸め（0 以下・読めない値は頭から＝無し。24 時間まで。小数は切り捨て）
    static func clampStart(_ raw: Double?) -> Int? {
        guard let raw, raw.isFinite, raw >= 1 else { return nil }
        // 上限で切ってから Int にする（リンクの `t=1e300` のような値を先に Int にすると、アプリが落ちる）
        return Int(min(Double(maxStart), raw.rounded(.down)))
    }

    /// 貼った文から動画の ID と流し始めを読む。読めなければ nil。
    /// 受けるのは YouTube と YouTube Music のリンクだけ（`youtu.be/ID`・`watch?v=ID`・`/shorts/ID`・`/embed/ID`・`/live/ID`）。
    /// 文の中にリンクが混ざっていても（共有の文「〇〇 https://youtu.be/…」）拾う
    static func parse(_ text: String) -> (id: String, start: Int?)? {
        let candidates = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { $0.lowercased().contains("youtu") }
        for word in candidates {
            var raw = word
            if !raw.lowercased().hasPrefix("http") { raw = "https://" + raw }
            guard let comps = URLComponents(string: raw), let host = comps.host?.lowercased() else { continue }
            let path = comps.path.split(separator: "/").map(String.init)
            let query = comps.queryItems ?? []
            var id: String?
            if host == "youtu.be" || host == "www.youtu.be" {
                id = path.first
            } else if Self.hosts.contains(host) {
                if path.first == "watch" {
                    id = query.first { $0.name == "v" }?.value
                } else if path.count >= 2, ["shorts", "embed", "live", "v"].contains(path[0]) {
                    id = path[1]
                }
            }
            guard let valid = validID(id) else { continue }
            let t = query.first { $0.name == "t" || $0.name == "start" }?.value
            return (valid, clampStart(t.flatMap(seconds(from:))))
        }
        return nil
    }

    private static let hosts: Set<String> = [
        "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com",
    ]

    /// `t=` の値（「95」「95s」「1m35s」「1h2m3s」）を秒に
    static func seconds(from value: String) -> Double? {
        let v = value.lowercased()
        if let plain = Double(v.hasSuffix("s") ? String(v.dropLast()) : v), !v.contains("m"), !v.contains("h") {
            return plain
        }
        var total = 0.0
        var number = ""
        var found = false
        for ch in v {
            if ch.isNumber { number.append(ch); continue }
            guard let n = Double(number) else { return nil }
            switch ch {
            case "h": total += n * 3600
            case "m": total += n * 60
            case "s": total += n
            default: return nil
            }
            number = ""
            found = true
        }
        guard number.isEmpty, found else { return nil }
        return total
    }

    /// 曲名と歌手名で YouTube を検索する URL（アプリの外で開く。入っていれば YouTube のアプリが開く）
    static func searchURL(title: String, artist: String?) -> URL? {
        var comps = URLComponents(string: "https://www.youtube.com/results")
        let query = [title, artist ?? ""].map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        comps?.queryItems = [URLQueryItem(name: "search_query", value: query)]
        return comps?.url
    }

    /// YouTube で動画を開く URL（流し始めつき）
    static func watchURL(id: String, start: Int?) -> URL? {
        guard let id = validID(id) else { return nil }
        var comps = URLComponents(string: "https://www.youtube.com/watch")
        comps?.queryItems = [URLQueryItem(name: "v", value: id)]
            + ((start ?? 0) > 0 ? [URLQueryItem(name: "t", value: "\(start ?? 0)s")] : [])
        return comps?.url
    }

    /// 「1:05:03」「3:25」の言い方
    static func timeLabel(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// 「1:12 から」「頭から」
    static func startLabel(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return L("頭から", "From the start") }
        return L("\(timeLabel(seconds)) から", "From \(timeLabel(seconds))")
    }

    /// 埋め込みの再生器の頁。**ID は `validID` を通したものだけを埋める**（頁の中に字を差し込むため）
    static func playerHTML(id: String, start: Int?) -> String? {
        guard let id = validID(id) else { return nil }
        let start = max(0, start ?? 0)
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
        <style>html,body{margin:0;padding:0;height:100%;background:#000;overflow:hidden}#p{position:absolute;inset:0;width:100%;height:100%}</style>
        </head><body><div id="p"></div>
        <script>
        var player=null;
        function post(m){try{window.webkit.messageHandlers.yt.postMessage(m)}catch(e){}}
        function onYouTubeIframeAPIReady(){
          player=new YT.Player('p',{videoId:'\(id)',playerVars:{start:\(start),playsinline:1,rel:0,autoplay:1},
            events:{
              onReady:function(e){post({t:'ready',d:e.target.getDuration()});e.target.playVideo();},
              onStateChange:function(e){post({t:'state',s:e.data});},
              onError:function(e){post({t:'error',c:e.data});}
            }});
        }
        setInterval(function(){if(player&&player.getCurrentTime){post({t:'time',c:player.getCurrentTime(),d:player.getDuration()});}},500);
        </script>
        <script src="https://www.youtube.com/iframe_api"></script>
        </body></html>
        """
    }

    /// 埋め込みの頁の土台。**YouTube は呼び元の分からない埋め込みを断る**（エラー 152・153）ので、サイトの URL を土台にする
    static let embedBaseURL = URL(string: "https://journey-photo.com/")
}
