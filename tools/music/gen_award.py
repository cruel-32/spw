"""시상식 소리: python3 tools/music/gen_award.py
  → audio/bgm/award.ogg (당당한 행진곡, 반복)
  → audio/sfx/award_roll.wav (북 연타 → 심벌), award_fanfare.wav (금메달 팡파르), award_medal.wav (메달 걸기 종소리 + 금관),
    award_cheer.wav (관중 박수·환호)
사운드폰트(GeneralUser GS)로 금관·팀파니·스네어를 친다 (sfrender.py)
"""
import os, sys, subprocess
import numpy as np
from scipy.io import wavfile
sys.path.insert(0, os.path.dirname(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'audio'))
from sfrender import render, reverb, SR
import synth as S

ROOT = os.path.join(os.path.dirname(__file__), '..', '..')
BGM = os.path.join(ROOT, 'audio', 'bgm')
SFX = os.path.join(ROOT, 'audio', 'sfx')

TPT, HORN, TBN, TUBA, STR, TIMP, GLOCK, DR = 0, 1, 2, 3, 4, 5, 6, 9
PROGS = {TPT: (0, 56), HORN: (0, 60), TBN: (0, 57), TUBA: (0, 58), STR: (0, 48), TIMP: (0, 47), GLOCK: (0, 9), DR: (128, 0)}
NOTE = {'C': 0, 'C#': 1, 'D': 2, 'Eb': 3, 'E': 4, 'F': 5, 'F#': 6, 'G': 7, 'Ab': 8, 'A': 9, 'Bb': 10, 'B': 11}


def m(name):
    """'C5' → 72"""
    n, o = name[:-1], int(name[-1])
    return 12 * (o + 1) + NOTE[n]


def write_wav(path, x):
    x = np.asarray(x, dtype=np.float32)
    if x.ndim == 1:
        x = np.stack([x, x], 1)
    x = x / (np.abs(x).max() + 1e-9) * 0.89
    wavfile.write(path, SR, (x * 32767).astype(np.int16))


def mono_to_st(x):
    return np.stack([x, x], 1)


# ---------------------------------------------------------------- 행진곡 (16마디, 116bpm, C장조)
BPM = 116
B = 60.0 / BPM
CHORDS = ['C', 'F', 'G', 'C', 'Am', 'F', 'G7', 'C', 'C', 'F', 'G', 'Em', 'Am', 'F', 'Dm7', 'G7']
TONES = {'C': ['C', 'E', 'G'], 'F': ['F', 'A', 'C'], 'G': ['G', 'B', 'D'], 'Am': ['A', 'C', 'E'], 'Em': ['E', 'G', 'B'],
         'G7': ['G', 'B', 'F'], 'Dm7': ['D', 'F', 'C']}
# 멜로디 (박 단위 길이)
MEL = [
    [('G4', 1), ('C5', 1.5), ('C5', .5), ('E5', 1)],
    [('F5', 1.5), ('E5', .5), ('D5', 1), ('C5', 1)],
    [('D5', 2), ('B4', 1), ('G4', 1)],
    [('C5', 2), ('E5', 1), ('G5', 1)],
    [('A5', 1), ('G5', .5), ('F5', .5), ('E5', 2)],
    [('F5', 1.5), ('G5', .5), ('A5', 1), ('F5', 1)],
    [('G5', 1), ('F5', 1), ('D5', 1), ('B4', 1)],
    [('C5', 3), ('G4', 1)],
    [('C5', 1), ('E5', 1.5), ('E5', .5), ('G5', 1)],
    [('A5', 1.5), ('G5', .5), ('F5', 1), ('A5', 1)],
    [('G5', 2), ('D5', 1), ('B4', 1)],
    [('E5', 2), ('G5', 1), ('B5', 1)],
    [('C6', 1.5), ('B5', .5), ('A5', 1), ('E5', 1)],
    [('F5', 1), ('A5', 1), ('C6', 1), ('A5', 1)],
    [('D6', 1.5), ('C6', .5), ('A5', 1), ('F5', 1)],
    [('G5', 2), ('F5', 1), ('D5', 1)],
]


