// iOS の試験の答え（2026-12-30）。撮影地の読み方（Web の photo-gallery の lib/utils/related.ts・spot.ts・
// visitedCountries.ts・spotAutoLink.ts と api-user/src/badges.ts・geocodeSearch.ts）で答えを出し、JSON に書く。
// Swift の写し（`LocationMatch`・`DerivedSpot.broader`・`VisitedCountries`・`SpotMatcher`・`PlaceChoice`）が
// 同じ答えを出すことを `PlaceTextParityTests` が確かめる。
//
// 使い方（photo-gallery の作業ツリーで。Web の決まりを直したら作り直す）:
//   cp <journey.photo-ios>/Tools/gen-place-text-fixture.ts scripts/
//   npx tsx scripts/gen-place-text-fixture.ts <journey.photo-ios>/Tests/Fixtures/place-text.json
//   rm scripts/gen-place-text-fixture.ts
import { writeFileSync } from "node:fs";
import { photoIsInLocation, sameLocation } from "../lib/utils/related";
import { broaderSpots } from "../lib/utils/spot";
import { countryIn } from "../lib/utils/visitedCountries";
import { collectEntries } from "../lib/utils/collections";
import { countryOfText } from "../api-user/src/badges";
import { mapNominatimResults } from "../api-user/src/geocodeSearch";
import { spotMatcher } from "../lib/utils/spotAutoLink";
import type { Photo } from "../lib/data/photos";

const JP = { country: "日本", country_code: "jp" };
const row = (name: string, display_name: string, address: Record<string, string>, lat = "35.5", lon = "138.8") =>
    ({ name, display_name, address, lat, lon });
const answers = (locale: "ja" | "en", rows: ReturnType<typeof row>[]) =>
    ({ rows: rows.map((r) => r.display_name), results: mapNominatimResults(rows, locale) });

const geocode = [
    answers("ja", [
        row("富士吉田市", "富士吉田市, 山梨県, 403-8601, 日本", { city: "富士吉田市", province: "山梨県", ...JP }),
        row("新倉山浅間公園", "新倉山浅間公園, 浅間二丁目, 富士吉田市, 山梨県, 403-0011, 日本", { city: "富士吉田市", province: "山梨県", ...JP }),
        row("東京タワー", "東京タワー, 4, 芝公園, 港区, 東京都, 105-0011, 日本", { city: "港区", ...JP }),
        row("上高地", "上高地, 長野県, 日本", { province: "長野県", ...JP }),
        row("山中湖村", "山中湖村, 南都留郡, 山梨県, 401-0501, 日本", { village: "山中湖村", county: "南都留郡", province: "山梨県", ...JP }),
        row("九州", "九州, 日本", JP),
        row("山梨県", "山梨県, 日本", { province: "山梨県", ...JP }),
        row("パリ", "パリ, イル＝ド＝フランス, フランス本土, フランス", { city: "パリ", country: "フランス" }),
    ]),
    answers("ja", ["東山区", "伏見区"].map((suburb) =>
        row("八坂神社", `八坂神社, ${suburb}, 京都市, 京都府, 日本`, { suburb, city: "京都市", province: "京都府", ...JP }))),
    answers("ja", ["船津", "大石"].map((quarter) =>
        row("稲荷神社", `稲荷神社, ${quarter}, 富士河口湖町, 南都留郡, 山梨県, 日本`, { quarter, town: "富士河口湖町", province: "山梨県", ...JP }))),
    answers("en", [
        row("Fujiyoshida", "Fujiyoshida, Yamanashi Prefecture, 403-8601, Japan", { city: "Fujiyoshida", province: "Yamanashi Prefecture", country: "Japan", country_code: "jp" }),
        row("Yamanashi Prefecture", "Yamanashi Prefecture, Japan", { province: "Yamanashi Prefecture", country: "Japan", country_code: "jp" }),
        row("Kyoto", "Kyoto, Kyoto Prefecture, Japan", { city: "Kyoto", province: "Kyoto Prefecture", country: "Japan", country_code: "jp" }),
        row("Arakurayama Sengen Park", "Arakurayama Sengen Park, Asama 2-chome, Fujiyoshida, Yamanashi Prefecture, 403-0011, Japan",
            { city: "Fujiyoshida", province: "Yamanashi Prefecture", country: "Japan", country_code: "jp" }),
    ]),
];

const locations = [...new Set([
    ...geocode.flatMap((g) => [...g.rows, ...g.results.map((r) => r.label)]),
    "ルーヴル美術館（パリ フランス）", "Louvre Museum, Paris, France",
    "日本", "Japan", "山梨県", "山梨", "富士吉田市", "富士吉田市, 山梨県, 日本", "山梨県富士吉田市", "山梨県 富士吉田市",
    "403-8601, 日本", "〒403-8601 山梨県富士吉田市", "府中市（広島県）", "府中市, 東京都, 日本", "京都市", "東山区（京都市 京都府）",
    "東山区, 京都市, 京都府, 日本", "中央公園（甲府市 山梨県）", "中央公園（札幌市 北海道）", "中央公園",
    "フランス", "パリ", "パリ, フランス", "フランス, パリ", "パリ, ドイツ, フランス", "オペラ・ガルニエ（パリ）", "フランス ヴェルサイユ",
    "蔵王キツネ村, 南蔵王七ヶ宿線, 福岡八宮, 白石市, 宮城県, 989-0733, 日本", "福岡", "福岡県福岡市", "香川県 観音寺市 高屋神社", "高屋神社",
    "東京 渋谷", "東京渋谷", "Kyoto", "Kyoto, Japan", "Nara Lodge", "Yamanashi", "Yamanashi Prefecture", "Paris", "都", "",
    "ポルト（ポルトガル）", "ポルト, ポルトガル", "トレド (スペイン)", "ポルトガル旅行",
])];
const photos = locations.filter(Boolean).map((location, i) =>
    ({ id: `p${i}`, src: "/x.jpg", location, title: "x", createdAt: "2026-01-01T00:00:00Z" }) as unknown as Photo);
const entries = collectEntries(photos, "location");
/** `locations` の番号の並び */
const hits = (test: (other: string) => boolean) => locations.flatMap((l, i) => (test(l) ? [i] : []));

const matcher = spotMatcher({ v: 1, spots: [{ i: "porto", d: "ポルト", n: "ポルト" }, { i: "toledo", d: "トレド", n: "トレド" }] });
const cases = locations.map((location) => {
    const country = countryIn(location);
    if (country !== countryOfText(location)) throw new Error(`Web とメダルの国が違う: ${location}`);
    return {
        location, country, spot: matcher.match({ location }) ?? null,
        pages: hits((page) => photoIsInLocation(location, page)),
        same: hits((other) => sameLocation(location, other)),
        broader: broaderSpots(location, entries).map((e) => e.label).sort(),
    };
});
writeFileSync(process.argv[2], `{"from":"photo-gallery ec13da6d6","geocode":${JSON.stringify(geocode)},\n"cases":[\n${
    cases.map((c) => JSON.stringify(c)).join(",\n")}\n]}\n`);
console.log(cases.length, "locations");
