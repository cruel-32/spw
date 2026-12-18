"""뒷북의 달인 곡 만들기 도구 — 곡 정의(마디 목록) → 반주 ogg + 노트 json + 북 소리

곡 하나를 통째로 쓰고, 북 파트(둥 = 킥 역할, 딱 = 스네어 역할)가 곧 게임 노트가 된다.
  반주(backing.ogg)는 원곡 그대로: 밴드의 드럼·타악기(9번 채널)와 북 파트(진행자가 치는 둥·딱, 곡마다의 소리 KITS)가 모두 들어 있다.
  플레이어가 칠 때도 같은 소리(don.wav·ka.wav)를 살짝 작게 낸다
  북 마디(call·resp, 패턴 pat 이 있는 마디): 진행자가 치는 모습을 보이고, 플레이어도 같은 자리에서 함께 친다
    (call·resp 이름은 예전 선창·따라 치기 구성에서 온 것. 지금은 둘 다 그냥 '북 마디')
  그 밖(intro·rest·break·outro): 밴드만 (북 쉼)

마디 하나 = dict: role, chord, pat(북 패턴 이름, call/resp 만), brass(후렴 브라스 여부), sax(색소폰 리프 이름)
북 패턴 = {"don": [칸...], "ka": [칸...], "hold": {칸: 길이}}   칸 = 16분음표 (0~15), hold = 둥 피버(누르고 있는 칸 수)

필요: pip install pretty_midi mido tinysoundfont(--no-deps), 사운드폰트 GeneralUser GS (sfrender.SF2 경로)
"""
import json
import os
import subprocess

import numpy as np

import sfrender as R

CH_BASS, CH_CLAV, CH_EP, CH_SAX, CH_BRASS, CH_DRUM = 0, 1, 2, 3, 4, 9
PROGRAMS = {CH_BASS: (0, 33), CH_CLAV: (0, 7), CH_EP: (0, 4), CH_SAX: (0, 65), CH_BRASS: (0, 61), CH_DRUM: (128, 0)}
DRUM_GAIN = 0.75
ROLL_FROM = 8                        # 연타: 신나는 블록 마지막 마디의 몇 번째 16분 칸부터 (끝까지)
ROLL_TAIL_MS = 40                    # 연타 끝을 마디 끝보다 살짝 앞에 (다음 노트와 붙지 않게)
MAX_TURN_BARS = 4                    # 차례 하나 = 북 마디 최대 4개 (점수 정산·노트 발표 단위)
ROLL_STEP_16 = 1                     # 피버 '드르륵' 간격 = 16분음표 (게임의 ROLL_STEP 0.125초와 같음, 120 BPM)


# ================================================================ 곡마다 북 소리 (플레이어가 칠 때 나는 소리)
# 반주에도 이 소리로 북 파트가 들어간다 (원곡 그대로). 플레이어가 칠 때도 같은 소리를 낸다
# 소리: [(종류, 프리셋, 음, 세기, 배율)] 종류 "d" = 드럼 세트(뱅크 128, 프리셋 = 세트 번호), "m" = 일반 악기(뱅크 0, 프리셋 = 악기)
#   GeneralUser GS 드럼 세트: 0 기본 · 8 룸 · 16 파워 · 24 일렉트로닉 · 25 TR-808 · 32 재즈 · 40 브러시 · 48 오케스트라
#   음(GM 드럼): 35·36 킥 37 사이드스틱 38 스네어 39 박수 40 일렉 스네어 41 낮은 탐 45 탐 62·63 콩가 높은 64 콩가 낮은 65 팀발레스
#               75 클라베스 76·77 우드블록
STD, ROOM, POWER, ELEC, TR808, JAZZ, BRUSH, ORCH = 0, 8, 16, 24, 25, 32, 40, 48
KITS = {
    "funk":      {"don": [("d", STD, 36, 120, 1.0)], "ka": [("d", STD, 38, 115, 1.0)]},
    "rock":      {"don": [("d", POWER, 36, 125, 1.0)], "ka": [("d", POWER, 38, 122, 1.0)]},
    "metal":     {"don": [("d", POWER, 36, 127, 1.0), ("d", POWER, 35, 110, 0.5)], "ka": [("d", POWER, 38, 127, 1.0)]},
    "hiphop":    {"don": [("d", TR808, 36, 120, 1.0)], "ka": [("d", TR808, 38, 110, 0.7), ("d", TR808, 39, 115, 0.8)], "len": (0.6, 0.25)},
    "trap":      {"don": [("d", TR808, 35, 127, 1.0)], "ka": [("d", TR808, 39, 120, 1.0)], "len": (0.7, 0.25)},
    "house":     {"don": [("d", TR808, 36, 125, 1.0)], "ka": [("d", TR808, 39, 118, 1.0)], "len": (0.5, 0.25)},
    "disco":     {"don": [("d", STD, 36, 122, 1.0)], "ka": [("d", STD, 38, 110, 0.8), ("d", STD, 39, 110, 0.6)]},
    "synthwave": {"don": [("d", ELEC, 36, 122, 1.0)], "ka": [("d", ELEC, 38, 120, 1.0)], "len": (0.45, 0.3)},
    "eurobeat":  {"don": [("d", ELEC, 36, 125, 1.0)], "ka": [("d", ELEC, 40, 120, 1.0)]},
    "dnb":       {"don": [("d", ELEC, 36, 120, 1.0)], "ka": [("d", ELEC, 40, 125, 1.0)]},
    "kpop":      {"don": [("d", TR808, 36, 124, 1.0)], "ka": [("d", ELEC, 38, 115, 0.8), ("d", TR808, 39, 110, 0.6)], "len": (0.5, 0.25)},
    "chip":      {"don": [("d", ELEC, 36, 120, 1.0)], "ka": [("d", ELEC, 40, 120, 1.0)], "crush": True},
    "lofi":      {"don": [("d", JAZZ, 36, 110, 1.0)], "ka": [("d", JAZZ, 38, 100, 1.0)], "dull": True},
    "jazz":      {"don": [("d", BRUSH, 36, 110, 1.0)], "ka": [("d", BRUSH, 38, 115, 1.0)]},
    "bossa":     {"don": [("d", BRUSH, 36, 105, 1.0)], "ka": [("d", BRUSH, 37, 118, 1.0)]},
    "tango":     {"don": [("d", ORCH, 36, 115, 1.0)], "ka": [("d", STD, 75, 115, 1.0)]},
    "salsa":     {"don": [("d", STD, 64, 120, 1.0)], "ka": [("d", STD, 65, 118, 1.0)]},
    "afro":      {"don": [("d", STD, 64, 122, 1.0), ("d", STD, 36, 90, 0.4)], "ka": [("d", STD, 63, 120, 1.0)]},
    "reggae":    {"don": [("d", STD, 36, 118, 1.0)], "ka": [("d", STD, 37, 122, 1.0)]},
    "blues":     {"don": [("d", ROOM, 36, 115, 1.0)], "ka": [("d", ROOM, 38, 112, 1.0)]},
    "soul":      {"don": [("d", STD, 36, 118, 1.0)], "ka": [("d", STD, 38, 112, 1.0)]},
    "country":   {"don": [("d", BRUSH, 36, 118, 1.0)], "ka": [("d", STD, 38, 105, 1.0)]},
    "trot":      {"don": [("d", STD, 36, 120, 1.0)], "ka": [("d", STD, 38, 115, 1.0)]},
    "surf":      {"don": [("d", ROOM, 36, 118, 1.0)], "ka": [("d", ROOM, 38, 118, 1.0)]},
    "picnic":    {"don": [("d", STD, 36, 110, 1.0)], "ka": [("d", STD, 37, 115, 1.0)]},
    "morning":   {"don": [("d", BRUSH, 36, 100, 1.0)], "ka": [("d", BRUSH, 37, 105, 1.0)]},
    "march":     {"don": [("d", ORCH, 36, 122, 1.0)], "ka": [("d", ORCH, 38, 120, 1.0)]},
    "celtic":    {"don": [("d", STD, 41, 118, 1.0)], "ka": [("d", STD, 37, 112, 1.0)]},
    "gugak":     {"don": [("m", 116, 45, 122, 1.0)], "ka": [("d", STD, 37, 122, 1.0), ("d", STD, 76, 90, 0.4)]},
    "wuxia":     {"don": [("m", 116, 40, 124, 1.0), ("d", STD, 41, 100, 0.5)], "ka": [("d", STD, 77, 122, 1.0)]},
}