def march():
    notes = []
    for bar, ch in enumerate(CHORDS):
        t0 = bar * 4 * B
        tones = TONES[ch]
        root = m(tones[0] + '2')
        fifth = m(tones[2 if ch not in ('G7', 'Dm7') else 1] + '2')
        if fifth < root:
            fifth += 12
        big = bar >= 8
        # 튜바: 1·3박 뿌리음·다섯째음
        notes += [(t0, B * .9, TUBA, root, 100), (t0 + 2 * B, B * .9, TUBA, fifth - 12 if fifth - root > 7 else fifth, 92)]
        # 호른·현: 2·4박 화음 (뚱-빠)
        for beat in (1, 3):
            for tn in tones:
                notes.append((t0 + beat * B, B * .45, HORN, m(tn + '4'), 70 if big else 62))
        for tn in tones:
            notes.append((t0, 4 * B * .98, STR, m(tn + '4'), 46 if big else 38))
        # 트럼펫 멜로디 (뒤 8마디는 트롬본이 한 옥타브 아래로 겹침)
        t = t0
        for nm, d in MEL[bar]:
            k = m(nm)
            notes.append((t, d * B * .92, TPT, k, 108 if big else 100))
            if big:
                notes.append((t, d * B * .92, TBN, k - 12, 82))
            t += d * B
        # 반짝이 (글로켄): 뒤 8마디, 박마다 화음음
        if big:
            for beat in range(4):
                notes.append((t0 + beat * B, .3, GLOCK, m(tones[beat % 3] + '6'), 50))
        # 팀파니: 마디 첫 박
        notes.append((t0, B, TIMP, root + 12 if root < 40 else root, 96 if bar % 4 == 0 else 74))
        # 드럼: 행진 스네어 (따-따다 따-따다), 큰북 1·3박, 심벌 4마디마다
        notes += [(t0, .2, DR, 36, 110), (t0 + 2 * B, .2, DR, 36, 100)]
        for st, v in [(0, 96), (1, 70), (1.5, 82), (2, 96), (3, 70), (3.25, 64), (3.5, 86), (3.75, 70)]:
            notes.append((t0 + st * B, .1, DR, 38, v))
        if bar % 4 == 0:
            notes.append((t0, 1.5, DR, 49, 104))
        for beat in range(4):
            notes.append((t0 + beat * B + B * .5, .1, DR, 42, 40))
    total = 16 * 4 * B
    x = render(notes, PROGS, total + 3.0, gain_db=-6.0)
    x = reverb(x, wet=.2, size=1.8)
    loop_n = int(total * SR)
    out = x[:loop_n].copy()
    tail = x[loop_n:]
    out[:len(tail)] += tail                       # 꼬리를 앞에 겹쳐 이음매 없이 반복
    out = out / (np.abs(out).max() + 1e-9)
    out = np.tanh(out * 1.3) / np.tanh(1.3) * .9
    wav = os.path.join(BGM, 'award.wav')
    wavfile.write(wav, SR, (out * 32767).astype(np.int16))
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', wav, '-c:a', 'libvorbis', '-q:a', '5',
                    os.path.join(BGM, 'award.ogg')], check=True)
    os.remove(wav)
    print('award.ogg', round(total, 2), 's')


# ---------------------------------------------------------------- 효과음
def roll():
    """두구두구… 2.4초 스네어·팀파니 연타가 점점 커지다가 심벌 (메달 직전 긴장)"""
    notes = []
    n = 64
    for i in range(n):
        t = i * 2.4 / n
        v = int(40 + 80 * (i / n) ** 1.3)
        notes.append((t, .05, DR, 38, v))
        if i % 2 == 0:
            notes.append((t, .1, TIMP, m('G2'), int(v * .8)))
    notes += [(2.4, 2.0, DR, 49, 120), (2.4, .4, DR, 36, 120), (2.4, 1.0, TIMP, m('C2') + 12, 120)]
    x = render(notes, PROGS, 4.2)
    write_wav(os.path.join(SFX, 'award_roll.wav'), reverb(x, .18, 1.6))


