#!/usr/bin/env python3
"""アプリの短い効果音を、自分で合成して作る（2026-11-25 判断・2026-12-31 に「カプセルの機械」の音を作り直した）。

他人の音源・ネットの効果音は権利の確認ができないので使わない。物の響き（高さの違う、減っていく揺れの重なり）と、
当たった瞬間や擦れの短いノイズだけから作り、同じ音をいつでも作り直せるようにする
（乱数は種を決めた自前の式なので、何度流しても同じバイト列になる）。

    python3 Tools/make-sounds.py                 # Sources/JourneyPhoto/Resources/Sounds/ に書く
    python3 Tools/make-sounds.py --out <dir>     # 別の所に書く（聞き比べ用）

形式: CAF・リニア PCM・16 bit・モノラル・32 kHz（`AVAudioPlayer` が読める形）。1つ 50KB 未満、0.2〜0.8 秒。

- coin-in.caf: 硬貨が口に触れ、まっすぐ入って、0.15 秒後に受け皿へ1回当たる
- trunk-tick.caf, -2〜-4: 小さな歯車が1つかみ合う「コク」。1つ目はトランクの留め金と、物を選んだときにも使う
- trunk-lock.caf: 12番目の重いかみ合い。0.20 秒にハンドルが座る
- capsule-knock-1〜3.caf: ガラスの中でカプセルどうしが当たる
- capsule-roll.caf: 樋をゴロゴロ転がり、始まりから 0.60 秒後に底に着く
- capsule-drop.caf: 受け皿に落ち、0.20 秒と 0.31 秒にはね、転がって止まる
- capsule-open.caf: 2つに割れる「ぽこっ」。0.37 秒に部品が座る短い余韻
- label-stick.caf: ラベルを貼った「ぺた」（トランクに部品が付くときは、trunk-tick と重ねて「カチ」）
"""
import argparse
import math
import os
import struct

RATE = 32000        # 音を作る速さ


class Noise:
    """種を決めた白いノイズ（線形合同法）。毎回同じ値の並びになる"""

    def __init__(self, seed):
        self.state = seed

    def next(self):
        self.state = (1103515245 * self.state + 12345) & 0x7FFFFFFF
        return self.state / 0x3FFFFFFF - 1.0


# ---- 部品: 響き・ノイズ・仕上げ ----

def strike(buf, start, modes, amp, contact, seed=1):
    """物を1回たたく。modes は (高さ Hz, 強さ, 時定数 秒) の並び。

    contact は触れている時間（秒）。柔らかい物ほど長く、長いほど高い響きが起きない
    （半周期の正弦の力を受けた時の、高さごとの入り方）。立ち上がりも同じ時間でなめらかに。
    本物の部品は形がゆがんでいるので、1つの高さも少しずれた2本に分かれ、速く消える方と残る方がある。
    ずれ・位相・強さは seed で決める（同じ物でも、当たる向きが違えば seed を変える）"""
    n0, pick = int(start * RATE), Noise(seed * 7919 + 13)
    for _ in range(4):
        pick.next()
    n_rise = max(1, int(contact * RATE))
    for freq, a, tau in modes:
        x = 2 * freq * contact
        reach = math.pi / 4 if abs(1 - x * x) < 1e-3 else abs(math.cos(math.pi * x / 2) / (1 - x * x))
        # 谷で急に消えないよう、下がり方だけを使う
        reach = max(reach, 0.5 / (1 + x * x))
        split = 1 + .011 + .007 * pick.next()
        for f, part, t in ((freq / split, .62, tau * .72), (freq * split, .45, tau * 1.18)):
            g = amp * a * reach * part * (1 + .25 * pick.next())
            w, turn = 2 * math.pi * f / RATE, .9 * pick.next()
            d, e = math.exp(-1 / (t * RATE)), 1.0
            for i in range(n0, len(buf)):
                k = i - n0
                rise = 0.5 - 0.5 * math.cos(math.pi * (k + 1) / n_rise) if k < n_rise else 1.0
                buf[i] += g * e * rise * math.sin(w * (k + 1) + turn)
                e *= d
                if e < 1e-4:
                    break