# ================================================================ 흥겨운 타악기 + 구간마다 다른 북 소리 (모든 곡 공통)
# 곡을 장르 무리로 나눠, 북 마디마다 타악기(하이햇·셰이커·탬버린·콩가·카우벨·우드블록…)를 더 깔고,
# 북 마디 묶음(블록)이 끝날 때 탐 필인, 신나는 블록 처음에 심벌. 둥·딱 소리도 블록마다 바뀐다(기본 / 신나는 / 색다른)
FAMILY = {
    "rock": "rock", "metal": "rock", "surf": "rock",
    "funk": "funk", "disco": "funk", "soul": "funk", "house": "funk", "kpop": "funk", "eurobeat": "funk",
    "salsa": "latin", "bossa": "latin", "tango": "latin", "afro": "latin",
    "trap": "electro", "dnb": "electro", "synthwave": "electro", "chip": "electro", "hiphop": "electro", "lofi": "electro",
    "morning": "gentle", "picnic": "gentle", "country": "gentle", "trot": "gentle", "reggae": "gentle", "blues": "gentle",
    "jazz": "gentle", "march": "gentle", "celtic": "gentle",
    "gugak": "east", "wuxia": "east",
}


def family_of(song_id):
    return FAMILY.get(song_id, "funk")


# 구간마다 바뀌는 둥·딱 (variant 1 = 신나는 구간, 2 = 색다른 구간). 길이·효과(len·crush·dull)는 곡 기본을 따른다
FAMILY_KITS = {
    "rock": [{"don": [("d", POWER, 36, 125, 1.0), ("d", POWER, 41, 112, 0.7)], "ka": [("d", POWER, 38, 125, 1.0), ("d", STD, 39, 112, 0.7)]},
             {"don": [("d", ROOM, 41, 124, 1.0), ("d", ROOM, 36, 100, 0.4)], "ka": [("d", ROOM, 48, 122, 1.0)]}],
    "funk": [{"don": [("d", STD, 36, 122, 1.0), ("d", STD, 64, 108, 0.6)], "ka": [("d", STD, 39, 124, 1.0), ("d", STD, 38, 92, 0.5)]},
             {"don": [("d", STD, 64, 124, 1.0)], "ka": [("d", STD, 63, 124, 1.0)]}],
    "latin": [{"don": [("d", STD, 65, 122, 1.0), ("d", STD, 36, 100, 0.6)], "ka": [("d", STD, 66, 120, 1.0), ("d", STD, 56, 100, 0.6)]},
              {"don": [("d", STD, 61, 124, 1.0)], "ka": [("d", STD, 60, 124, 1.0)]}],
    "electro": [{"don": [("d", TR808, 35, 127, 1.0), ("d", ELEC, 36, 100, 0.5)], "ka": [("d", TR808, 39, 124, 1.0), ("d", ELEC, 40, 100, 0.5)]},
                {"don": [("d", ELEC, 41, 124, 1.0)], "ka": [("d", TR808, 37, 124, 1.0), ("d", TR808, 75, 100, 0.5)]}],
    "gentle": [{"don": [("d", STD, 36, 120, 1.0), ("d", STD, 41, 104, 0.55)], "ka": [("d", STD, 39, 120, 1.0)]},
               {"don": [("d", STD, 64, 122, 1.0)], "ka": [("d", STD, 54, 120, 1.0)]}],
    "east": [{"don": [("m", 116, 38, 126, 1.0), ("d", STD, 36, 100, 0.5)], "ka": [("d", STD, 77, 124, 1.0), ("d", STD, 37, 100, 0.5)]},
             {"don": [("d", STD, 41, 124, 1.0), ("d", STD, 43, 104, 0.5)], "ka": [("d", STD, 76, 124, 1.0)]}],
}
VARIANT_GAIN = 0.7                   # 구간 색 소리 세기 (기본 소리 1.0 위에 얹음)
FILL_KEYS = {"rock": (50, 48, 47, 45), "funk": (50, 48, 45, 43), "latin": (65, 65, 66, 66), "electro": (47, 45, 43, 41),
             "gentle": (50, 48, 47, 45), "east": (41, 43, 41, 43)}


