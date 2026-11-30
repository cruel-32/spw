extends "res://scripts/core/game_module.gd"
## 꽈당 레이스 모듈 정보


func _init() -> void:
	id = "obstacle_race"
	display_name = "꽈당 레이스"
	description = "빙글 막대·흔들 망치·가짜 문… 판마다 바뀌는 장애물 코스를 달려 먼저 결승선에! 떨어져도 깃발에서 다시"
	min_players = 2
	max_players = 12
	supports_bots = true
	supports_teams = true
	game_script_path = "res://games/obstacle_race/race_game.gd"
	thumbnail_path = "res://games/obstacle_race/thumbnail.png"
	accent = Color(0.98, 0.55, 0.25)
	arena_half = 40.0
	show_ground = false             # 하늘 위 코스 — 아래는 바다가 다 가림
