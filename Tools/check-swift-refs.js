#!/usr/bin/env node
/**
 * 型検査の代わりに、**落ちる原因が決まっているもの**だけを見る。
 *
 * コンパイラが無いので型は見られない。ただし SwiftUI で実行時に落ちる形は
 * 種類が限られていて、そのうち2つは構文木から機械で見つけられる:
 *
 *  1. **配られていない `@EnvironmentObject`**
 *     画面が要求する型が、どこからも `.environmentObject(...)` で
 *     配られていないと、その画面を開いた瞬間に落ちる。コンパイルは通る。
 *  2. **同じ型を2か所で宣言している**
 *     これはコンパイルエラーだが、ファイルをまたぐと目で気づけない。
 *  3. **画面に出る文字が日本語だけになっている**
 *     Web 版は ja / en の2つを持つ。片方だけの文字列を足すと、英語の端末で
 *     そこだけ日本語が残る。`L("ja", "en")` か `Labels.*` を通すこと。
 *  4. **`Text` に渡す実行時の文字列に Markdown を書いている**
 *     `Text("**太字**")` が太字になるのは**文字列リテラル**のときだけ。
 *     `L(…)` の戻り値（ただの String）では記号がそのまま見える。
 *  5. **`@MainActor` の型の静的メンバを、テストから呼んでいる**
 *     `XCTestCase` のメソッドは isolation を持たないので
 *     "Call to main actor-isolated static method in a synchronous
 *     nonisolated context" でコンパイルが落ちる。実際に2回踏んだ。
 *
 *     node Tools/check-swift-refs.js Sources
 */
const fs = require("fs");
const path = require("path");
const Parser = require("tree-sitter");
const Swift = require("tree-sitter-swift");

const roots = process.argv.slice(2);
if (roots.length === 0) {
    console.error("使い方: node check-swift-refs.js <Sources> [Tests]");
    process.exit(2);
}
const [sourceRoot, testRoot] = roots;

function walkFiles(dir, out = []) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) walkFiles(full, out);
        else if (entry.name.endsWith(".swift")) out.push(full);
    }
    return out;
}

const parser = new Parser();
parser.setLanguage(Swift);

const files = walkFiles(sourceRoot);

/** 宣言された型 → 宣言したファイル（複数なら重複） */
const declaredIn = new Map();
/** `@EnvironmentObject var x: T` の T → 使っているファイル */
const required = new Map();
/** `.environmentObject(expr)` の expr（識別子） */
const injectedExpressions = new Set();
/** `.environmentObject(Type.shared)` の Type（起動の最初から居る1つを配る形・`PassStore.shared`） */
const injectedShared = new Set();
/** `let/var name = Type(` の name → Type（同じファイル内で解決するため） */
const bindings = new Map();

const problems = [];