def drum_blocks(bars):
    """북 마디(pat 있는) 이어진 묶음 = 블록. 마디마다 (블록 번호, 신남, 블록 첫 마디, 블록 끝 마디, 북 소리 variant) 또는 None
    신남 = 구간 이름이 chorus 인 곳 (구간 이름이 없는 곡은 블록을 하나 걸러)"""
    has_sec = any(b.get("sec") for b in bars)
    out = [None] * len(bars)
    blk = -1
    main_n = 0
    cur = None
    for i, bar in enumerate(bars):
        if not bar.get("pat"):
            cur = None
            continue
        hot = (bar.get("sec") == "chorus") if has_sec else None
        key = (hot,) if has_sec else None
        if cur is None or (has_sec and key != cur):
            blk += 1
            cur = key if has_sec else ("run",)
            if hot is None:
                hot = blk % 2 == 1
            if not hot:
                main_n += 1
            variant = 1 if hot else (0 if main_n % 2 == 1 else 2)
            first = True
        else:
            hot = out[i - 1][1]
            variant = out[i - 1][4]
            first = False
        out[i] = [blk, hot, first, False, variant]
    for i in range(len(bars)):
        if out[i] is not None and (i + 1 >= len(bars) or out[i + 1] is None or out[i + 1][0] != out[i][0]):
            out[i][3] = True
    return out


def auto_perc(song_id, bars, add):
    """모든 곡 공통: 북 마디에 장르에 맞는 타악기를 더 깐다 (킥·스네어는 북 파트 몫이라 안 씀)"""
    import random
    fam = family_of(song_id)
    soft = 0.8 if song_id in ("lofi", "morning", "bossa", "jazz") else 1.0
    info = drum_blocks(bars)
    for b, e in enumerate(info):
        if e is None:
            continue
        _, hot, first, last, _v = e
        rng = random.Random(b * 131 + 7)
        notes = []

        def n(key, steps, vel):
            for st in steps:
                notes.append((key, st, vel))

        E8 = [0, 2, 4, 6, 8, 10, 12, 14]
        S16 = list(range(16))
        if fam == "rock":
            if hot:
                n(51, [0, 4, 8, 12], 62); n(42, [2, 6, 10, 14], 50); n(54, [4, 12], 62)
            else:
                for st in E8:
                    notes.append((42, st, 64 if st % 4 == 0 else 46))
        elif fam == "funk":
            for st in S16:
                if st in (6, 14):
                    notes.append((46, st, 50))
                else:
                    notes.append((42, st, 58 if st % 4 == 0 else (46 if st % 2 == 0 else 34)))
            if hot:
                for st in E8:
                    notes.append((54, st, 56 if st % 4 == 0 else 42))
                n(39, [4, 12], 74)
                notes += [(63, 3, 62), (62, 7, 56), (64, 11, 64), (63, 15, 56)]
        elif fam == "latin":
            for st in S16:
                notes.append((70, st, 50 if st % 4 == 0 else 32))
            n(75, [0, 3, 6, 10, 12], 66)
            if hot:
                notes += [(62, 2, 58), (63, 6, 66), (63, 7, 60), (64, 14, 70), (64, 15, 64)]
                if song_id in ("salsa", "afro"):
                    n(56, [0, 4, 8, 12], 58)
                else:
                    n(73, [0, 8], 56)
        elif fam == "electro":
            if hot:
                for st in S16:
                    notes.append((42, st, 52 if st % 4 == 0 else 34))
                if song_id in ("trap", "hiphop"):
                    n(42, [14.5, 15.5], 40)
                n(39, [4, 12], 72); n(70, [2, 6, 10, 14], 44)
            else:
                for st in E8:
                    notes.append((42, st, 54 if st % 4 == 0 else 38))
        elif fam == "gentle":
            if song_id in ("jazz", "blues"):
                n(51, [0, 4, 7, 8, 12, 15], 56); n(44, [4, 12], 50)
                if hot:
                    n(54, [4, 12], 48)
            elif song_id == "march":
                n(44, [0, 4, 8, 12], 48)
                if hot:
                    n(54, E8, 50); n(49, [0], 66)
            else:
                for st in (S16 if hot else E8):
                    notes.append((70, st, 48 if st % 4 == 0 else 32))
                if hot:
                    n(54, [4, 12], 62); n(54, [2, 6, 10, 14], 40)
                    if song_id in ("morning", "picnic"):
                        n(81, [0], 52)
                    if song_id == "celtic":
                        n(41, [0, 3, 6, 9, 12], 60)
                    if song_id == "reggae":
                        notes += [(60, 3, 54), (61, 7, 50), (60, 11, 54), (61, 15, 50)]
                    if song_id == "trot":
                        n(39, [4, 12], 60)
        elif fam == "east":
            notes += [(76, 0, 60), (77, 6, 50), (76, 8, 60), (77, 14, 50)]
            if hot:
                notes += [(41, 0, 70), (43, 3, 62), (41, 8, 70), (45, 11, 60), (76, 4, 58), (76, 12, 58)]
        if first and hot:
            notes.append((52 if fam == "east" else 49, 0, 74))
        if last:
            # 블록 끝 필인: 마지막 네 칸을 탐으로 (끝 칸의 하이햇·셰이커는 비움)
            notes = [x for x in notes if x[1] < 12]
            for k, key in enumerate(FILL_KEYS[fam]):
                notes.append((key, 12 + k, 74 + k * 4))
        for (key, st, vel) in notes:
            v = int(max(1, min(127, (vel + rng.randint(-5, 5)) * soft)))
            add(b, st, 0.5, CH_DRUM, key, v)
    return info