def rich(modes, seed, top, amount=.34):
    """書いた高さのあいだを、弱くて短い響きで埋める（書いた数本だけだと、澄みすぎて電子音に聞こえる）"""
    pick, out = Noise(seed * 104729 + 7), list(modes)
    pick.next()
    edge = sorted(modes)
    for (f0, a0, t0), (f1, a1, t1) in zip(edge, edge[1:] + [(top, edge[-1][1] * .5, edge[-1][2] * .6)]):
        if f1 / f0 < 1.12:
            continue
        for k in (1, 2):
            out.append((f0 * (f1 / f0) ** ((k + .35 * pick.next()) / 3), amount * (a0 + a1) / 2 * (1 + .4 * pick.next()),
                        min(t0, t1) * (.62 + .2 * pick.next())))
    return out


class Band:
    """2次の帯域だけを通す（中心 freq・鋭さ q）"""

    def __init__(self, freq, q):
        w = 2 * math.pi * freq / RATE
        al = math.sin(w) / (2 * q)
        self.b, self.a1, self.a2 = al / (1 + al), -2 * math.cos(w) / (1 + al), (1 - al) / (1 + al)
        self.x1 = self.x2 = self.y1 = self.y2 = 0.0

    def step(self, x):
        y = self.b * (x - self.x2) - self.a1 * self.y1 - self.a2 * self.y2
        self.x2, self.x1, self.y2, self.y1 = self.x1, x, self.y1, y
        return y


def rub(buf, start, length, freq, q, amp, seed, shape):
    """擦れ・転がりのノイズ。shape(0〜1) がその時の強さ"""
    noise, band = Noise(seed), Band(freq, q)
    n0, n = int(start * RATE), int(length * RATE)
    for k in range(min(n, len(buf) - n0)):
        buf[n0 + k] += amp * shape(k / n) * band.step(noise.next())


def tap_noise(buf, start, freq, q, amp, tau, seed):
    """当たった瞬間の短いノイズ"""
    length = min(tau * 8, len(buf) / RATE - start)
    rub(buf, start, length, freq, q, amp, seed,
        lambda p: min(1.0, p * length / 0.0006) * math.exp(-p * length / tau))


def swell(buf, start, freq, amp, rise, tau, seed):
    """たたいた感じの無い、ふくらんで消える響き。細い帯に絞ったノイズなので、高さはあるが澄みきらない"""
    noise, band = Noise(seed), Band(freq, 16)
    n0 = int(start * RATE)
    for i in range(n0, len(buf)):
        t = (i - n0) / RATE
        e = (0.5 - 0.5 * math.cos(math.pi * t / rise)) if t < rise else math.exp(-(t - rise) / tau)
        buf[i] += amp * e * band.step(noise.next())


def pop(buf, start, f_from, f_to, sweep, amp, tau, seed):
    """空洞が開く「ぽ」。口が広がるほど高くなる（f_from から f_to へ sweep 秒）。空気が抜ける息を混ぜる"""
    n0, phase, noise, band = int(start * RATE), 0.0, Noise(seed), Band(1.25 * f_to, 1.4)
    for i in range(n0, len(buf)):
        t = (i - n0) / RATE
        p = min(1.0, t / sweep)
        breath = band.step(noise.next())
        phase += 2 * math.pi * (f_from + (f_to - f_from) * p * p * (3 - 2 * p)) * (1 + .5 * breath) / RATE
        e = min(1.0, t / 0.0012) * math.exp(-t / tau)
        buf[i] += amp * e * (.62 * math.sin(phase) + 1.9 * breath)


def finish(buf, peak_db, soften, fade=0.05, press=1.2):
    """耳に痛い高い音を soften Hz から落とし、頭の無音と終わりのぷつ音を無くし、いちばん大きい所をそろえる。

    press は、当たった瞬間のとがりを丸める強さ（とがりだけ高いと、体の無い軽い音になる）"""
    # 低すぎて端末から出ない音を落とす（1次・70 Hz）
    r, px, py = math.exp(-2 * math.pi * 70 / RATE), 0.0, 0.0
    out = []
    for x in buf:
        py = r * (py + x - px)
        px = x
        out.append(py)
    for _ in range(2):
        k, y = 1 - math.exp(-2 * math.pi * soften / RATE), 0.0
        for i, x in enumerate(out):
            y += k * (x - y)
            out[i] = y
    n, nf = len(out), int(fade * RATE)
    for i in range(n - nf, n):
        out[i] *= 0.5 - 0.5 * math.cos(math.pi * (n - 1 - i) / nf)
    peak = max(abs(v) for v in out) or 1.0
    gain = 10 ** (peak_db / 20) / math.tanh(press)
    return [math.tanh(press * v / peak) * gain for v in out]


