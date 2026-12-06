#!/usr/bin/env python3
"""スタンプ帳の「道の駅」の段に使う、全国の駅の表を作る（札 #829・2026-12-06）。

出典と決まり（2026-12-06 にそれぞれの頁で確かめた）:
- 駅の一覧（名前、県、所在地、登録年月）: 国土交通省「「道の駅」一覧」
  https://www.mlit.go.jp/road/Michi-no-Eki/list.html の file/list.xlsx を加工して作成
  （国土交通省ウェブサイトのコンテンツは「公共データ利用規約（第1.0版）」（PDL1.0）に準拠。2026-12-06 に
  https://www.mlit.go.jp/link.html と別のルールの一覧 https://www.mlit.go.jp/page/kanbo01_hy_003657.html で確かめた。
  道の駅の一覧は別のルールの一覧に無い。出典を書く）。
  **一覧にある駅だけを載せる**（登録が取り消された駅は載せない）。駅の並びは一覧の並び（県ごと、登録の順）
- 位置: Wikidata（CC0）の「道の駅」（Q1187691）の項目の座標（P625）。一覧の駅と、県と名前で突き合わせる
- Wikidata に無い・座標の無い駅は、所在地の市区町村の役所の位置（同梱の `japan-municipal-offices.json`、
  作り方は `Tools/generate-municipal-offices.py`）で代える。その行は「位置はおおよそ」の印を付ける
- 2026-11 に札 #829 で決めたとおり、国土数値情報の道の駅（P35）は使わない（非商用、2019年時点）

使い方:
  python3 Tools/generate-michi-stations.py Sources/JourneyPhoto/Resources/michi-stations.json
  （国土交通省の xlsx と Wikidata の答えを取りに行く。手元の物を使うなら --xlsx <list.xlsx> --wikidata <答えの JSON>）
外部のパッケージ: なし（xlsx は zip と XML のまま読む）
名乗り: User-Agent はサイトの URL だけ（CLAUDE.md・ship-fix「担当の決まり」）

出力（`MichiStation.parse` が読む）:
  {"source": {...出典と日付...},
   "stations": [[id, 県の番号(1-47・RegionList.prefectures の並び), 駅名, 所在地, 緯度, 経度, 登録年月("YYYY-MM"), おおよそ(0/1)], ...]}
  id は Wikidata の Q の番号（突き合わせた駅）か、県と名前から作る "m" + 8桁（突き合わせなかった駅）。押した記録が持つ鍵なので、
  **作り直すときは前の表（出力先にある表、または --previous）の id を、県と名前で探して引き継ぐ**（Wikidata の突き合わせが
  変わっても、押した記録が別の駅や「表に無い駅」にならないように・2026-12-06 確かめ役の指摘）
"""
import argparse
import hashlib
import json
import math
import re
import sys
import unicodedata
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from io import BytesIO
from pathlib import Path

MLIT_PAGE = 'https://www.mlit.go.jp/road/Michi-no-Eki/list.html'
MLIT_XLSX = 'https://www.mlit.go.jp/road/Michi-no-Eki/file/list.xlsx'
WIKIDATA_SPARQL = 'https://query.wikidata.org/sparql'
USER_AGENT = 'journey-photo-tools/1.0 (https://journey-photo.com)'

# 県の並び（`RegionList.prefectures` と同じ。JIS の順）
PREFECTURES = [
    '北海道', '青森県', '岩手県', '宮城県', '秋田県', '山形県', '福島県', '茨城県', '栃木県', '群馬県', '埼玉県', '千葉県',
    '東京都', '神奈川県', '新潟県', '富山県', '石川県', '福井県', '山梨県', '長野県', '岐阜県', '静岡県', '愛知県', '三重県',
    '滋賀県', '京都府', '大阪府', '兵庫県', '奈良県', '和歌山県', '鳥取県', '島根県', '岡山県', '広島県', '山口県', '徳島県',
    '香川県', '愛媛県', '高知県', '福岡県', '佐賀県', '長崎県', '熊本県', '大分県', '宮崎県', '鹿児島県', '沖縄県',
]