def make_kit(song_id, variant=0):
    """곡에 맞는 둥·딱 소리 (스테레오 float). 앞쪽 무음을 잘라 바로 소리 나게, 꼬리는 짧게
    variant 0 = 기본(KITS), 1 = 신나는 구간(후렴), 2 = 색다른 구간 — 구간마다 북 소리가 바뀐다 (FAMILY_KITS)"""
    base = KITS.get(song_id, KITS["funk"])
    kit = dict(base)
    if variant > 0:
        # 구간 소리 = 곡 기본 소리(치는 순간의 타격감은 늘 같게) + 구간 색 소리(조금 작게) — 손이 박자를 소리로 기억하게
        v = FAMILY_KITS[family_of(song_id)][variant - 1]
        for key in ("don", "ka"):
            kit[key] = list(base[key]) + [(a, b, c, d, e * VARIANT_GAIN) for (a, b, c, d, e) in v[key]]
    lens = kit.get("len", (0.42, 0.22))
    # 딱도 둥만큼 묵직하게: 딱 소리 밑에 같은 세트의 중간 탐(47)을 깔고, 길이도 조금 길게 (0.33초 이상) — 크기는 아래에서 둥에 맞춤
    first = kit["ka"][0]
    ka_body = [("d", first[1] if first[0] == "d" else STD, 47, 112, KA_BODY_GAIN)]
    lens = (lens[0], max(lens[1], KA_MIN_LEN))
    out = []
    for key, length, peak in (("don", lens[0], 0.9), ("ka", lens[1], 0.9)):
        x = None
        for (kind, preset, note, vel, gain) in list(kit[key]) + (ka_body if key == "ka" else []):
            ch = 9 if kind == "d" else 5
            y = R.render([(0.0, 0.3, ch, note, vel)], {ch: (128 if kind == "d" else 0, preset)}, length + 0.3) * gain
            x = y if x is None else x + y
        m = x.mean(axis=1)
        assert np.abs(m).max() > 1e-4, "%s %s: 소리가 안 나요 (사운드폰트에 없는 소리)" % (song_id, key)
        start = int(np.argmax(np.abs(m) > 0.02 * np.abs(m).max()))
        m = m[start:start + int(length * R.SR)].copy()
        if kit.get("crush"):              # 칩튠: 8비트 느낌 (비트 줄이기 + 샘플 듬성듬성)
            m = np.round(m / (np.abs(m).max() + 1e-9) * 15) / 15
            m = np.repeat(m[::4], 4)[: len(m)]
        if kit.get("dull"):               # 로파이: 고음을 깎아 먹먹하게
            k = 12
            m = np.convolve(m, np.ones(k) / k, mode="same")
        fade = int(0.04 * R.SR)
        m[-fade:] *= np.linspace(1, 0, fade)
        m = m / (np.abs(m).max() + 1e-9) * peak
        if key == "ka" and out:
            # 딱의 처음 0.15초 소리 크기(RMS)를 둥의 KA_LOUD 배로 — 짧고 뾰족한 딱은 같은 최대값이어도 훨씬 작게 들림
            #   크게 올린 만큼 꼭대기는 tanh 로 부드럽게 눌러 찢어지지 않게
            n = int(0.15 * R.SR)
            want = KA_LOUD * np.sqrt(np.mean(out[0][:n, 0] ** 2))
            g = 1.0
            for _ in range(6):            # tanh 로 줄어든 만큼 다시 올려서 맞춤
                y = np.tanh(m * g / peak) * peak
                g *= min(want / (np.sqrt(np.mean(y[:n] ** 2)) + 1e-9), 3.0)
            m = np.tanh(m * g / peak) * peak
        out.append(np.stack([m, m], axis=1))
    return out[0], out[1]


KA_BODY_GAIN = 0.55       # 딱 밑에 깔 탐 소리 크기
KA_MIN_LEN = 0.33         # 딱 길이 (초) 최소
KA_LOUD = 0.9             # 딱 소리 크기 = 둥의 이만큼 (처음 0.15초 RMS)


def make_drums():
    """둥: 태고 북 + 킥 / 딱: 사이드스틱 + 스네어 살짝. 앞쪽 무음을 잘라 바로 소리 나게, 꼬리는 짧게"""
    don = R.render([(0.0, 0.4, 5, 45, 120)], {5: (0, 116)}, 0.8) * 0.9 \
        + R.render([(0.0, 0.2, 9, 36, 110)], {9: (128, 0)}, 0.8) * 0.8
    ka = R.render([(0.0, 0.1, 9, 37, 120)], {9: (128, 0)}, 0.5) * 1.0 \
        + R.render([(0.0, 0.1, 9, 38, 70)], {9: (128, 0)}, 0.5) * 0.45
    out = []
    for x, length, peak in ((don, 0.42, 0.9), (ka, 0.22, 0.75)):
        m = x.mean(axis=1)
        start = int(np.argmax(np.abs(m) > 0.02 * np.abs(m).max()))
        m = m[start:start + int(length * R.SR)]
        fade = int(0.04 * R.SR)
        m[-fade:] *= np.linspace(1, 0, fade)
        m = m / (np.abs(m).max() + 1e-9) * peak
        out.append(np.stack([m, m], axis=1))
    return out[0], out[1]


