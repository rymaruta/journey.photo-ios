#!/usr/bin/env node
/**
 * 国旗の絵を作る（国の一覧と国の画面・2026-12-23）。
 *
 *   npm pack flag-icons@7.2.3 && tar xzf flag-icons-7.2.3.tgz
 *   NODE_PATH=../photo-gallery/node_modules node Tools/make-country-flags.cjs package
 *
 * 元は flag-icons（MIT・https://github.com/lipis/flag-icons）の 4x3 の SVG。**表（`CountryTable.swift`）にある国の分だけ**
 * 240×180 の PNG にして `Assets.xcassets/Flags/flag-<符号>.imageset` へ出す（表に無くなった国の絵は消す）。
 * 国を足すときは、`CountryTable` に1行足してからこれを流す（絵が無いと `CountryTableTests` が落ちる）。
 * `sharp` は photo-gallery の物を借りる（`make-brand-assets.cjs` と同じ）
 */
const fs = require('fs');
const path = require('path');
const sharp = require('sharp');

const source = process.argv[2];
if (!source) { console.error('flag-icons を展開した場所を渡してください'); process.exit(1); }
const app = path.join(__dirname, '..', 'Sources', 'JourneyPhoto');
const out = path.join(app, 'Assets.xcassets', 'Flags');
const table = fs.readFileSync(path.join(app, 'Core', 'Text', 'CountryTable.swift'), 'utf8');
const codes = [...table.matchAll(/Entry\(code: "([a-z]{2})"/g)].map((m) => m[1]);
const info = { author: 'xcode', version: 1 };

(async () => {
    fs.rmSync(out, { recursive: true, force: true });
    fs.mkdirSync(out, { recursive: true });
    fs.writeFileSync(path.join(out, 'Contents.json'), JSON.stringify({ info }, null, 2) + '\n');
    let total = 0;
    for (const code of codes) {
        const name = `flag-${code}`;
        const dir = path.join(out, `${name}.imageset`);
        fs.mkdirSync(dir);
        const png = await sharp(path.join(source, 'flags', '4x3', `${code}.svg`), { density: 108 })
            .resize(240, 180).png({ palette: true, quality: 90, effort: 10 }).toBuffer();
        fs.writeFileSync(path.join(dir, `${name}.png`), png);
        fs.writeFileSync(path.join(dir, 'Contents.json'),
            JSON.stringify({ images: [{ filename: `${name}.png`, idiom: 'universal' }], info }, null, 2) + '\n');
        total += png.length;
    }
    console.log(`${codes.length} 枚・${total} バイト`);
})();
