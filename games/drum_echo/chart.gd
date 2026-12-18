extends RefCounted
## 뒷북의 달인 — 곡 진행표·진행자 리듬·박자 판정 (서버·클라이언트·오프라인 공용, 화면 없음)
##
## 곡: tools/music/song_*.py 로 만든 곡. 반주에서 북과 타악기를 빼고 입력으로 연주한다.
##   북 소리는 곡마다·구간마다 다르다 (don/ka.wav 기본, _1 신나는 구간, _2 색다른 구간 — 차례의 "kit"). 내가 칠 때도 그 소리
##   선창·따라 치기는 없다: 진행자가 치는 바로 그 자리에서 모두가 함께 친다
## 시간 단위: 곡 시작(반주 0초)부터의 초. 4/4. BPM 은 곡마다 다름 (차례마다 beat·bar 초를 실어 둔다)
## 노트: [시각 ms, 북, 끝 ms]  시각 = 차례(북 마디 묶음) 시작부터 ms, 북 0 = 둥(왼쪽) 1 = 딱(오른쪽), 끝 = -1 이면 한 번 치기, 아니면 피버

## 곡 목록. 곡마다 반주와 노트 (tools/music/song_<id>.py 로 만듦). 경기마다 서버가 하나를 골라 "start" 로 알린다
const Accents := preload("res://games/drum_echo/accents.gd")
const SONGS := {
    "funk": preload("res://audio/drum/songs/funk/song.gd"),
    "rock": preload("res://audio/drum/songs/rock/song.gd"),
    "hiphop": preload("res://audio/drum/songs/hiphop/song.gd"),
    "disco": preload("res://audio/drum/songs/disco/song.gd"),
    "gugak": preload("res://audio/drum/songs/gugak/song.gd"),
    "chip": preload("res://audio/drum/songs/chip/song.gd"),
    "lofi": preload("res://audio/drum/songs/lofi/song.gd"),
    "reggae": preload("res://audio/drum/songs/reggae/song.gd"),
    "march": preload("res://audio/drum/songs/march/song.gd"),
    "trot": preload("res://audio/drum/songs/trot/song.gd"),
    "bossa": preload("res://audio/drum/songs/bossa/song.gd"),
    "house": preload("res://audio/drum/songs/house/song.gd"),
    "kpop": preload("res://audio/drum/songs/kpop/song.gd"),
    "salsa": preload("res://audio/drum/songs/salsa/song.gd"),
    "afro": preload("res://audio/drum/songs/afro/song.gd"),
    "country": preload("res://audio/drum/songs/country/song.gd"),
    "metal": preload("res://audio/drum/songs/metal/song.gd"),
    "dnb": preload("res://audio/drum/songs/dnb/song.gd"),
    "picnic": preload("res://audio/drum/songs/picnic/song.gd"),
    "morning": preload("res://audio/drum/songs/morning/song.gd"),
    "blues": preload("res://audio/drum/songs/blues/song.gd"),
    "soul": preload("res://audio/drum/songs/soul/song.gd"),
    "jazz": preload("res://audio/drum/songs/jazz/song.gd"),
    "tango": preload("res://audio/drum/songs/tango/song.gd"),
    "synthwave": preload("res://audio/drum/songs/synthwave/song.gd"),
    "trap": preload("res://audio/drum/songs/trap/song.gd"),
    "celtic": preload("res://audio/drum/songs/celtic/song.gd"),
    "wuxia": preload("res://audio/drum/songs/wuxia/song.gd"),
    "eurobeat": preload("res://audio/drum/songs/eurobeat/song.gd"),
    "surf": preload("res://audio/drum/songs/surf/song.gd"),
}
const DEFAULT_SONG := "funk"
const TAIL := 1.5                   ## 곡이 끝나고 결과까지

## 판정 (초)
const PERFECT := 0.045
const GOOD := 0.09
const BAD := 0.14
const MIN_NOTE_GAP := 0.09
## 피버: 이만큼(초) 이상 누르고 있다 떼면 피버
const FEVER_HOLD_MIN := 0.3

const POINTS := {"perfect": 100, "good": 60, "bad": 20, "miss": 0, "extra": -10}
const JUDGE_NAMES := {"perfect": "PERFECT", "good": "GOOD", "bad": "BAD", "miss": "MISS", "extra": "헛침"}