def funk_arrange(b, bar, ctx, add):
    """펑크 편곡 (베이스·클라비넷·전자 피아노·하이햇·브라스·색소폰) — 마디 하나"""
    bars, chords, patterns, riffs, n_bars = ctx["bars"], ctx["chords"], ctx["patterns"], ctx["riffs"], ctx["n_bars"]
    role = bar["role"]
    ch = chords[bar["chord"]]
    root = ch["root"]
    last = role == "outro"
    pat = patterns.get(bar.get("pat")) if bar.get("pat") else None
    # 베이스: 둥 자리에 근음 (킥과 맞물림) + 옥타브 튕김 + 다음 마디 근음으로 이끄는 음
    anchor = pat["don"] if pat else [0, 3, 8, 10]
    if last:
        add(b, 0, 8, CH_BASS, root, 112)
    elif role != "break":
        for s in anchor:
            add(b, s, 2 if s in (0, 8) else 1, CH_BASS, root, 110 if s in (0, 8) else 96)
        for s in (6, 14):
            if s not in anchor:
                add(b, s, 1, CH_BASS, root + 12, 92)
        nxt = chords[bars[b + 1]["chord"]]["root"] if b + 1 < n_bars else root
        if nxt != root:
            add(b, 15, 1, CH_BASS, nxt - 1, 84)
    else:
        add(b, 0, 6, CH_BASS, root, 100)                       # 간주: 긴 음으로 쉬어 가기
        add(b, 8, 6, CH_BASS, root + 7, 90)
    # 클라비넷: 16분 엇박 찹
    if not last and role != "break":
        for s, v in ((2, 78), (3, 60), (6, 82), (10, 78), (11, 60), (14, 82)):
            for k in ch["voicing"][:4]:
                add(b, s, 0.6, CH_CLAV, k, v)
    # 전자 피아노: 마디 첫 박 화음 + 3박 엇박
    for k in ch["voicing"]:
        add(b, 0, 7 if not last else 16, CH_EP, k + 12, (70 if role != "break" else 80) if not last else 84)
        if not last and role != "break":
            add(b, 10, 2, CH_EP, k + 12, 58)
    # 하이햇: 시간 맞추기용으로 작게
    if not last:
        for k in range(8):
            add(b, k * 2, 0.5, CH_DRUM, 42, (46 if k % 2 == 0 else 32) if role != "break" else 28)
        if b % 2 == 1 and role != "break":
            add(b, 14, 1, CH_DRUM, 46, 34)
    else:
        add(b, 0, 8, CH_DRUM, 49, 96)
    # 후렴 브라스: 북과 겹치지 않는 엇박 자리(6·14)에 짧게
    if bar.get("brass"):
        for s in (6, 14):
            for k in ch["voicing"][1:4]:
                add(b, s, 1, CH_BRASS, k + 12, 88)
    # 색소폰 리프
    if bar.get("sax"):
        for (s, d, k) in riffs[bar["sax"]]:
            add(b, s, d, CH_SAX, k, 92)