def fanfare():
    """금메달 팡파르: 트럼펫 셋잇단 아르페지오 → 큰 화음, 팀파니·심벌·글로켄"""
    notes = []
    seq = [('G4', 0), ('G4', .12), ('G4', .24), ('C5', .4), ('E5', .7), ('G5', .95), ('C6', 1.2)]
    for nm, t in seq:
        d = .1 if t < .3 else (.25 if nm != 'C6' else 2.2)
        notes.append((t, d, TPT, m(nm), 115))
    for nm in ('C4', 'E4', 'G4', 'C5'):
        notes.append((1.2, 2.2, HORN, m(nm), 100))
        notes.append((1.2, 2.2, TBN, m(nm) - 12, 90))
        notes.append((1.2, 2.4, STR, m(nm), 80))
    notes += [(1.2, 2.0, DR, 49, 127), (1.2, 2.0, DR, 57, 110), (1.2, .4, DR, 36, 127), (1.2, 1.5, TIMP, m('C3'), 127)]
    for i, nm in enumerate(['C6', 'E6', 'G6', 'C7', 'G6', 'C7']):
        notes.append((1.25 + i * .09, .5, GLOCK, m(nm), 90))
    x = render(notes, PROGS, 4.0)
    write_wav(os.path.join(SFX, 'award_fanfare.wav'), reverb(x, .2, 1.8))


def medal():
    """메달 걸기: 금관 짧은 화음 + 종소리 반짝"""
    notes = []
    for nm in ('E4', 'G4', 'C5'):
        notes.append((0, .5, HORN, m(nm), 96))
        notes.append((0, .5, TPT, m(nm) + 12, 96))
    notes += [(0, .3, DR, 36, 100), (0, .8, DR, 55, 90), (0, .6, TIMP, m('C3'), 100)]
    for i, nm in enumerate(['G5', 'C6', 'E6', 'G6']):
        notes.append((.05 + i * .07, .6, GLOCK, m(nm), 100))
    x = render(notes, PROGS, 2.0)
    write_wav(os.path.join(SFX, 'award_medal.wav'), reverb(x, .2, 1.4))


def cheer():
    """관중 박수·환호 4초 (손뼉 수백 번 + 목소리 웅성 → 커졌다 잦아듦)"""
    sec = 4.2
    n = int(sec * SR)
    rng = np.random.default_rng(7)
    out = np.zeros((n, 2))
    env = np.minimum(np.linspace(0, 1, n) * 6, 1) * np.exp(-np.maximum(np.linspace(0, sec, n) - 2.2, 0) * 1.6)
    clap_len = int(.03 * SR)
    ct = np.arange(clap_len) / SR
    for i in range(900):
        at = rng.uniform(0, sec - .05)
        k = int(at * SR)
        c = S.bp(rng.standard_normal(clap_len), rng.uniform(900, 1600), rng.uniform(2600, 4200)) * np.exp(-ct * rng.uniform(90, 150))
        pan = rng.uniform(0, 1)
        g = env[k] * rng.uniform(.3, 1.0)
        out[k:k + clap_len, 0] += c * g * (1 - pan * .7)
        out[k:k + clap_len, 1] += c * g * (.3 + pan * .7)
    # 환호 (모음처럼 걸러 낸 노이즈 여럿, 음높이가 조금씩 올라감)
    t = np.arange(n) / SR
    crowd = np.zeros(n)
    for i in range(10):
        f0 = rng.uniform(450, 900)
        w = S.bp(rng.standard_normal(n), f0, f0 * 1.8)
        crowd += w * (0.6 + 0.4 * np.sin(2 * np.pi * rng.uniform(.3, .9) * t + rng.uniform(0, 6)))
    crowd *= env * .5
    out[:, 0] += crowd
    out[:, 1] += np.roll(crowd, 300)
    write_wav(os.path.join(SFX, 'award_cheer.wav'), out)


if __name__ == '__main__':
    march()
    roll()
    fanfare()
    medal()
    cheer()