def room(seconds):
    return [0.0] * int(seconds * RATE)


def tuned(modes, pitch, ring=1.0):
    """同じ物の、少し違う1つ（高さは pitch の並びで倍音ごとに、余韻は ring 倍）"""
    return [(f * pitch[i % len(pitch)], a, t * ring) for i, (f, a, t) in enumerate(modes)]


def press_down(layer, at, keep):
    """鳴っている物に触れる。at 秒から 3 ミリ秒ほどで keep 倍まで静まる"""
    n0, d = int(at * RATE), math.exp(-1 / (.003 * RATE))
    e = 1.0
    for i in range(n0, len(layer)):
        layer[i] *= keep + (1 - keep) * e
        e *= d


# ---- 材 ----
# 倍音は整数倍にしない（整数倍は笛や電子音に聞こえる）。高い響きほど早く減らす

GEAR = [(286, .36, .017), (502, .90, .016), (838, .95, .0145), (1346, .80, .014), (2143, .66, .015), (3260, .22, .008)]
LOCK = [(188, .34, .044), (297, .80, .043), (472, 1.0, .040), (748, .95, .035), (1215, .60, .033), (1890, .28, .028), (2810, .10, .016)]
KNOCK = [(1010, .72, .0085), (1420, .85, .0074), (1960, .66, .0060), (2690, .34, .0046)]  # カプセルの殻（軽い当たり）
GLASS = [(1540, .06, .030), (2310, .035, .024)]
LEATHER = [(286, .55, .015), (468, .85, .013), (742, .60, .010), (1120, .30, .007)]
CLICK, SOFTEN = 1500, 6000  # 当たった瞬間のノイズの高さ、耳に痛い所を落とし始める高さ


# ---- 硬貨 ----
# 口に当たる小さな「チン」（0 秒）のあと、まっすぐ入って、0.150 秒後に受け皿へ1回だけ当たって響く（2026-12-31 owner が選んだ音）。
# 続けて当てない: 当たりが 34 ミリ秒より詰まると、響きがざらついて濁る。
# 同じ高さは1本だけ（少しずらした2本は、うなる）。1600:2400 はちょうど 2:3（0.5% 外すと、毎秒 24 回の波が立つ）。
# 6144 は整数比から外す（全部が整数比だと、電子音に聞こえる）。高いほど早く消して、チャイムにしない

COIN_LAND = .150  # 受け皿に当たるまでの秒（硬貨が口の中を落ちる絵 `TrunkMotion.coinSinkSeconds` と同じ）
MOUTH = [(2400, .52, .046), (3528, .46, .040), (5016, .18, .028), (6144, .08, .018)]  # (高さ Hz, 強さ, 時定数 秒)
CUP = [(1600, .30, .084), (2400, .50, .100), (6144, .120, .052)]


def ring(buf, freq, start, contact, tau, amp, turn=0.0):
    """1つの揺れ。触れている間（contact 秒）になめらかに大きくなり、あとは静かに減る"""
    n0, n, level = int(start * RATE), max(1, int(contact * RATE)), 0.0
    w, d = 2 * math.pi * freq / RATE, math.exp(-1 / (tau * RATE))
    for i in range(n0, len(buf)):
        level *= d
        if i < n0 + n:
            level += (math.cos(math.pi * (i - n0) / n) - math.cos(math.pi * (i - n0 + 1) / n)) / 2
        buf[i] += amp * level * math.sin(w * (i - n0) + turn)