def melody_notes(song, bars, c0, n, bar_len, step, base):
    """차례 안 '곡을 따라 치는' 노트 후보 [[ms, 북, 출처]] (보통·어려움 악보에 덧칠)
    출처 0 = 멜로디(리드·색소폰 리프 음 시작): 리프 안에서 높은 음 = 딱, 낮은 음 = 둥
    출처 1 = 반주 리듬(코드·파워코드 찍는 자리, 리프가 없는 마디): 박 위 = 둥, 엇박 = 딱
    북 파트 노트와 90ms 안으로 붙거나 피버·연타 구간 안은 뺀다"""
    riffs = song.get("riffs", {})
    keys = ["sax"]
    rhythm_layers = []
    for L in song.get("layers", []):
        if L.get("type") == "lead":
            k = L.get("key", "lead")
            if k not in keys:
                keys.append(k)
        elif L.get("type") in ("chord", "power") and "steps" in L:
            rhythm_layers.append(L)
    cand = []
    for k in range(n):
        bar = bars[c0 + k]
        got = False
        for key in keys:
            name = bar.get(key)
            if not name or name not in riffs:
                continue
            r = [x for x in riffs[name] if 0 <= x[0] < 16]
            if not r:
                continue
            ps = sorted(x[2] for x in r)
            mid = ps[len(ps) // 2]
            prev = None
            for (st, d, pitch) in r:
                lane = 1 if (pitch > mid or (pitch == mid and prev is not None and pitch > prev)) else 0
                cand.append([int(round((k * bar_len + st * step) * 1000)), lane, 0])
                prev = pitch
            got = True
            break                                   # 마디마다 리프 하나만
        if got:
            continue
        sec = bar.get("sec", bar.get("role"))
        for L in rhythm_layers:
            if not _active(L, bar):
                continue
            steps = _by_sec(L["steps"], sec)
            if not steps or len(steps) > 8:          # 너무 촘촘한(8분 이상 깔리는) 반주는 리듬으로 안 씀
                continue
            for x in steps:
                st = x[0]
                if 0 <= st < 16:
                    cand.append([int(round((k * bar_len + st * step) * 1000)), 0 if st % 4 == 0 else 1, 1])
            break
    spans = [(b[0], b[2]) for b in base if b[2] >= 0]
    taken = sorted(b[0] for b in base)
    out = []
    for ms, lane, src in sorted(cand):
        if any(abs(ms - t) < 90 for t in taken):
            continue
        if any(h0 - 90 < ms < h1 + 90 for h0, h1 in spans):
            continue
        out.append([ms, lane, src])
        taken.append(ms)
    return out


def arrangement(song, song_id):
    """음원과 어려움 노트가 같은 MIDI 연주를 참조한다."""
    bar_len = 240.0 / float(song["bpm"])
    step = bar_len / 16
    bars = song["bars"]
    n_bars = len(bars)
    patterns, chords, riffs = song["patterns"], song["chords"], song.get("riffs", {})
    notes = []

    def add(b, s, d, ch, key, vel):
        notes.append((b * bar_len + s * step, d * step, ch, key, vel))

    ctx = {"bars": bars, "chords": chords, "patterns": patterns, "riffs": riffs, "n_bars": n_bars, "song": song}
    arrange = song.get("arrange", funk_arrange)
    for b, bar in enumerate(bars):
        arrange(b, bar, ctx, add)
    for (b, s, d, k, v) in song.get("extra_brass", []):
        add(b if b >= 0 else n_bars + b, s, d, CH_BRASS, k, v)
    for (b, s, d, ch, k, v) in song.get("extra", []):
        add(b if b >= 0 else n_bars + b, s, d, ch, k, v)


    blocks = auto_perc(song_id, bars, add) if song.get("auto_perc", True) else drum_blocks(bars)
    return notes, blocks


def build(song: dict, out_audio_dir: str, drums_dir: str = None, preview_path: str = None, song_id: str = "funk"):
    bpm = float(song["bpm"])
    beat = 60.0 / bpm
    bar_len = beat * 4
    step = beat / 4
    bars = song["bars"]
    patterns = song["patterns"]
    chords = song["chords"]                 # 이름 → {"voicing": [...], "root": n}
    riffs = song.get("riffs", {})
    n_bars = len(bars)
    length = n_bars * bar_len + 2.5
    notes, blocks = arrangement(song, song_id)
    kits = [make_kit(song_id, v) for v in range(3)]          # [(둥, 딱)] variant 0·1·2
    don, ka = kits[0]

    def place(buf, sample, t, gain=1.0):
        i = int(round(t * R.SR))
        j = min(i + len(sample), len(buf))
        if j > i:
            buf[i:j] += sample[: j - i] * gain

    band = R.render(notes, song.get("programs", PROGRAMS), length,
                    cc={ch: [(7, v)] for ch, v in song.get("mix", {}).items()})      # mix: 채널 볼륨 (CC7, 기본 100)
    band = band / (np.abs(band).max() + 1e-9) * song.get("band_level", 0.55)
    host = np.zeros_like(band)
    # 북 마디(pat 이 있는 마디)가 이어진 구간 = 차례 (최대 MAX_TURN_BARS 마디씩). 진행자와 플레이어가 같은 자리에서 함께 친다
    #   host = 북 파트(진행자 북) — 반주에 섞는다 (원곡 그대로)
    turns = []
    b = 0
    while b < n_bars:
        if not bars[b].get("pat"):
            b += 1
            continue
        c0 = b
        while b < n_bars and bars[b].get("pat") and b - c0 < MAX_TURN_BARS:
            b += 1
        n = b - c0
        tnotes = []
        for k in range(n):
            p = patterns[bars[c0 + k]["pat"]]
            hold = p.get("hold", {})
            for lane, key in ((0, "don"), (1, "ka")):
                for s in p[key]:
                    ms = int(round((k * bar_len + s * step) * 1000))
                    h = hold.get(s, 0) if lane == 0 else 0
                    e = -1 if h <= 0 else int(round((k * bar_len + (s + h) * step) * 1000))
                    tnotes.append([ms, lane, e])
        tnotes.sort()
        # 연타(0.30.1~): 신나는 블록의 마지막 마디 뒤 절반(8~16칸) = 연타 구간 — 그 자리 북 노트는 빼고 [시작, 0, 끝, 1]
        for k in range(n):
            bi = blocks[c0 + k]
            if bi is not None and bi[1] and bi[3] and song.get("rolls", True):
                r0 = int(round((k * bar_len + ROLL_FROM * step) * 1000))
                r1 = int(round((k * bar_len + 16 * step) * 1000)) - ROLL_TAIL_MS
                tnotes = [x for x in tnotes if not (r0 - 90 < x[0] < r1 + 90) and not (x[2] >= 0 and x[2] > r0 - 90 and x[0] < r1)]
                tnotes.append([r0, 0, r1, 1])
        tnotes.sort()
        mel = melody_notes(song, bars, c0, n, bar_len, step, tnotes)
        a = c0 * bar_len
        kv = blocks[c0][4] if blocks[c0] is not None else 0          # 이 차례의 북 소리 (구간마다 다름)
        for nt in tnotes:
            ms, lane, e = nt[0], nt[1], nt[2]
            smp = kits[kv][0] if lane == 0 else kits[kv][1]
            if len(nt) > 3 and nt[3] == 1:              # 연타: 16분음표마다 둥·딱 번갈아 (점점 세게)
                t, k2 = ms, 0
                while t < e:
                    place(host, kits[kv][k2 % 2], a + t / 1000.0, 0.55 + 0.45 * (t - ms) / max(e - ms, 1))
                    t += step * 1000
                    k2 += 1
                continue
            place(host, smp, a + ms / 1000.0)
            if e >= 0:                                   # 피버: 누르는 동안 16분음표마다 작게
                t = ms + step * 1000 * ROLL_STEP_16
                while t < e - 20:
                    place(host, smp, a + t / 1000.0, 0.35)
                    t += step * 1000 * ROLL_STEP_16
        turns.append({"bars": n, "start": round(a, 4), "notes": tnotes, "kit": kv, "mel": mel})

    wet = song.get("reverb", 0.16)
    mix_b = R.reverb(band + host * DRUM_GAIN, wet=wet)
    scale = 1.0 / (np.abs(mix_b).max() + 1e-9)
    backing = R.soft_limit_fixed(mix_b * scale)
    os.makedirs(out_audio_dir, exist_ok=True)
    tmp = os.path.join(out_audio_dir, "_backing.wav")
    R.save_wav(tmp, backing)
    # 용량: Vorbis q0 (약 64kbps 스테레오) — 곡이 많아서
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", tmp, "-c:a", "libvorbis", "-q:a", str(song.get("quality", 0)),
                    os.path.join(out_audio_dir, "backing.ogg")], check=True)
    os.remove(tmp)
    if preview_path:                                   # 미리듣기 = 반주 그대로
        R.save_wav(preview_path, backing)
    # 이 곡의 북 소리 (게임이 칠 때 냄): audio/drum/songs/<곡>/don.wav · ka.wav (모노)
    from scipy.io import wavfile
    for v, (dx, kx) in enumerate(kits):
        sfx = "" if v == 0 else "_%d" % v                     # don.wav·ka.wav (기본), don_1·ka_1, don_2·ka_2
        for name, x in (("don", dx), ("ka", kx)):
            wavfile.write(os.path.join(out_audio_dir, name + sfx + ".wav"), R.SR, (np.clip(x[:, 0], -1, 1) * 32767).astype(np.int16))
    if drums_dir:
        # 게임의 북 소리 (모노, 짧게). 진행자 북(반주 안)과 같은 소리
        from scipy.io import wavfile
        for name, x in (("don", don), ("ka", ka)):
            wavfile.write(os.path.join(drums_dir, name + ".wav"), R.SR, (np.clip(x[:, 0], -1, 1) * 32767).astype(np.int16))
    # 노트 사이가 너무 붙으면 칠 수 없음 (게임의 MIN_NOTE_GAP 0.09초)
    for tr in turns:
        ts = sorted(n[0] for n in tr["notes"])
        for x, y in zip(ts, ts[1:]):
            assert y - x >= 90, "%s: 노트가 너무 붙어요 (%d ms, 차례 %.2f초)" % (song["title"], y - x, tr["start"])
        for n in tr["notes"]:
            if n[2] >= 0:
                assert n[2] - n[0] >= 300, "%s: 피버가 너무 짧아요 (%d ms)" % (song["title"], n[2] - n[0])
    chart = {"title": song["title"], "bpm": bpm, "level": int(song.get("level", 3)), "length": round(n_bars * bar_len, 3), "turns": turns}
    # 게임이 읽는 노트: GDScript 상수 파일 (스크립트라서 내보내기에 항상 포함됨, JSON 은 필터에 안 걸리면 빠짐)
    with open(os.path.join(out_audio_dir, "song.gd"), "w") as f:
        f.write("extends RefCounted\n## 자동 생성 (tools/music/song_*.py) — 손으로 고치지 마세요\n")
        f.write("## turns: [{bars, start(차례 시작 초), notes: [[ms(차례 시작부터), 북(0 둥 1 딱), 끝 ms(-1 = 한 번 치기)]]}]\n")
        f.write("const DATA := " + json.dumps(chart, ensure_ascii=False) + "\n")
    roles = "".join("D" if x.get("pat") else {"intro": "I", "rest": ".", "outro": "O", "break": "b"}.get(x["role"], "?") for x in bars)
    return chart, roles