static func song_data(id: String = DEFAULT_SONG) -> Dictionary:
    return SONGS.get(id, SONGS[DEFAULT_SONG]).DATA


## 곡 시각 t(초)에 쓰는 북 소리 (구간마다 다름: 0 기본, 1 신나는 구간, 2 색다른 구간) — 그 시각이 속한(또는 막 지난) 차례의 kit
static func kit_at(id: String, t: float) -> int:
    var k := 0
    for tr in song_data(id).turns:
        if float(tr.start) <= t + 0.25:
            k = int(tr.get("kit", 0))
        else:
            break
    return k


const AUDIO_FILES := ["backing.ogg", "don.wav", "ka.wav", "don_1.wav", "ka_1.wav", "don_2.wav", "ka_2.wav"]


static func _read_song_pack(path: String) -> Dictionary:
    var zip := ZIPReader.new()
    if not FileAccess.file_exists(path) or zip.open(path) != OK:
        return {}
    var sounds := {}
    for file: String in AUDIO_FILES:
        var bytes := zip.read_file(file)
        if bytes.is_empty():
            break
        var stream: AudioStream
        if file.ends_with(".ogg"):
            stream = AudioStreamOggVorbis.load_from_buffer(bytes)
        else:
            stream = AudioStreamWAV.load_from_buffer(bytes)
        if not stream:
            break
        sounds[file.get_basename()] = stream
    zip.close()
    return sounds if sounds.size() == AUDIO_FILES.size() else {}


static func prepare_audio(parent: Node, id: String) -> Dictionary:
    var sounds := {}
    var base := "res://audio/drum/songs/%s/" % id
    if OS.has_feature("web_song_packs"):
        var request := HTTPRequest.new()
        parent.add_child(request)
        request.timeout = 12.0
        var cache := "user://live-song-%s-%s.zip" % [Boot.version(), id]
        sounds = _read_song_pack(cache)
        if sounds.is_empty():
            var base_url := str(JavaScriptBridge.eval("new URL('songs/', document.baseURI).href"))
            var url := "%s%s.zip?v=live-%s" % [base_url, id, Boot.version()]
            for attempt in 2:
                if request.request(url) != OK:
                    break
                var reply: Array = await request.request_completed
                if reply[0] != HTTPRequest.RESULT_SUCCESS or int(reply[1]) >= 500:
                    continue
                if reply[1] == 200:
                    var output := FileAccess.open(cache, FileAccess.WRITE)
                    if output:
                        output.store_buffer(reply[3])
                        output.close()
                        sounds = _read_song_pack(cache)
                break
        request.queue_free()
    else:
        for file: String in AUDIO_FILES:
            var stream := load(base + file) as AudioStream
            if stream:
                sounds[file.get_basename()] = stream
    return sounds if sounds.size() == AUDIO_FILES.size() else {}


static func song_title(id: String = DEFAULT_SONG) -> String:
    return String(song_data(id).title)


## 한 박 (초)
static func beat_of(id: String = DEFAULT_SONG) -> float:
    return 60.0 / float(song_data(id).bpm)


## 난이도 1(쉬움) ~ 5(어려움)
static func song_level(id: String = DEFAULT_SONG) -> int:
    return int(song_data(id).get("level", 3))


const LEVEL_NAMES := ["", "쉬움", "보통", "조금 어려움", "어려움", "매우 어려움"]


## "난이도 4/5 어려움" (별 글자는 작게 보면 꽉 찬 별·빈 별 구분이 어려워 글자로)
static func level_text(id: String = DEFAULT_SONG) -> String:
    var lv := clampi(song_level(id), 1, 5)
    return "난이도 %d/5 %s" % [lv, LEVEL_NAMES[lv]]


## 곡 고르기: 최근에 나온 곡(exclude)은 빼고 무작위
static func pick_song(rng: RandomNumberGenerator, exclude: Array = []) -> String:
    var ids: Array = SONGS.keys()
    var fresh := ids.filter(func(x): return not exclude.has(x))
    if fresh.is_empty():
        fresh = ids
    return String(fresh[rng.randi_range(0, fresh.size() - 1)])