SPARQL = """
SELECT ?s ?label ?coord ?prefLabel ?dissolved WHERE {
  ?s wdt:P31 wd:Q1187691 .
  OPTIONAL { ?s rdfs:label ?label FILTER(LANG(?label) = "ja") }
  OPTIONAL { ?s wdt:P625 ?coord }
  OPTIONAL { ?s wdt:P131* ?pref . ?pref wdt:P31 wd:Q50337 . ?pref rdfs:label ?prefLabel FILTER(LANG(?prefLabel) = "ja") }
  OPTIONAL { ?s wdt:P576 ?dissolved }
}
"""


def fetch(url, accept=None):
    req = urllib.request.Request(url, headers={'User-Agent': USER_AGENT, **({'Accept': accept} if accept else {})})
    with urllib.request.urlopen(req, timeout=120) as res:
        return res.read()


def norm(name):
    """突き合わせの鍵: 全角半角をそろえ、空白・「道の駅」・かっこ・中黒を外し、ヶ・ケの揺れをそろえる"""
    s = unicodedata.normalize('NFKC', name or '')
    s = re.sub(r'^道の駅', '', s.strip())
    s = re.sub(r'[\s「」『』()（）・･]', '', s)
    return s.replace('ヶ', 'ケ').replace('ヵ', 'カ').lower()


def display(name):
    """画面に出す名前: 全角半角をそろえ、全角の空白は半角1つに"""
    s = unicodedata.normalize('NFKC', name).strip()
    return re.sub(r'\s+', ' ', s)


def registered(text):
    """登録年月「H5.4」「Ｈ28.10 」「R2.3」→ 「1993-04」。読めなければ None"""
    s = unicodedata.normalize('NFKC', text or '').strip().upper().replace('元', '1')
    m = re.fullmatch(r'([HR])(\d+)\.(\d+)', s)
    if not m:
        return None
    year = int(m.group(2)) + (1988 if m.group(1) == 'H' else 2018)
    return f'{year:04d}-{int(m.group(3)):02d}'