# ================================================================ 범용 편곡 (곡 = 데이터)
# 곡 dict 에 "layers" 를 주면 generic_arrange 를 쓴다. 마디 dict 에는 role 말고도 sec(구간 이름: intro·verse·chorus·break·outro …)
# 레이어 공통: ch(채널), vel, when(쓸 구간 목록, 없으면 outro 빼고 전부), roles(쓸 역할 목록), skip(뺄 구간·역할)
#   bass  style: anchor(둥 자리에 근음 + 엇박 옥타브) | eighths(8분 근음, oct 면 옥타브 번갈아) | long(긴 근음 + 5도)
#   chord steps: [(칸, 길이, 세기)] 화음 (voices = voicing 에서 쓸 범위 [시작, 끝], shift = 반음 이동)
#   power steps: 근음 파워코드 (근음+12·+19·+24)
#   arp   order: voicing 순서, every: 칸 간격, dur
#   perc  key(드럼 음), steps: [(칸, 세기)]
#   lead  key(마디 dict 에서 읽을 키, 기본 "lead") → song["riffs"][이름] = [(칸, 길이, 음)]
# steps·order 등은 {구간: 값, "default": 값} 로 구간마다 다르게 줄 수 있다. 마무리(outro) 마디: bass·chord·power 는 긴 음 하나, perc 는 outro_key


def _by_sec(v, sec):
    if isinstance(v, dict):
        return v.get(sec, v.get("default"))
    return v


def _active(layer, bar):
    sec, role = bar.get("sec", ""), bar["role"]
    if sec in layer.get("skip", ()) or role in layer.get("skip", ()):
        return False
    if "roles" in layer and role not in layer["roles"]:
        return False
    if "when" in layer:
        return sec in layer["when"] or role in layer["when"]
    return True


def generic_arrange(b, bar, ctx, add):
    import random
    rng = random.Random(b * 7919 + 13)
    song = ctx["song"]
    chords, patterns, riffs, bars, n_bars = ctx["chords"], ctx["patterns"], ctx["riffs"], ctx["bars"], ctx["n_bars"]
    ch = chords[bar["chord"]]
    root = ch["root"]
    sec = bar.get("sec", bar["role"])
    last = bar["role"] == "outro"
    pat = patterns.get(bar.get("pat")) if bar.get("pat") else None

    def hv(v):
        return max(1, min(127, int(v + rng.randint(-4, 4))))

    for L in song["layers"]:
        if last and L["type"] in ("bass", "chord", "power", "pad"):
            if not L.get("outro", True):
                continue
        elif not _active(L, bar):
            continue
        t, c, vel = L["type"], L["ch"], L.get("vel", 90)
        if t == "bass":
            off = L.get("shift", 0)
            if last:
                add(b, 0, 12, c, root + off, vel + 10)
                continue
            style = _by_sec(L.get("style", "anchor"), sec)
            if style == "anchor":
                anchor = pat["don"] if pat else _by_sec(L.get("anchor", [0, 3, 8, 10]), sec)
                for s in anchor:
                    add(b, s, 2 if s in (0, 8) else 1, c, root + off, hv(vel if s in (0, 8) else vel - 12))
                for s in L.get("pops", (6, 14)):
                    if s not in anchor:
                        add(b, s, 1, c, root + off + 12, hv(vel - 16))
            elif style == "boom":
                anchor = pat["don"] if pat else [0, 10]
                for i, s in enumerate(anchor):
                    nxt = anchor[i + 1] if i + 1 < len(anchor) else 16
                    add(b, s, max(1, nxt - s - 0.5), c, root + off, hv(vel if s in (0, 8) else vel - 10))
            elif style == "eighths":
                for k in range(8):
                    o = 12 if (L.get("oct") and k % 2 == 1) else 0
                    add(b, k * 2, 1.5 if not L.get("oct") else 1.0, c, root + off + o, hv(vel if k % 4 == 0 else vel - 14))
            elif style == "long":
                add(b, 0, 7.5, c, root + off, hv(vel))
                add(b, 8, 7.5, c, root + off + L.get("second", 7), hv(vel - 10))
            elif style == "steps":       # 직접: [(칸, 길이, 근음에서 반음, 세기 차)]
                for (s, d, iv, dv) in _by_sec(L["steps"], sec):
                    add(b, s, d, c, root + off + iv, hv(vel + dv))
            elif style == "tumbao":
                add(b, 6, 2, c, root + off + 7, hv(vel - 8))
                add(b, 12, 4, c, root + off, hv(vel))
            # 다음 마디 근음으로 이끄는 음
            nxt = chords[bars[b + 1]["chord"]]["root"] if b + 1 < n_bars else root
            if L.get("lead_in", True) and nxt != root and style in ("anchor", "eighths", "boom"):
                add(b, 15, 1, c, nxt - 1 + off, hv(vel - 20))
        elif t in ("chord", "pad"):
            v0, v1 = L.get("voices", [0, 5])
            keys = [k + L.get("shift", 0) for k in ch["voicing"][v0:v1]]
            if last:
                for k in keys:
                    add(b, 0, 14, c, k, vel)
                continue
            steps = _by_sec(L.get("steps", [(0, 15, vel)]), sec)
            for (s, d, v) in steps:
                for k in keys:
                    add(b, s, d, c, k, hv(v))
        elif t == "power":
            keys = [root + L.get("shift", 12) + i for i in (0, 7, 12)]
            if last:
                for k in keys:
                    add(b, 0, 14, c, k, vel)
                continue
            for (s, d, v) in _by_sec(L["steps"], sec):
                for k in keys:
                    add(b, s, d, c, k, hv(v))
        elif t == "arp":
            if last:
                continue
            order = _by_sec(L["order"], sec)
            every = L.get("every", 2)
            vs = ch["voicing"]
            for i, s in enumerate(range(0, 16, every)):
                k = vs[order[i % len(order)] % len(vs)] + L.get("shift", 0)
                add(b, s, L.get("dur", every * 0.9), c, k, hv(vel if s % 4 == 0 else vel - 12))
        elif t == "perc":
            if last:
                if L.get("outro_key"):
                    add(b, 0, 8, c, L["outro_key"], vel)
                continue
            for (s, v) in _by_sec(L["steps"], sec):
                add(b, s, 0.5, c, L["key"], hv(v))
        elif t == "lead":
            name = bar.get(L.get("key", "lead"))
            if name:
                for (s, d, k) in riffs[name]:
                    add(b, s, d, c, k + L.get("shift", 0), hv(vel))