def coin_in():
    buf, first = room(.62), int(COIN_LAND * RATE)
    for f, a, t in MOUTH:
        ring(buf, f, 0.0, .00018, t, a * .30)
    for f, a, t in CUP:
        # 口の響きと同じ高さは、同じ向きに足す
        ring(buf, f, COIN_LAND, .0005, t, a * .52 * (f / 3000) ** .20, 2 * math.pi * f * first / RATE)
    n, nf = len(buf), int(.14 * RATE)
    for k in range(nf):
        buf[n - nf + k] *= .5 + .5 * math.cos(math.pi * (k + 1) / nf)
    top = max(abs(v) for v in buf)
    return [v / top * 10 ** (-15.3 / 20) for v in buf]


# ---- ハンドル: 真鍮の歯車 ----
# 目盛りの違い: 倍音ごとの高さ、倍音ごとの強さ（当たる場所の違い）、余韻、遅れて当たる歯（秒, 強さ）、当たりの固さ、大きさ（dB）
TICKS = [
    ([1.000, 1.000, 1.000], [1.0, 1.0, 1.0, 1.0], 1.00, (.0085, .30), 1.00, -1.0),
    ([0.950, 1.030, 0.965], [1.2, 1.1, .75, 1.1], 1.10, (.0118, .22), 1.18, 1.0),
    ([1.085, 0.950, 1.060], [.8, .80, 1.15, .8], 0.90, (.0066, .38), 0.90, 0.0),
    ([1.050, 0.905, 1.080], [1.0, .95, .80, 1.35], 1.04, (.0142, .18), 1.10, 0.8),
]


def tick(n):
    pitch, spot, ring_, (late, weak), soft, db = TICKS[n]
    buf = room(0.20)
    modes = [(f, a * spot[i % 4], t) for i, (f, a, t) in enumerate(tuned(GEAR, pitch, ring_))]
    strike(buf, 0.0, rich(modes, 11 + n, SOFTEN), 1.0, .00028 * soft, 21 + n)
    # 爪が歯の谷に座る、遅れた小さい当たり
    strike(buf, late, rich(tuned(modes, [1.06, .97]), 31 + n, SOFTEN), weak, .00028 * 1.5, 41 + n)
    tap_noise(buf, 0.0, CLICK, .6, .75, .0022, 1104 + 37 * n)
    return finish(buf, -12.0 + db, SOFTEN)


def lock():
    buf = room(0.46)
    strike(buf, 0.0, rich(LOCK, 51, 3400), 1.0, .00050, 52)
    strike(buf, 0.0, rich(GEAR, 53, SOFTEN), .42, .00028, 54)
    tap_noise(buf, 0.0, .6 * CLICK, .6, .85, .0045, 1230)
    # 重い歯が奥まで入る、2つ目の当たり
    strike(buf, .019, rich(tuned(LOCK, [.94, 1.03]), 55, 3400), .52, .00050 * 1.3, 56)
    tap_noise(buf, .019, .6 * CLICK, .6, .40, .0035, 1231)
    # 行き過ぎたハンドルが戻って座る
    strike(buf, .200, rich(tuned(GEAR, [.90, .95]), 57, 3400), .20, .00028 * 2, 58)
    tap_noise(buf, .200, .8 * CLICK, .6, .16, .003, 1232)
    return finish(buf, -8.0, SOFTEN, press=2.0)


# ---- カプセルが出てくる音: ゴロゴロ転がって落ちる（2026-12-31 owner「ゴロゴロ採用」） ----
# 殻: 直径 48 mm・厚さ 1 mm の樹脂の半球2つ。ふちの開いた半球が曲がる揺れは
#   (1/2π)・(厚さ/半径²)・√(固さ/重さ)・係数 で 900、2200、4000 Hz あたり。中の減りが大きいので数ミリ秒で消える
# 中の空気は約 480 Hz（弱い）。樋（とい）は 300〜1400 Hz、受け皿の下の空洞は 260〜1800 Hz、皿は薄い真鍮
SHELL = [(930, .62, .0100), (1290, .95, .0088), (1840, 1.0, .0072), (2380, .90, .0058), (3150, .55, .0044), (4050, .26, .0032)]
AIR = [(482, .34, .011)]
CHUTE = [(318, .36, .012), (533, .74, .012), (742, .85, .011), (1010, .72, .0095), (1395, .52, .0078)]
HOLLOW = [(262, .34, .026), (408, .56, .027), (561, .90, .025), (733, .95, .022), (968, .80, .018), (1310, .52, .014), (1790, .30, .010)]
PART = [(2750, .7, .0040), (3620, .8, .0032), (4700, .4, .0024)]
DISH = [(587, .42, .050), (846, .72, .058), (1213, .95, .052), (1702, .90, .044), (2291, .70, .035), (3064, .42, .026), (3910, .20, .019)]
SHELL_PITCH, SHELL_AMP, CHUTE_AMP, HOLLOW_AMP, DISH_AMP, DROP_TOUCH, DROP_SOFTEN = .95, 1.35, .80, .80, .13, .00042, 6200
LAND = .60  # 羽根から外れて（capsule-roll の頭）から、底に着く（capsule-drop の頭）までの秒