## 진행표: 곡 노트에서 [{bars, gap, start, notes, beat, bar}] — start = 차례(북 마디 최대 4개) 시작 초
##   gap = 앞 차례가 끝난 뒤 '준비' 안내를 띄울 박 수 (최대 4박, 이어지면 0)
static func build_turns(_teams: int = 0, id: String = DEFAULT_SONG) -> Array:
    var data := song_data(id)
    var beat := 60.0 / float(data.bpm)
    var bar := beat * 4.0
    var turns := []
    var prev_end := 0.0
    for td in data.turns:
        var a := float(td.start)
        var n := int(td.bars)
        var notes := []
        for nn in td.notes:
            var e := [int(nn[0]), int(nn[1]), int(nn[2])]
            if nn.size() > 3 and int(nn[3]) == 1:
                e.append(1)                 # 연타
            notes.append(e)
        var extras: Array = Accents.BY_SONG.get(id, Accents.BY_SONG[DEFAULT_SONG])[turns.size()]
        turns.append({"phrase": turns.size(), "bars": n, "gap": clampi(int(round((a - prev_end) / beat)), 0, 4), "start": a, "notes": notes,
                "beat": beat, "bar": bar, "accents": extras, "kit": int(td.get("kit", 0))})
        prev_end = a + n * bar
    return turns


# ================================================================ 난이도 (사람마다 따로 고름, 곡은 같이 들음)
## 0 쉬움: 두 박 간격 중심
## 1 보통: 한 박 간격 중심
## 2 어려움: 실제 편곡의 타악기 강세를 추가. 피버·연타와 겹치지 않게 미리 추출
## 점수: 노트 하나의 점수 = 기본 점수 × (기본 악보 판정 수 / 내 판정 수) × DIFF_BONUS — 다 맞히면 쉬움 90%, 보통 100%, 어려움 112%, 변주 106%
## 변주: 마디마다 둥 → 딱 → 두 북 → 기본으로 강세를 교대한다.
const VARIATION := 3
const DIFF_NAMES := ["쉬움", "보통", "어려움", "변주"]
const DIFF_BONUS := [0.9, 1.0, 1.12, 1.06]
const DIFF_DEFAULT := 1


## 이 차례에서 diff 난이도로 칠 노트 [[ms, 북, 끝]] (서버·클라이언트가 같은 결과 — 노트 번호가 맞아야 함)
##   base = 이 차례 북 파트 노트 (진행자가 치는 것). turn 의 accents·beat 를 씀
static func notes_for(turn: Dictionary, base: Array, diff: int) -> Array:
    var beat_ms := float(turn.beat) * 1000.0
    var out := []
    if diff <= 1:
        var spacing := maxf(340.0, beat_ms * 0.9)
        if diff == 0:
            spacing = maxf(650.0, beat_ms * 1.8)
        var last := -1e9
        for n in base:
            var ms := float(n[0])
            var ph := fposmod(ms, beat_ms)
            var on_beat := ph < 25.0 or ph > beat_ms - 25.0
            if is_roll(n) or ((on_beat or is_fever(n)) and ms - last >= spacing):
                out.append(n.duplicate())
                last = float(n[2]) if has_span(n) else ms
        if out.is_empty() and not base.is_empty():
            out.append(base[0].duplicate())
        return out
    for n in base:
        out.append(n.duplicate())
    if diff >= 2:
        for hit in turn.get("accents", []):
            if diff == VARIATION:
                var bar := floori((float(hit[0]) + 0.5) / (4.0 * beat_ms))
                var pattern := (int(turn.get("phrase", 0)) + bar) % 4
                if pattern != 2 and pattern != int(hit[1]):
                    continue
            out.append(hit.duplicate())
        out.sort_custom(func(x, y): return int(x[0]) < int(y[0]))
    return out


## 이 난이도의 점수 배율 (노트 하나당)
static func diff_factor(base: Array, mine: Array, diff: int) -> float:
    return float(maxi(units(base), 1)) / float(maxi(units(mine), 1)) * float(DIFF_BONUS[clampi(diff, 0, DIFF_BONUS.size() - 1)])


static func points(j: String, factor: float) -> int:
    var p := int(POINTS.get(j, 0))
    return p if p <= 0 else int(round(p * factor))


static func end_time(_turns: Array = [], id: String = DEFAULT_SONG) -> float:
    return float(song_data(id).length) + TAIL


