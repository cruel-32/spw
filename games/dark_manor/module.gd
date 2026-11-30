extends "res://scripts/core/game_module.gd"
## 깜깜 저택 모듈 정보 — 파티 게임 목록(MODULES)이 아니라 GameRegistry.HIDDEN 에 있다
## (파티 게임 방의 게임 고르기·'랜덤'에 안 나오고, 깜깜 저택 전용 방에서만 시작)


func _init() -> void:
	id = "dark_manor"
	display_name = "깜깜 저택"
	description = "밤이 되면 모두 똑같은 유령 잠옷을 입는 저택. 그중 몇 명은 꼬마 좀비! 밤마다 간식을 찾아 먹고, 아침엔 투표로 수상한 사람을 처형해요"
	min_players = 6
	max_players = 12
	supports_bots = false
	supports_teams = false
	game_script_path = "res://games/dark_manor/manor_game.gd"
	accent = Color(0.36, 0.24, 0.5)
	arena_half = 30.0
	show_ground = false