def clack(buf, at, amp, seed, low, body, contact=1.0):
    """玉が1回当たる。殻と、当てられた物（body）が一緒に鳴る。seed で当たる向きが変わり、高さも少しずれる"""
    pick = Noise(seed * 3571 + 17)
    pick.next()
    turn = [1 + .05 * pick.next() for _ in range(5)]
    soft = DROP_TOUCH * contact
    strike(buf, at, rich(tuned(SHELL, [SHELL_PITCH * p for p in turn]), seed, 5000), SHELL_AMP * amp, soft, seed + 1)
    strike(buf, at, rich(tuned(body, turn[::-1]), seed + 2, 2600), low * amp, soft * 2, seed + 3)
    strike(buf, at, AIR, .4 * low * amp, .0006, seed + 4)
    tap_noise(buf, at, 1500, .5, .62 * amp, .0026, seed + 500)


def roll(buf, start, end, pace, amp, seed, gap, low):
    """コロコロ。面の凹凸に1つずつ当たる。凹凸は道のりの上に平均 gap（m）でふぞろいに並ぶ＝速いほど詰まり、強くなる"""
    pick, t = Noise(seed), start
    while t < end:
        v, u, z = pace(t), .5 + .5 * pick.next(), .5 + .5 * pick.next()
        if v > .04:
            # たいてい小さく、たまに大きい。小さい当たりほど丸い。当たる場所で、殻と面の鳴り方の割合も変わる
            a, k = amp * v * (.16 + 1.2 * z ** 3), int((t - start) * 1e5)
            side = [1 + .09 * pick.next() for _ in range(5)]
            modes = SHELL[:5] if u > .3 else SHELL[1:]
            strike(buf, t, tuned(modes, [SHELL_PITCH * p for p in side], .8), SHELL_AMP * a, DROP_TOUCH * (1.5 - .5 * z), seed + k)
            strike(buf, t, tuned(CHUTE[1:], side), low * a, .0009, seed + k + 1)
        t += gap * min(2.6, .3 - .7 * math.log(max(1e-3, u))) / max(v, .15)


def rattle(buf, hits):
    """中の部品が殻の内側に当たる「カラッ」"""
    for k, (at, a) in enumerate(hits):
        side = [1 + .06 * math.sin(2.4 * k + i) for i in range(3)]
        strike(buf, at, tuned([(1.2 * SHELL_PITCH * f, m, .7 * t) for f, m, t in SHELL[1:4]] + PART, side), a, .00011, 171 + k)