static func turn_end(turn: Dictionary) -> float:
    return float(turn.start) + int(turn.bars) * float(turn.bar)


## 준비 안내 시작 (차례 앞)
static func ready_t(turn: Dictionary) -> float:
    return float(turn.start) - int(turn.gap) * float(turn.beat)


## 노트 시각 (진행자·플레이어 같은 자리)
static func note_time(turn: Dictionary, n: Array) -> float:
    return float(turn.start) + int(n[0]) / 1000.0


static func note_end_time(turn: Dictionary, n: Array) -> float:
    return float(turn.start) + int(n[2]) / 1000.0


static func is_fever(n: Array) -> bool:
    return n.size() > 2 and int(n[2]) >= 0 and not is_roll(n)


## 연타 노트 [시작, 0, 끝, 1]: 그 동안 둥·딱 아무거나 많이 칠수록 점수 (판정 없음)
static func is_roll(n: Array) -> bool:
    return n.size() > 3 and int(n[3]) == 1


## 시작~끝 구간을 차지하는 노트 (피버·연타)
static func has_span(n: Array) -> bool:
    return n.size() > 2 and int(n[2]) >= 0


const ROLL_POINTS := 12             ## 연타 한 번
const ROLL_RATE_CAP := 18.0         ## 1초에 이보다 많이 친 것은 안 셈 (서버가 자름)
const GOGO_MULT := 1.2              ## 고고타임(신나는 구간, 차례 kit 1): 점수 1.2배


static func roll_cap(turn: Dictionary, n: Array) -> int:
    return int(ceil((note_end_time(turn, n) - note_time(turn, n)) * ROLL_RATE_CAP)) + 1


static func is_gogo(turn: Dictionary) -> bool:
    return int(turn.get("kit", 0)) == 1


## 봇 연타 횟수 (서버·화면이 같은 씨앗)
static func bot_roll(turn: Dictionary, n: Array, skill: float, seed_value: int) -> int:
    var rng := RandomNumberGenerator.new()
    rng.seed = seed_value
    var dur := note_end_time(turn, n) - note_time(turn, n)
    return int(dur * rng.randf_range(6.0, 9.0 + skill * 5.0))


## 판정할 노트 수 (피버 = 누름·뗌 2개)
static func units(notes: Array) -> int:
    var u := 0
    for n in notes:
        if is_roll(n):
            continue
        u += 2 if is_fever(n) else 1
    return u


## 판정 (누름): 아직 안 맞힌 노트(한 번 치기·피버 시작) 중 같은 북·가장 가까운 것 → [노트 번호, 판정, 어긋난 초(+ = 늦음)]
## notes: [[ms, lane, end], ...], taken: 맞힌 노트 번호 Dictionary (피버 끝은 -(번호+1))
static func judge_response(turn: Dictionary, notes: Array, taken: Dictionary, lane: int, t: float) -> Array:
    var best := -1
    var best_off := 1e9
    for i in notes.size():
        if taken.has(i) or int(notes[i][1]) != lane or is_roll(notes[i]):
            continue
        var off := t - note_time(turn, notes[i])
        if absf(off) < absf(best_off):
            best_off = off
            best = i
    if best < 0 or absf(best_off) > BAD:
        return [-1, "extra", 0.0]
    return [best, timing_judge(absf(best_off)), best_off]


static func timing_judge(off: float) -> String:
    return "perfect" if off <= PERFECT else ("good" if off <= GOOD else ("bad" if off <= BAD else "miss"))


## 판정 (피버 뗌): 끝 시각과 비교. 너무 일찍·늦게 떼면 MISS
static func judge_release(turn: Dictionary, note: Array, t: float) -> String:
    return timing_judge(absf(t - note_end_time(turn, note)))


## 봇: 노트마다 판정을 무작위로 (실력 skill 0~1). count = 노트 수 (피버 = 2)
static func bot_judgements(count: int, skill: float, seed_value: int) -> Array:
    var rng := RandomNumberGenerator.new()
    rng.seed = seed_value
    var out := []
    for i in count:
        var r := rng.randf()
        var p := 0.25 + skill * 0.35
        var g := p + 0.3
        var b := g + 0.15
        out.append("perfect" if r < p else ("good" if r < g else ("bad" if r < b else "miss")))
    return out