def read_xlsx(data):
    ns = {'m': 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'}
    z = zipfile.ZipFile(BytesIO(data))
    strings = []
    for si in ET.fromstring(z.read('xl/sharedStrings.xml')).findall('m:si', ns):
        # 振り仮名（rPh）は読まない。本文は t か r/t にある
        text = ''.join(t.text or '' for t in si.findall('m:t', ns))
        text += ''.join((r.find('m:t', ns).text or '') for r in si.findall('m:r', ns))
        strings.append(text)
    rows = []
    for row in ET.fromstring(z.read('xl/worksheets/sheet1.xml')).find('m:sheetData', ns):
        cells = {}
        for c in row:
            v = c.find('m:v', ns)
            if v is None:
                continue
            col = re.match(r'[A-Z]+', c.get('r')).group()
            cells[col] = strings[int(v.text)] if c.get('t') == 's' else v.text
        if cells:
            rows.append(cells)
    head = rows[0]
    assert head.get('A') == '県名' and head.get('B', '').replace(' ', '') == '駅名', head
    return [r for r in rows[1:] if r.get('A') and r.get('B')]


def read_wikidata(data):
    by_pref = {}
    for b in json.loads(data)['results']['bindings']:
        if 'dissolved' in b or 'coord' not in b or 'label' not in b:
            continue
        m = re.fullmatch(r'Point\(([-\d.]+) ([-\d.]+)\)', b['coord']['value'])
        if not m:
            continue
        qid = b['s']['value'].rsplit('/', 1)[-1]
        pref = b.get('prefLabel', {}).get('value')
        entry = (qid, norm(b['label']['value']), float(m.group(2)), float(m.group(1)))
        by_pref.setdefault(pref, {})[qid] = entry
    return {p: list(v.values()) for p, v in by_pref.items()}


# Wikidata の座標と所在地の役所がこれより離れていたら、座標を信じない（合併した広い町でも 55km ほどまで）
FAR_KM = 60


def km(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * 6371 * math.asin(math.sqrt(h))


def municipal(path):
    table = {}
    for index, name, lat, lng in json.loads(Path(path).read_text(encoding='utf-8')):
        table[(index, name)] = (lat, lng)
    return table


def office_coords(offices, pref_index, place):
    """所在地「空知郡南富良野町」「札幌市中央区」→ 役所の位置"""
    place = unicodedata.normalize('NFKC', place).strip().replace('ヶ', 'ケ')
    tries = [place, re.sub(r'^.+?郡', '', place)]
    m = re.match(r'(.+?市)', place)
    if m:
        tries.append(m.group(1))
    for name in tries:
        for key in (name, name.replace('ケ', 'ヶ')):
            if (pref_index, key) in offices:
                return offices[(pref_index, key)]
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out')
    ap.add_argument('--xlsx')
    ap.add_argument('--wikidata')
    ap.add_argument('--offices', default='Sources/JourneyPhoto/Resources/japan-municipal-offices.json')
    ap.add_argument('--previous', help='前の表（既定は出力先にある表）。id を県と名前で引き継ぐ')
    args = ap.parse_args()

    previous_path = Path(args.previous or args.out)
    previous = {}
    if previous_path.exists():
        for row in json.loads(previous_path.read_text(encoding='utf-8')).get('stations', []):
            previous[(row[1], norm(row[2]))] = row[0]

    xlsx = Path(args.xlsx).read_bytes() if args.xlsx else fetch(MLIT_XLSX)
    # 一覧の頁の「令和8年9月4日現在で」の日付（出典に書く）
    as_of = re.search(r'(令和\d+年\d+月\d+日)現在', fetch(MLIT_PAGE).decode('utf-8-sig', 'replace'))
    wd = Path(args.wikidata).read_bytes() if args.wikidata else fetch(
        WIKIDATA_SPARQL + '?' + urllib.parse.urlencode({'query': SPARQL}), accept='application/sparql-results+json')

    rows = read_xlsx(xlsx)
    wikidata = read_wikidata(wd)
    offices = municipal(args.offices)

    out, used, matched, approx, missing = [], set(), 0, 0, []
    for r in rows:
        pref = unicodedata.normalize('NFKC', r['A']).strip()
        assert pref in PREFECTURES, pref
        index = PREFECTURES.index(pref) + 1
        name = display(r['B'])
        key = norm(name)
        place = display(r.get('E', ''))
        since = registered(r.get('D'))
        pool = [e for e in wikidata.get(pref, []) if e[0] not in used]
        hit = [e for e in pool if e[1] == key]
        if not hit:
            # 片方がもう片方を含む（「スタープラザ芦別」と「芦別」など）。県の中で1つに決まるときだけ
            hit = [e for e in pool if len(key) >= 3 and len(e[1]) >= 3 and (key in e[1] or e[1] in key)]
            hit = hit if len(hit) == 1 else []
        office = office_coords(offices, index, place)
        if hit and office and km((hit[0][2], hit[0][3]), office) > FAR_KM:
            # Wikidata の座標が所在地の役所から遠すぎる（2026-12-06 に若狭美浜はまびよりが 82km 離れていた）。役所の位置で代える
            print('Wikidata の座標が遠いので役所の位置にした', pref, name, file=sys.stderr)
            used.add(hit[0][0])
            sid, rough, (lat, lng) = hit[0][0], 1, office
            approx += 1
        elif hit:
            qid, _, lat, lng = hit[0]
            used.add(qid)
            sid, rough = qid, 0
            matched += 1
        else:
            coords = office
            if coords is None:
                missing.append((pref, name, place))
                continue
            lat, lng = coords
            sid, rough = 'm' + hashlib.sha1(f'{pref}|{key}'.encode()).hexdigest()[:8], 1
            approx += 1
        sid = previous.get((index, key), sid)
        out.append([sid, index, name, place, round(lat, 4), round(lng, 4), since, rough])

    assert len({row[0] for row in out}) == len(out), 'id が重なった'
    for m in missing:
        print('位置が分からず落とした', m, file=sys.stderr)
    result = {
        'source': {
            'list': '国土交通省『道の駅』一覧（国土交通省ウェブサイト、公共データ利用規約 第1.0版）を加工して作成 ' + MLIT_PAGE,
            'listAsOf': as_of.group(1) if as_of else None,
            'coords': 'Wikidata（CC0）の座標。無い駅は所在地の市区町村の役所の位置（おおよそ）',
        },
        'stations': out,
    }
    text = json.dumps(result, ensure_ascii=False, separators=(',', ':'))
    # 1駅1行にして差分を読みやすくする
    text = text.replace('],[', '],\n[').replace('"stations":[[', '"stations":[\n[')
    Path(args.out).write_text(text + '\n', encoding='utf-8')
    print(f'一覧 {len(rows)} 駅、書いた {len(out)} 駅（Wikidata の位置 {matched}、役所の位置 {approx}、落とした {len(missing)}）')


if __name__ == '__main__':
    main()