def capsule_roll():
    buf, off = room(LAND + .02), LAND - .055  # 着く 0.055 秒前に口の縁を越え、宙に出る（一瞬の静けさが「落ちる」に聞こえる）

    def pace(t):  # 樋の上の速さ（m/s）。坂なのでだんだん速い
        return .38 + 1.4 * max(0.0, t - .06)
    # ゴトッ: 羽根から外れて樋に落ち、すぐ座り直す
    clack(buf, 0.0, .95, 11, 1.25 * CHUTE_AMP, CHUTE, 1.3)
    clack(buf, .041, .42, 21, CHUTE_AMP, CHUTE, 1.5)
    roll(buf, .075, off - .012, pace, .50, 20270101, .0085, .7 * CHUTE_AMP)
    # ゴロゴロ: 2つの半分の合わせ目が、半回転（75 mm）ごとに樋に当たる。中の部品で重さが片寄り、1つおきに重い
    pick, way, goal, t, n = Noise(909), 0.0, .026, .06, 0
    hits = [(.013, .10), (.027, .06)]
    while t < off - .012:
        way += pace(t) / RATE
        if way >= goal:
            a = (.36 + .34 * pace(t)) * (.62 if n % 2 else 1.0) * (1 + .12 * pick.next())
            clack(buf, t, a, 31 + 10 * n, 1.15 * CHUTE_AMP, CHUTE, 1.15)
            clack(buf, t + .0085 + .003 * pick.next(), .34 * a, 131 + 10 * n, .5 * CHUTE_AMP, CHUTE, 1.3)  # 段の、もう片方のふち
            hits.append((t + .019 + .006 * math.sin(n), .10 * a))
            goal, n = way + .075 * (1 + .13 * pick.next()), n + 1
        t += 1 / RATE
    rattle(buf, hits)
    # 奥から口へ近づく: はじめはこもり、だんだん開く
    y = 0.0
    for i, x in enumerate(buf):
        p = min(1.0, i / RATE / off)
        y += (1 - math.exp(-2 * math.pi * (3000 + 6000 * p * p) / RATE)) * (x - y)
        buf[i] = y * (.85 + .25 * p)
    clack(buf, off, .26, 91, .3 * CHUTE_AMP, CHUTE)  # 口の縁を越える小さい「カッ」
    return finish(buf, -12.0, DROP_SOFTEN, fade=.02, press=2.0)


def capsule_drop():
    buf, dish = room(.78), room(.78)
    # ガコン: 当たって、12 ミリ秒後に反対側が座る。0.200 と 0.310 秒にはね（見た目と同じ）、すぐ座る。弱いほど丸い
    for k, (at, a) in enumerate([(0.0, 1.0), (.0125, .66), (.200, .40), (.310, .22), (.343, .13)]):
        clack(buf, at, a, 101 + 10 * k, HOLLOW_AMP * (1, 1.45, .8, .8, .8)[k], HOLLOW if k < 2 else tuned(HOLLOW, [1.0], .6), 1 + .15 * k)
        # 玉が触れると、鳴っていた皿は静まり、当たった所から鳴り直す
        press_down(dish, at, .5)
        strike(dish, at, rich(tuned(DISH, [1 + .012 * k, 1 - .01 * k]), 151 + k, 5200, .4), DISH_AMP * a, .00028 + .00005 * k, 161 + k)
    press_down(dish, .372, .25)  # 玉が乗ったまま止まる
    rattle(buf, [(.026, .15), (.049, .09), (.081, .05), (.221, .06), (.250, .03), (.329, .03)])
    # ころっ: 転がり戻って止まる（速さは見た目の揺れ exp(-5t)・sin(8.5t) のとおり）
    roll(buf, .355, .70, lambda t: 2.6 * math.exp(-5 * t) * abs(math.sin(8.5 * t)) * min(1.0, max(0.0, (.72 - t) / .10)),
         1.0, 20270102, .0042, .8 * HOLLOW_AMP)
    clack(buf, .492, .085, 181, .8 * HOLLOW_AMP, CHUTE, 1.5)  # 途中で、合わせ目が1度だけ皿に触れる
    return finish([x + y for x, y in zip(buf, dish)], -9.5, DROP_SOFTEN, fade=.06, press=2.0)


# ---- ほかの音 ----

# カプセルの当たりの違い: 高さ、2つ目（秒, 強さ）、固さ、大きさ（dB）
KNOCKS = [
    ([1.000, 1.000, 1.030], (.031, .28), .00030, 0.0),
    ([1.118, 1.045, .980], (.047, .45), .00034, -1.5),
    ([0.880, 0.945, .910], (.022, .20), .00042, -0.7),
]


