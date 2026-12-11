#!/usr/bin/env python3
"""게임마다 화면에 나올 수 있는 한글·기호 글자 모음 → scripts/core/glyph_text.gd
불러오는 화면에서 이 글자들을 미리 그려 둬서(PartyGame.warm_up) 경기 중 처음 보이는 글자에 멈칫하지 않게 한다.
게임 글을 많이 바꾼 뒤 다시 실행:  python3 tools/gen_glyph_warm.py
"""
import re, glob, os
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STR = re.compile(r'"((?:[^"\\]|\\.)*)"')
def chars(paths):
    out = set()
    for p in paths:
        for line in open(p, encoding='utf-8'):
            s = line.split('#', 1)[0] if '"' not in line.split('#', 1)[0] else line
            for m in STR.finditer(s):
                for ch in m.group(1):
                    if ord(ch) >= 0x1100:          # 한글·기호(전각 등) — 영문·숫자는 적어서 따로 안 모음
                        out.add(ch)
    return ''.join(sorted(out))
common = chars(glob.glob(f'{ROOT}/scripts/character/*.gd') + [f'{ROOT}/scripts/core/party_game.gd', f'{ROOT}/scripts/ui/game_chat.gd', f'{ROOT}/scripts/ui/game_help.gd'])
games = {}
for d in sorted(glob.glob(f'{ROOT}/games/*/')):
    gid = os.path.basename(d.rstrip('/'))
    s = chars(glob.glob(d + '**/*.gd', recursive=True))
    games[gid] = ''.join(c for c in s if c not in common)
with open(f'{ROOT}/scripts/core/glyph_text.gd', 'w', encoding='utf-8') as f:
    f.write('extends RefCounted\n## tools/gen_glyph_warm.py 가 만든 파일 (직접 고치지 말 것): 게임마다 화면에 나올 수 있는 한글·기호\n\n')
    f.write('const COMMON := "%s"\n\n' % common.replace('\\', '\\\\').replace('"', '\\"'))
    f.write('const GAMES := {\n')
    for k, v in games.items():
        f.write('    "%s": "%s",\n' % (k, v.replace('\\', '\\\\').replace('"', '\\"')))
    f.write('}\n')
print('common', len(common), {k: len(v) for k, v in games.items()})
