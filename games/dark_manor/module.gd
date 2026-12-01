extends "res://scripts/core/game_module.gd"
## 깜깜 저택 모듈 정보 — 파티 게임 목록(MODULES)이 아니라 GameRegistry.HIDDEN 에 있다
## (파티 게임 방의 게임 고르기·'랜덤'에 안 나오고, 깜깜 저택 전용 방에서만 시작)


func _init() -> void:
	id = "dark_manor"
	display_name = "깜깜 저택 (실험 중)"
	description = "저녁이 되면 불이 꺼지는 저택. 그중 몇 명은 꼬마 좀비! 저녁마다 가구를 뒤져 간식을 찾아 먹고, 낮엔 투표로 수상한 사람을 처형해요"
	min_players = 6
	max_players = 12
	supports_bots = false
	supports_teams = false
	game_script_path = "res://games/dark_manor/manor_game.gd"
	accent = Color(0.36, 0.24, 0.5)
	arena_half = 30.0
	show_ground = false
