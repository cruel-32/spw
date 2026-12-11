extends Node
## 경기 화면에서 "불러오는 중" 표시를 이어받아, 화면이 준비되고 서버의 시작 신호가 오면 닫는다 (PartyGame.add_common_ui 가 붙임)
##   클라이언트: 화면 준비 중 → "게임 불러오는 중…", 준비 끝(loaded 보냄) → "다른 플레이어를 기다리는 중…", 시작 신호 → 닫음
##   혼자 연습: 잠깐 멈춘 채 미리 데우기(PartyGame.warm_up)를 마치고 닫음
##   두 경우 모두 화면은 '다음 게임 안내'(LoadingOverlay.show_game — 게임 이름·조작·규칙)

const LoadingOverlay := preload("res://scripts/ui/loading_overlay.gd")

var game: Node
var _frames := 0
var _offline_warming := false


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
    _frames += 1
    var tree := get_tree()
    if game:
        LoadingOverlay.show_game(tree, String(game.get("module_id")))
    if game and game.get_meta("loading_song", false):
        LoadingOverlay.open(tree, "곡 불러오는 중…")
        return
    if game == null or not game.is_client():
        if game and not game.is_server() and _frames > 2 and not _offline_warming:
            _offline_warming = true
            _warm_offline()
        elif game == null and _frames > 3:
            LoadingOverlay.close(tree)
            queue_free()
        return
    if _started():
        if game.ready_sent_ms > 0:
            print("[load] peer_wait_ms=", Time.get_ticks_msec() - int(game.ready_sent_ms))
        LoadingOverlay.close(tree)
        queue_free()
        return
    var msg := "게임 불러오는 중…"
    if bool(game.get("loaded_sent")):
        msg = "다른 플레이어를 기다리는 중…"
    elif not bool(game.get("warm_done")):
        msg = "게임 준비 중… (경기 중 끊기지 않게 미리 불러오고 있어요)"
    LoadingOverlay.open(tree, msg)


## 혼자 연습: 멈춘 채(카운트다운이 흐르지 않게) 데우고 닫음
func _warm_offline() -> void:
    var tree := get_tree()
    LoadingOverlay.open(tree, "준비 중…")
    tree.paused = true
    await game.warm_up()
    if is_instance_valid(tree):
        tree.paused = false
    LoadingOverlay.close(tree)
    queue_free()


## 서버의 시작 신호를 받았나 (게임마다 시작 시각 변수 이름이 다름)
func _started() -> bool:
    for key in ["play_start_t", "t0"]:
        var v = game.get(key)
        if v != null:
            return float(v) > 0.0
    return int(game.get("state")) != 0