for (const file of files) {
    const source = fs.readFileSync(file, "utf8");
    const tree = parser.parse(source);

    // 宣言（ネストした型は `A.B` ではなく素の名前で見る。重複の見落としより
    // 誤検知の方が困るので、ネストは名前に親を付けて区別する）
    (function collect(node, prefix) {
        for (let i = 0; i < node.childCount; i++) {
            const child = node.child(i);
            const kind = child.type;
            // **関数の中の型は数えない。** `func f() { struct Body: Encodable {...} }`
            // は関数ごとに別物で、同じ名前が何度あってもよい（実際、送信する
            // 本文の型を各メソッドに置いている）
            if (kind === "function_declaration" || kind === "init_declaration"
                || kind === "deinit_declaration" || kind === "subscript_declaration") {
                continue;
            }
            if (kind === "class_declaration" || kind === "protocol_declaration") {
                // **`extension` は数えない。** 解析器は `extension` も
                // `class_declaration` として返すので、そのままだと
                // 「同じ型を2回宣言している」と誤報になる
                if (child.text.startsWith("extension")) { collect(child, prefix); continue; }
                const nameNode = child.childForFieldName("name");
                if (nameNode) {
                    const full = prefix ? `${prefix}.${nameNode.text}` : nameNode.text;
                    const list = declaredIn.get(full) ?? [];
                    list.push(file);
                    declaredIn.set(full, list);
                    collect(child, full);
                    continue;
                }
            }
            collect(child, prefix);
        }
    })(tree.rootNode, "");

    // 正規表現で足りるところは正規表現で見る（構文木の型名がバージョンで変わる）
    for (const match of source.matchAll(/@EnvironmentObject\s+(?:private\s+)?var\s+\w+\s*:\s*([A-Za-z_][\w.]*)/g)) {
        const list = required.get(match[1]) ?? [];
        list.push(path.relative(process.cwd(), file));
        required.set(match[1], list);
    }
    for (const match of source.matchAll(/\.environmentObject\(\s*([A-Za-z_]\w*)\s*\)/g)) {
        injectedExpressions.add(match[1]);
    }
    for (const match of source.matchAll(/\.environmentObject\(\s*([A-Z]\w*)\.shared\s*\)/g)) {
        injectedShared.add(match[1]);
    }
    for (const match of source.matchAll(/(?:@StateObject|@State|let|var)\s+(?:private\s+)?var?\s*([a-z]\w*)\s*(?::\s*[\w<>\[\], ?]+)?\s*=\s*([A-Z]\w*)\s*\(/g)) {
        bindings.set(match[1], match[2]);
    }
}

// 3. 画面に出る文字が二言語になっているか
{
    // 文字を受け取る口。ここに日本語の直書きがあれば、英語の端末で日本語が残る
    const uiCall = /\b(Text|Button|Label|TextField|SecureField|Toggle|Section|Picker|Link|navigationTitle|alert)\(\s*"([^"]*[\u3040-\u30ff\u4e00-\u9faf][^"]*)"/g;
    for (const file of files) {
        // 模型と、値だけを持つ層は対象外（画面に出ない）
        if (!file.includes("/Features/") && !file.includes("/App/")) continue;
        const source = fs.readFileSync(file, "utf8");
        for (const match of source.matchAll(uiCall)) {
            problems.push(
                `${path.relative(process.cwd(), file)}: 「${match[2]}」が日本語だけです` +
                `（L("…", "…") か Labels.* を通してください）`
            );
        }
    }
}

// 4. 実行時の文字列に Markdown を書いていないか
{
    const markdownInRuntimeText = /Text\(\s*(?:L\(|Labels\.)[^)]*\*\*/g;
    for (const file of files) {
        const source = fs.readFileSync(file, "utf8");
        for (const match of source.matchAll(markdownInRuntimeText)) {
            problems.push(
                `${path.relative(process.cwd(), file)}: Text に渡す実行時の文字列に ` +
                `Markdown（**）があります（リテラルでないので記号がそのまま見えます）`
            );
        }
    }
}

// 4.5 UIKit の記号を、import 無しで使っていないか
//
// **他のフレームワークから透けて見えることに頼らない。** `import SwiftUI` や
// `import PhotosUI` だけでも UIKit の型が見えることがある（ObjC のモジュールが
// 再輸出するため）が、それは保証ではない。手元（Linux）は Shims/SwiftUI が
// `UIImage` の別名を持っているので必ず通り、**Xcode で初めて
// "cannot find 'UIImage' in scope" になる**種類の間違い。
{
    const uikitSymbols = /\b(UIImage|UIApplication|UIScreen|UIPasteboard|UIDevice|UIColor|UIViewController|UIView|UIFont)\b/;
    for (const file of files) {
        const source = fs.readFileSync(file, "utf8");
        const code = source.split("\n").filter((line) => !line.trim().startsWith("//")).join("\n");
        const found = code.match(uikitSymbols);
        if (found && !/^import UIKit$/m.test(source)) {
            problems.push(
                `${path.relative(process.cwd(), file)}: ${found[1]} を使っていますが ` +
                `import UIKit がありません（手元では Shims が肩代わりするので通り、Xcode で落ちます）`
            );
        }
    }
}

// 4.6 ストーリーを「必ず画像」として描いていないか
//
// **ストーリーは写真とは限らない**（Web は mp4 を受ける）。
// `RemoteImage` に動画の URL を渡すと、読み込みに失敗して**真っ黒のまま**
// になる——落ちないので気づけない。動画かどうかを見る場所は
// `StoryMedia.swift` の1か所に寄せてある。
{
    for (const file of files) {
        if (!file.includes("/Features/Stories/")) continue;
        if (file.endsWith("StoryMedia.swift")) continue;
        const source = fs.readFileSync(file, "utf8");
        if (/RemoteImage\(\s*url:\s*story\./.test(source)) {
            problems.push(
                `${path.relative(process.cwd(), file)}: ストーリーを RemoteImage で直接描いています` +
                `（動画のストーリーが真っ黒になります。StoryMedia / StoryThumb を使ってください）`
            );
        }
    }
}

// 4.6b 地図の「見えている範囲」を知らせていないか
//
// **地図を動かすたびに知らせを出すと、画面が回り続ける。**
// 描き直す → カメラが動いたと知らされる → 知らせる → 描き直す…
// 実機では**マップのタブを押した瞬間にアプリが固まった**
// （CI の UI テストが4分待って応答を得られず落ちた・run 37）。
// 手元の模型は `@Published` を素通しするので、**ここでは絶対に出ない**。
//
// 見えている範囲は描画に要らない（押したときに読めればよい）ので、
// `@Published` を付けない。
{
    for (const file of files) {
        const source = fs.readFileSync(file, "utf8");
        if (/@Published[^\n]*\bvisibleFrame\b/.test(source)) {
            problems.push(
                `${path.relative(process.cwd(), file)}: 地図の見えている範囲を @Published にしています` +
                `（描き直しとカメラの知らせが回り続け、実機でアプリが固まります）`
            );
        }
    }
}

// 4.6c 画面の地を黒にし忘れていないか
//
// `Form` / `List` は既定で**灰色の段**を描く。このアプリは黒地なので、
// 付け忘れた画面だけ**1枚だけ別のアプリに見える**——実機の絵で
// ログイン画面がそうなっていた（run 38）。まとめて直したので、
// 次に画面を足す人が同じ穴に落ちないように見張る。
{
    for (const file of files) {
        if (!file.includes("/Features/")) continue;
        const source = fs.readFileSync(file, "utf8");
        if (!/\b(Form|List)\s*[({]/.test(source)) continue;
        if (source.includes("webScreen()")) continue;
        problems.push(
            `${path.relative(process.cwd(), file)}: Form / List に webScreen() がありません` +
            `（既定の灰色の段が並び、この画面だけ別のアプリに見えます）`
        );
    }
}

// 4.6d 生の日時を、そのまま画面に描いていないか
//
// **サーバーの値をそのまま `Text` に渡さない。** 写真詳細は撮影日を
// 素通しで描いていたので、実機の絵に **`2026-09-19T17:46:27`** と
// 出ていた（run 51）。`date` は `YYYY-MM-DD` で持つ約束だが、
// **時刻まで入っている行が実在する**——出す側で受け止める。
//
// 手元の模型は `Text` の中身を見ないので、**ここでは絶対に出ない**。
// 実機の絵でしか見つからず、しかもその絵は長いあいだ**別の画面を
// 撮っていた**（名前と中身が食い違っていた）ので、誰も見ていなかった。
//
// 通してよいのは、言葉に直す関数を通した値だけ（`TakenDay` /
// `RelativeTime` / `ServerDate` / `NotificationGroups` / `timeAgo`）。
{
    // `Text(photo.date)` `Text("\(item.createdAt)")` のような形を拾う。
    // **関数を通していれば括弧の中に名前が出る**ので、そこで免除する
    const rawDate = /Text\(\s*"?\\?\(?\s*[A-Za-z_][A-Za-z0-9_.?]*\.(date|createdAt|updatedAt|expiresAt|takenOn|at)\b/g;
    const formatters = /(TakenDay|RelativeTime|ServerDate|StoryPlayback|NotificationGroups|timeAgo|ago\(|DateFormatter|formatted)/;
    for (const file of files) {
        if (!file.includes("/Features/")) continue;
        const source = fs.readFileSync(file, "utf8");
        for (const line of source.split("\n")) {
            rawDate.lastIndex = 0;
            if (!rawDate.test(line)) continue;
            if (formatters.test(line)) continue;
            problems.push(
                `${path.relative(process.cwd(), file)}: 生の日時をそのまま描いています` +
                `（\`${line.trim().slice(0, 60)}\`。実機に 2026-09-19T17:46:27 のような値が出ます）`
            );
        }
    }
}

// 4.6e `.borderedProminent` を使っていないか（白地に白い字になる）
//
// 🔴 **このアプリでは、押せることが見えなくなる。** `RootView` が
// `.tint(WebTheme.foreground)`（**白**）を配っているので、
// `.borderedProminent` は**白地**を敷き、その上に SwiftUI が**白い字**を
// 置く——出来上がるのは**ただの白い帯**。
//
// run 60 の実機の絵で2か所見つかった:
//
//   - **同意画面の「同意してはじめる」**——誰もが最初に見る画面の
//     **唯一のボタン**が読めなかった
//   - マイページの「投稿する」——一番上が白い帯だった
//
// 手元の模型（`Shims/`）は修飾子を素通しするので、**ここでは絶対に
// 出ない**。実機の絵でしか見つからない種類（4.6d と同じ）。
//
// Web は白地に**黒い字**（`--accent-text: #07090a`）で、その形は
// `webPrimaryButton()` に在る。**そちらを使う。**
{
    for (const file of files) {
        if (!file.includes("/Features/") && !file.includes("/App/")) continue;
        const source = fs.readFileSync(file, "utf8");
        source.split("\n").forEach((line, i) => {
            if (line.trim().startsWith("//")) return;
            if (!line.includes(".borderedProminent")) return;
            problems.push(
                `${path.relative(process.cwd(), file)}:${i + 1}: ` +
                "`.borderedProminent` は白地に白い字になります" +
                "（`RootView` の tint が白）。`webPrimaryButton()` を使ってください"
            );
        });
    }
}

// 4.6f 実機の絵の巡回から、画面が黙って消えていないか
//
// 🔴 **run 62 で `20-写真の詳細` と `21-人のページ` が丸ごと欠けた。**
// 旅の節を書き直したとき、その後ろにあった写真詳細の節を**巻き添えで
// 消していた**。巡回は「出なければ撮らない」作りなので**赤くならず**、
// 気づけるのは**絵の枚数が減ったこと**だけ——しかも12枚と14枚の違いは
// 目で追いにくい。
//
// **撮るはずの画面を、ここに書いておく。** 減らすなら、この表からも
// 意図して消すことになる（黙っては減らない）。
{
    // タブの4枚（10 ホーム / 11 探す / 13 マップ / 14 マイページ）は
    // 繰り返しの中で名前を組み立てるので、**その1行**を見る
    const wanted = [
        "01-同意画面", "1\\(index)-", "15-マイページ（下）",
        "20-写真の詳細", "21-人のページ", "30-旅の一冊", "31-旅の足取り",
        "40-投稿の2択", "41-ストーリー作成", "42-投稿（写真の編集の入口）",
        "60-撮影スポット", "61-撮影スポット（下）",
        // すれちがい（2026-10-16）
        "80-すれちがいの束", "81-すれちがいのカード（表）", "83-すれちがい帳", "84-すれちがいの写真（全面）",
    ];
    // **`files` は Sources しか見ていない。** 巡回は `UITests/` に在るので
    // 決め打ちで開く（見つからなければ、それ自体を問題として挙げる）
    const walk = "UITests/JourneyPhotoUITests/ScreenshotTests.swift";
    if (!fs.existsSync(walk)) {
        problems.push(`${walk} が見つかりません（実機の絵の巡回そのものが消えています）`);
    } else {
        const source = fs.readFileSync(walk, "utf8");
        const shots = source
            .split("\n")
            .filter((line) => !line.trim().startsWith("//") && line.includes("shoot(app,"))
            .join("\n");
        for (const name of wanted) {
            if (!shots.includes(name)) {
                problems.push(
                    `${walk}: 「${name}」を撮る手が消えています` +
                    "（巡回は出なければ撮らないので赤くなりません。意図して減らすなら 4.6f の表も直してください）"
                );
            }
        }
    }
}

// 4.7 入力と突き合わせる語を、日本語に固定していないか
//
// **その人の言葉で打たせる。** 退会の確認は「削除」と打たせていたので、
// 英語の端末には「Type “削除” to confirm」と出ていた——日本語入力を
// 持たない人は**アプリから退会できない**（審査 5.1.1(v) を見るのは
// たいてい英語の審査官）。比べる語は `L(…)` を通す。
{
    const japanese = /[\u3040-\u30ff\u4e00-\u9faf]/;
    for (const file of files) {
        if (!file.includes("/Features/") && !file.includes("/App/")) continue;
        const source = fs.readFileSync(file, "utf8");
        // コメントは対象外（説明文に日本語が出るのは当たり前）
        const code = source.split("\n").filter((line) => !line.trim().startsWith("//")).join("\n");

        // 1. 直接くらべている: `typed != "削除"`
        for (const match of code.matchAll(/(?:==|!=)\s*"([^"]*)"/g)) {
            if (japanese.test(match[1])) {
                problems.push(
                    `${path.relative(process.cwd(), file)}: 入力と "${match[1]}" を直接比べています` +
                    `（日本語を打てない端末で詰みます。L("…", "…") を通してください）`
                );
            }
        }

        // 2. **定数に入れてから比べている**（こちらが実際に踏んだ形）:
        //    `static let confirmWord = "削除"` ＋ `typed != Self.confirmWord`
        for (const match of code.matchAll(/(?:let|var)\s+(\w+)(?:\s*:\s*String)?\s*=\s*"([^"]*)"/g)) {
            const [, name, value] = match;
            if (!japanese.test(value)) continue;
            const compared = new RegExp(`(?:==|!=)\\s*(?:Self\\.|self\\.)?${name}\\b`);
            if (compared.test(code)) {
                problems.push(
                    `${path.relative(process.cwd(), file)}: 入力と ${name}（"${value}"）を比べています` +
                    `（日本語を打てない端末で詰みます。L("…", "…") を通してください）`
                );
            }
        }
    }
}

// 5. @MainActor の型の静的メンバをテストから呼んでいないか
if (testRoot) {
    const mainActorTypes = new Set();
    for (const file of files) {
        const source = fs.readFileSync(file, "utf8");
        for (const match of source.matchAll(
            /@MainActor\s*(?:\n\s*)?(?:public\s+|internal\s+|private\s+|final\s+)*(?:class|struct|enum|actor)\s+([A-Z]\w*)/g
        )) {
            mainActorTypes.add(match[1]);
        }
    }
    // アクタに属さないと書いた静的メンバ（`nonisolated static func x`）は呼んでよい（2026-11-25 Swift 6）
    const nonisolatedMembers = new Set();
    for (const file of files) {
        const source = fs.readFileSync(file, "utf8");
        for (const match of source.matchAll(/\bnonisolated\s+(?:private\s+|fileprivate\s+)?static\s+(?:func|let|var)\s+(\w+)/g)) {
            nonisolatedMembers.add(match[1]);
        }
    }
    for (const file of walkFiles(testRoot)) {
        const source = fs.readFileSync(file, "utf8");
        // クラスに @MainActor（後ろに注記があってもよい）
        const isMainActorTest = /@MainActor[^\n]*\n\s*(?:final\s+)?class|@MainActor\s*(?:final\s+)?class/.test(source);
        if (isMainActorTest) continue;
        for (const match of source.matchAll(/\b([A-Z]\w*)\.([a-z]\w*)\s*\(/g)) {
            if (nonisolatedMembers.has(match[2])) continue;
            // 試験の関数そのものに @MainActor が付いていれば呼んでよい（直前の func の前の行を見る）
            const before = source.slice(0, match.index);
            const funcAt = before.lastIndexOf("func test");
            if (funcAt >= 0) {
                const lineStart = before.lastIndexOf("\n", funcAt);
                const prevLineStart = before.lastIndexOf("\n", lineStart - 1);
                if (before.slice(prevLineStart, lineStart).includes("@MainActor")) continue;
            }
            if (mainActorTypes.has(match[1])) {
                problems.push(
                    `${path.relative(process.cwd(), file)} が @MainActor の ` +
                    `${match[1]} の静的メンバを呼んでいます` +
                    `（XCTestCase は isolation を持たないのでコンパイルが落ちます）`
                );
            }
        }
    }
}

// 1. 配られていない EnvironmentObject
const injectedTypes = new Set(injectedShared);
for (const name of injectedExpressions) {
    const type = bindings.get(name);
    if (type) injectedTypes.add(type);
}
for (const [type, users] of required) {
    if (!injectedTypes.has(type)) {
        problems.push(
            `@EnvironmentObject の ${type} がどこからも配られていません` +
            `（開いた瞬間に落ちます）: ${[...new Set(users)].join(", ")}`
        );
    }
}

// 2. 同じ型を2か所で宣言していないか
for (const [name, where] of declaredIn) {
    if (where.length > 1) {
        problems.push(`${name} が複数のファイルで宣言されています: ${where.map((f) => path.relative(process.cwd(), f)).join(", ")}`);
    }
}

if (problems.length > 0) {
    for (const problem of problems) console.log(`NG  ${problem}`);
    process.exit(1);
}
console.log(`参照の検査: 問題なし（${files.length} ファイル / 配られている型 ${injectedTypes.size} / 要求している型 ${required.size}）`);