class Bars:
    """마디 목록 만들기: 구간마다 화음 순서를 돌리며 선창·쉼·따라 치기를 붙인다"""

    def __init__(self, progressions: dict):
        self.prog = progressions                  # 구간 → 화음 이름 목록 (마디마다 하나씩 돌림)
        self.bars = []
        self._k = 0
        self._sec = None

    def section(self, sec):
        self._sec = sec
        self._k = 0
        return self

    def bar(self, role, pat=None, **kw):
        p = self.prog[self._sec]
        d = {"role": role, "sec": self._sec, "chord": p[self._k % len(p)]}
        self._k += 1
        if pat:
            d["pat"] = pat
        d.update(kw)
        self.bars.append(d)
        return d

    def plain(self, role, n, leads=()):
        for i in range(n):
            self.bar(role, lead=leads[i % len(leads)] if leads else None)

    def echo(self, pats, rest=False, rest_leads=(), **kw):
        """같은 1마디 패턴을 2번 (rest 면 3번) — 예전 선창·(쉼)·따라 치기 자리"""
        for i, p in enumerate(pats):
            self.bar("call", p, **kw)
            if rest:   # 예전 '쉬는 마디' 자리: 지금은 같은 패턴을 한 번 더 (북이 끊기지 않게), 멜로디 리프는 그대로
                self.bar("rest", p, lead=rest_leads[i % len(rest_leads)] if rest_leads else None, **kw)
            self.bar("resp", p, **kw)

    def echo2(self, pairs, **kw):
        """2마디 패턴을 2번 — 예전 선창·따라 치기 자리"""
        for pair in pairs:
            for role in ("call", "resp"):
                for p in pair:
                    self.bar(role, p, **kw)


def main(song: dict, song_id: str, argv):
    """python3 tools/music/song_<id>.py [미리듣기.wav]"""
    root_dir = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
    out = os.path.join(root_dir, "audio", "drum", "songs", song_id)
    chart, roles = build(song, out, preview_path=argv[1] if len(argv) > 1 else None, song_id=song_id)
    print("%s ★%d: bars %d (%.1fs) turns %d notes %d" % (song_id, chart["level"], len(song["bars"]), chart["length"], len(chart["turns"]),
                                                    sum(len(t["notes"]) for t in chart["turns"])))
    print(roles)
    return chart


# ================================================================ 북 패턴 글자표기 · 곡 구성
def P(text: str) -> dict:
    """북 패턴 한 마디를 16칸 글자로: D = 둥, K = 딱, H = 둥 피버 시작(뒤의 '=' 만큼 이어 누름), . = 쉼
    예) "D...K...D.D.K..." , "H===K...D...K..." (둥을 4칸 누르고 있다가 뗌)"""
    t = text.replace(" ", "")
    assert len(t) == 16, text
    pat = {"don": [], "ka": [], "hold": {}}
    i = 0
    while i < 16:
        ch = t[i]
        if ch == "D":
            pat["don"].append(i)
        elif ch == "K":
            pat["ka"].append(i)
        elif ch == "H":
            j = i + 1
            while j < 16 and t[j] == "=":
                j += 1
            pat["don"].append(i)
            pat["hold"][i] = j - i
            i = j
            continue
        i += 1
    if not pat["hold"]:
        del pat["hold"]
    return pat


def compose(progressions: dict, form: list):
    """곡 구성 → 마디 목록
    form: [(구간, 패턴 이름 목록 | 마디 수, {"lead": [리프...], "lead2": [...]} (선택)), ...]
      패턴 목록이면 북 마디(role play), 숫자면 밴드만(role = 구간 이름이 intro·break·outro 면 그대로, 아니면 rest)
      리프는 그 구간 마디들에 차례로 돌려 붙인다 (None = 그 마디 쉼)"""
    bars = []
    for item in form:
        sec, body = item[0], item[1]
        leads = item[2] if len(item) > 2 else {}
        prog = progressions[sec]
        n = len(body) if isinstance(body, (list, tuple)) else int(body)
        for k in range(n):
            d = {"sec": sec, "chord": prog[k % len(prog)]}
            if isinstance(body, (list, tuple)):
                d["role"] = "play"
                d["pat"] = body[k]
            else:
                d["role"] = sec if sec in ("intro", "break", "outro") else "rest"
            for key, lst in leads.items():
                if lst and lst[k % len(lst)]:
                    d[key] = lst[k % len(lst)]
            bars.append(d)
    return bars
