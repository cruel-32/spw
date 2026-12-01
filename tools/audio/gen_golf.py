"""또르르 골프 소리: python3 tools/audio/gen_golf.py → audio/sfx/golf_*.wav, audio/bgm/golf.ogg
효과음 둘(딱·쏙)과 잔잔한 배경음악(84 BPM, D장조, 일렉피아노·나일론 기타 느낌, 16마디 무한 반복)"""
import os, sys, subprocess
import numpy as np
from scipy.io import wavfile
sys.path.insert(0, os.path.dirname(__file__))
from synth import *

SFX = os.path.join(os.path.dirname(__file__), '..', '..', 'audio', 'sfx')
BGM = os.path.join(os.path.dirname(__file__), '..', '..', 'audio', 'bgm')
sfx = {}

# 딱 — 퍼터가 공을 침 (짧은 나무 똑 + 높은 울림)
t = t_(.25)
tok = .9 * bp(noise(.25), 1500, 5000) * np.exp(-t * 90)
for f_, a in [(1180, .5), (2350, .25), (3900, .12)]:
    tok += a * np.sin(2 * np.pi * f_ * t) * np.exp(-t * 38)
sfx['golf_putt'] = tok
# 쏙·땡그랑 — 홀컵에 들어감 (구르는 소리 → 컵 바닥에 닿는 맑은 울림 두 번)
t = t_(1.0)
x = np.zeros(len(t))
roll = .25 * lp(noise(.18), 900) * np.sin(np.linspace(0, np.pi, len(t_(.18))))
mixat(x, roll, 0)
for d, f_ in [(.17, 1568), (.3, 2093)]:
    tt = t_(.7)
    mixat(x, (.6 * np.sin(2 * np.pi * f_ * tt) + .25 * np.sin(2 * np.pi * f_ * 2.76 * tt)) * np.exp(-tt * 7), d)
sfx['golf_cup'] = x

for k_, v in sfx.items():
    y = fade(norm(np.asarray(v, dtype=float)), .001, .02)
    wavfile.write(os.path.join(SFX, k_ + '.wav'), SR, (y * 32767).astype(np.int16))
print(len(sfx), 'golf sfx')

# ================= 배경음악: 84 BPM, D장조, 잔잔하게 =================
N_ = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11}
def m(n):
    b = n.rstrip('0123456789'); o = int(n[len(b):])
    return 12 * (o + 1) + N_[b[0]] + (1 if '#' in b else 0) - (1 if b.endswith('b') and len(b) > 1 else 0)

def epiano(midi, sec, v=1.0):
    t = t_(sec + .8); f = hz(midi)
    w = np.sin(2 * np.pi * f * t + .8 * np.exp(-t * 3) * np.sin(2 * np.pi * f * t))
    w += .15 * np.sin(2 * np.pi * f * 2 * t) * np.exp(-t * 4)
    return v * w * np.exp(-t * 1.6) * adsr(len(t), .01, .3, .7, .5, sec) * .22
def nylon(midi, v=1.0):
    t = t_(1.2); f = hz(midi)
    return v * lp(tri(2 * np.pi * f * t) + .25 * np.sin(2 * np.pi * f * 2 * t), 2600) * np.exp(-t * 3.2) * .2
def soft_bass(midi, sec, v=1.0):
    t = t_(sec + .1); f = hz(midi)
    return v * np.sin(2 * np.pi * f * t) * adsr(len(t), .02, .2, .8, .1, sec) * .35
def brush(v=1.0):
    t = t_(.2); return v * bp(noise(.2), 2500, 8000) * np.exp(-t * 18) * .08
def pad(ms, sec, v=1.0):
    t = t_(sec + .5); w = 0
    for mm in ms:
        for det in (-.004, .004):
            w = w + np.sin(2 * np.pi * hz(mm) * (1 + det) * t)
    return v * w / (2 * len(ms)) * adsr(len(t), .6, .3, .8, .5, sec) * .14

CHORD = {'D': ['D', 'F#', 'A'], 'Bm': ['B', 'D', 'F#'], 'G': ['G', 'B', 'D'], 'A': ['A', 'C#', 'E'], 'Em': ['E', 'G', 'B'], 'F#m': ['F#', 'A', 'C#']}
prog = ['D', 'Bm', 'G', 'A', 'D', 'F#m', 'G', 'A'] * 2
MEL = [
    [(0, 'F#5', 1.5), (1.5, 'E5', .5), (2, 'D5', 2), (4, 'B4', 1), (5, 'D5', 1), (6, 'F#5', 2)],
    [(0, 'G5', 1.5), (1.5, 'F#5', .5), (2, 'E5', 2), (4, 'C#5', 1), (5, 'E5', 1), (6, 'A5', 2)],
    [(0, 'A5', 1), (1, 'F#5', 1), (2, 'D5', 2), (4, 'C#5', 1), (5, 'E5', 1), (6, 'F#5', 2)],
    [(0, 'G5', 1), (1, 'E5', 1), (2, 'B4', 2), (4, 'C#5', 1), (5, 'E5', 1), (6, 'D5', 2)],
]
BPM = 84
beat = 60.0 / BPM
ev = []
for bi, c in enumerate(prog):
    b0 = bi * 4
    tones = CHORD[c]
    root = m(tones[0] + '2')
    if root > m('E2'):
        root -= 12
    ev.append((b0, soft_bass(root, 2 * beat, .9)))
    ev.append((b0 + 2.5, soft_bass(root + 7, 1.3 * beat, .6)))
    for k, o in enumerate((0, .5, 1, 1.5, 2, 2.5, 3, 3.5)):
        nn = tones[[0, 1, 2, 1][k % 4]]
        ev.append((b0 + o, nylon(m(nn + '4') + (12 if k == 4 else 0), .75 if k % 2 == 0 else .5)))
    for o in (1, 3):
        ev.append((b0 + o, brush(.7)))
    if bi >= 8:
        ev.append((b0, pad([m(nn + '4') for nn in tones], 4 * beat - .1, .9)))
for half in (0, 1):
    for p, phrase in enumerate(MEL):
        base = half * 32 + p * 8
        for o, n, d in phrase:
            ev.append((base + o, epiano(m(n), d * beat * .9, 1.0 if half == 0 else .85)))
            if half == 1:
                ev.append((base + o + .02, epiano(m(n) - 12, d * beat * .9, .4)))

bars = 16
total = bars * 4 * beat
buf = np.zeros(int((total + 4.0) * SR))
for at, y in ev:
    mixat(buf, y, at * beat)
loop_n = int(total * SR)
out = buf[:loop_n].copy()
out[:len(buf) - loop_n] += buf[loop_n:]
out = np.tanh(out / np.max(np.abs(out)) * 1.2) / np.tanh(1.2) * .8
wav = os.path.join(BGM, 'golf.wav')
wavfile.write(wav, SR, (out * 32767).astype(np.int16))
subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', wav, '-c:a', 'libvorbis', '-q:a', '5', os.path.join(BGM, 'golf.ogg')], check=True)
os.remove(wav)
print('golf bgm', round(total, 2), 's')
