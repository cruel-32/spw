"""물총 대작전 소리: python3 tools/audio/gen_water.py → audio/sfx/water_*.wav
water_shot(물총 '퓻') · water_hit(남이 맞음 '철퍽') · water_hurt(내가 맞음: 묵직한 '퍽'+물) · water_hitmark(맞혔다 '틱')
water_ko(흠뻑 쓰러짐 '촤아악') · water_empty(빈 총 '딸깍')"""
import os, sys
import numpy as np
from scipy.io import wavfile
sys.path.insert(0, os.path.dirname(__file__))
from synth import *

SFX = os.path.join(os.path.dirname(__file__), '..', '..', 'audio', 'sfx')
sfx = {}


def env(sec, attack, decay):
    t = t_(sec)
    e = np.minimum(t / max(attack, 1e-4), 1.0) * np.exp(-t * decay)
    return e


def bubbles(sec, n, lo, hi, amp=.3, seed=3):
    r = np.random.default_rng(seed)
    x = np.zeros(len(t_(sec)))
    for _ in range(n):
        st = r.uniform(0, sec * .7)
        d = r.uniform(.02, .06)
        f0 = r.uniform(lo, hi)
        ph = sweep(f0, f0 * 1.8, d)
        b = np.sin(ph) * np.exp(-t_(d) * 60) * amp * r.uniform(.5, 1)
        mixat(x, b, st)
    return x


# 퓻 — 짧은 압축 공기 + 물 줄기 (위로 휘는 쉿 소리)
sec = .22
x = .7 * bp(noise(sec), 900, 6000) * env(sec, .003, 26)
x += .45 * np.sin(sweep(520, 1200, sec)) * env(sec, .002, 30)
x += .25 * lp(noise(sec), 300) * env(sec, .001, 45)
sfx['water_shot'] = x

# 철퍽 — 물 덩어리가 부딪침 (넓은 잡음 + 낮은 퍽 + 거품)
sec = .45
x = .9 * bp(noise(sec), 400, 4500) * env(sec, .002, 14)
x += .8 * np.sin(sweep(180, 70, sec)) * env(sec, .001, 22)
x += bubbles(sec, 10, 500, 1400, .35)
sfx['water_hit'] = x

# 내가 맞음: 더 묵직하고 가까이 ('퍽' 저음 + 철퍽 + 귀가 먹먹한 저역)
sec = .55
x = 1.0 * np.sin(sweep(140, 45, sec)) * env(sec, .001, 12)
x += .8 * bp(noise(sec), 250, 3200) * env(sec, .002, 11)
x += .5 * lp(noise(sec), 220) * env(sec, .001, 9)
x += bubbles(sec, 14, 350, 1100, .3, 5)
sfx['water_hurt'] = x

# 틱 — 맞혔다 (짧고 높은 두 겹 딸깍)
sec = .12
t = t_(sec)
x = (.8 * np.sin(2 * np.pi * 2400 * t) + .5 * np.sin(2 * np.pi * 3700 * t)) * np.exp(-t * 70)
x += .4 * hp(noise(sec), 5000) * np.exp(-t * 120)
sfx['water_hitmark'] = x

# 촤아악 — 흠뻑 (큰 물보라 + 물풍선 터짐)
sec = 1.0
x = 1.0 * bp(noise(sec), 300, 7000) * env(sec, .004, 4.5)
pop = .9 * np.sin(sweep(160, 40, .35)) * env(.35, .001, 14)
mixat(x, pop, 0)
x += bubbles(sec, 26, 300, 1500, .3, 9)
sfx['water_ko'] = x

# 딸깍 — 빈 총
sec = .14
t = t_(sec)
x = .9 * bp(noise(sec), 1500, 5000) * np.exp(-t * 160)
mixat(x, .6 * bp(noise(.05), 2500, 7000) * np.exp(-t_(.05) * 200), .06)
sfx['water_empty'] = x

for k_, v in sfx.items():
    y = fade(norm(np.asarray(v, dtype=float)), .001, .02)
    wavfile.write(os.path.join(SFX, k_ + '.wav'), SR, (y * 32767).astype(np.int16))
print(len(sfx), 'water sfx')
