"""꽈당 레이스 효과음: python3 tools/audio/gen_race.py → audio/sfx/race_*.wav"""
import os, sys
import numpy as np
from scipy.io import wavfile
sys.path.insert(0, os.path.dirname(__file__))
from synth import *

OUT = os.path.join(os.path.dirname(__file__), '..', '..', 'audio', 'sfx')
sfx = {}


def tone(midi, sec, decay=6.0, harm=(1.0, .35, .15)):
    t = t_(sec)
    f = hz(midi)
    y = sum(a * np.sin(2 * np.pi * f * (i + 1) * t) for i, a in enumerate(harm))
    return y * np.exp(-t * decay)


# 휙 — 막대·망치가 스쳐 지나감 (노이즈가 커졌다 작아지며 음높이도 올라갔다 내려감)
n = t_(.45)
env = np.sin(np.linspace(0, np.pi, len(n))) ** 2
w = bp(noise(.45), 500, 2600) * env
sfx['race_whoosh'] = w + .25 * np.sin(sweep(180, 420, .45)) * env
# 퍽 — 펀치·벽에 맞음 (낮은 쿵 + 짧은 노이즈)
t = t_(.3)
sfx['race_punch'] = np.sin(sweep(180, 60, .3)) * np.exp(-t * 18) + .6 * lp(noise(.3), 1800) * np.exp(-t * 30)
# 쾅 — 닫히는 벽 (쇠 부딪힘: 쿵 + 금속 울림)
t = t_(.7)
slam = np.sin(sweep(110, 45, .7)) * np.exp(-t * 9) + .7 * lp(noise(.7), 1500) * np.exp(-t * 20)
for f_, a in [(523, .25), (790, .18), (1210, .12)]:
    slam += a * np.sin(2 * np.pi * f_ * t) * np.exp(-t * 7)
sfx['race_slam'] = np.tanh(slam * 1.4)
# 펑 — 대포 (짧고 굵은 폭발)
t = t_(.6)
c = np.sin(sweep(150, 40, .6)) * np.exp(-t * 7) + .9 * lp(noise(.6), 1200) * np.exp(-t * 12)
sfx['race_cannon'] = np.tanh(c * 1.5)
# 띠용 — 점프대 (스프링: 빠르게 떨리며 올라가는 음)
t = t_(.55)
f = 220 * (1 + 2.2 * (1 - np.exp(-t * 6))) * (1 + .08 * np.sin(2 * np.pi * 22 * t))
sfx['race_boing'] = .8 * np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 4.5)
# 데굴 — 큰 공이 굴러 나옴 (낮은 쿵 몇 번)
t = t_(.7)
x = np.zeros(len(t))
for i in range(4):
    mixat(x, (.8 - i * .15) * np.sin(sweep(95, 55, .14)) * np.exp(-t_(.14) * 22), i * .15)
mixat(x, .3 * lp(noise(.7), 400) * np.exp(-t_(.7) * 3), 0)
sfx['race_roll'] = x
# 똑딱 — 발판이 곧 사라짐
t = t_(.12)
sfx['race_tick'] = .7 * np.sin(2 * np.pi * 1600 * t) * np.exp(-t * 45) + .3 * np.sin(2 * np.pi * 2400 * t) * np.exp(-t * 60)
# 첨벙 — 물에 떨어짐
t = t_(.9)
sp = lp(noise(.9), 2600) * (np.exp(-t * 6) * (1 - np.exp(-t * 80)))
sp += .4 * np.sin(sweep(300, 120, .9)) * np.exp(-t * 8)
for i in range(5):
    mixat(sp, .2 * np.sin(sweep(900 + 300 * i, 1800 + 200 * i, .08)) * np.exp(-t_(.08) * 30), .15 + i * .09)
sfx['race_splash'] = sp
# 딩동 — 체크포인트
sfx['race_check'] = np.concatenate([tone(76, .14, 10), tone(83, .45, 6)])
# 펑 빠바밤 — 결승선 (폭죽 팡 + 짧은 팡파르)
pop = .9 * hp(noise(.12), 1200) * np.exp(-t_(.12) * 35)
fan = np.zeros(int(1.3 * SR))
mixat(fan, pop, 0)
for i, (m, d, at) in enumerate([(72, .14, .08), (76, .14, .22), (79, .14, .36), (84, .7, .52)]):
    mixat(fan, .55 * tone(m, d + .2, 4 if i == 3 else 9, (1, .5, .25, .12)), at)
    mixat(fan, .25 * tone(m - 12, d + .2, 5, (1, .3)), at)
sfx['race_finish'] = fan
# 1등 들어올 때 폭죽 (팡 + 반짝 꼬리)
t = t_(1.0)
fw = .9 * hp(noise(.15), 900) * np.exp(-t_(.15) * 28)
x = np.zeros(len(t))
mixat(x, fw, 0)
rng = np.random.default_rng(3)
for i in range(14):
    mixat(x, .12 * np.sin(2 * np.pi * rng.uniform(2500, 5000) * t_(.06)) * np.exp(-t_(.06) * 50), .12 + i * .055)
sfx['race_firework'] = x

for k_, v in sfx.items():
    y = fade(norm(np.asarray(v, dtype=float)), .001, .02)
    wavfile.write(os.path.join(OUT, k_ + '.wav'), SR, (y * 32767).astype(np.int16))
print(len(sfx), 'race sfx')