def knock(n):
    def make():
        pitch, (late, weak), contact, db = KNOCKS[n]
        buf = room(0.20)
        strike(buf, 0.0, rich(tuned(KNOCK, pitch), 61 + n, 3600, .5) + GLASS, 1.0, contact, 64 + n)
        tap_noise(buf, 0.0, 1.1 * CLICK, .6, .60, .0020, 1240 + n)
        strike(buf, late, rich(tuned(KNOCK, [pitch[1] * 1.07, pitch[0]]), 67 + n, 3600, .5) + GLASS, weak, contact * 1.2, 70 + n)
        tap_noise(buf, late, 1.1 * CLICK, .6, .6 * weak, .0016, 1250 + n)
        return finish(buf, -16.5 + db, SOFTEN)
    return make


def capsule_open():
    buf = room(0.76)
    # はまっていた縁が外れる「ぽ」
    pop(buf, 0.0, 400, 660, .030, 1.0, .019, 20261125)
    tap_noise(buf, 0.0, CLICK, .6, .85, .003, 20261126)
    strike(buf, 0.0, rich(tuned(KNOCK, [.75]), 84, 2600, .5), .42, .0004, 85)
    # 2つの半分が離れる「こっ」。わずかにずれて鳴る
    for k, (at, a) in enumerate([(.068, .62), (.076, .34)]):
        strike(buf, at, rich(tuned(KNOCK, [.56 + .07 * k, .60]), 86 + k, 2400, .5), a, .0006, 88 + k)
        tap_noise(buf, at, .7 * CLICK, .6, .6 * a, .0028, 1260 + k)
    strike(buf, .068, LEATHER, .24, .0014, 90)
    # 部品が静かに座る短い余韻（ふくらんで消える。たたいた音にしない）
    for k, (f, a, tau) in enumerate([(612, 1.0, .095), (931, .70, .078), (1468, .34, .052)]):
        swell(buf, .335 + .012 * k, f, .80 * a, .040, tau, 1270 + k)
    return finish(buf, -6.5, SOFTEN, fade=.12)


def label_stick():
    buf = room(0.20)
    # 紙と革が触れ、手のひらで押さえる
    tap_noise(buf, 0.0, CLICK, .6, .80, .007, 1306)
    tap_noise(buf, .004, 620, .7, .55, .011, 1307)
    strike(buf, .003, rich(LEATHER, 91, 1800), .62, .0014, 92)
    return finish(buf, -12.0, SOFTEN)


SOUNDS = {
    "coin-in": coin_in,
    "trunk-tick": lambda: tick(0), "trunk-tick-2": lambda: tick(1), "trunk-tick-3": lambda: tick(2), "trunk-tick-4": lambda: tick(3),
    "trunk-lock": lock,
    "capsule-knock-1": knock(0), "capsule-knock-2": knock(1), "capsule-knock-3": knock(2),
    "capsule-roll": capsule_roll, "capsule-drop": capsule_drop, "capsule-open": capsule_open,
    "label-stick": label_stick,
}


def write_caf(path, samples):
    """CAF（Core Audio Format）を書く: ファイルの頭・desc（形式）・data（音）の3つの塊。数は大きい方から"""
    pcm = b"".join(struct.pack("<h", max(-32768, min(32767, int(round(v * 32767))))) for v in samples)
    head = b"caff" + struct.pack(">HH", 1, 0)
    # 形式: RATE・'lpcm'・小さい方から並ぶ符号付き整数（旗 2）・1枠 2 バイト・1枠 1 標本・1 チャンネル・16 bit
    desc = struct.pack(">d4sIIIII", float(RATE), b"lpcm", 2, 2, 1, 1, 16)
    data = struct.pack(">I", 0) + pcm  # 頭の 4 バイトは編集の回数（0）
    body = b"desc" + struct.pack(">q", len(desc)) + desc + b"data" + struct.pack(">q", len(data)) + data
    with open(path, "wb") as f:
        f.write(head + body)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    default_out = os.path.join(here, "..", "Sources", "JourneyPhoto", "Resources", "Sounds")
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--out", default=default_out)
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    for name, make in SOUNDS.items():
        samples = make()
        path = os.path.join(args.out, name + ".caf")
        write_caf(path, samples)
        print(f"{os.path.normpath(path)}: {len(samples) / RATE:.3f} 秒, {os.path.getsize(path)} バイト")


if __name__ == "__main__":
    main()
