extends "res://scripts/core/game_module.gd"
## 또르르 골프 모듈 정보


func _init() -> void:
	id = "mini_golf"
	display_name = "또르르 골프"
	description = "풍차·언덕·외나무다리… 6개 홀을 모두 함께 동시에! 방향을 잡고 힘을 모아 톡, 적은 타수로 넣으면 1등"
	min_players = 2
	max_players = 12
	supports_bots = true
	supports_teams = true
	game_script_path = "res://games/mini_golf/golf_game.gd"
	thumbnail_path = "res://games/mini_golf/thumbnail.png"
	accent = Color(0.35, 0.78, 0.4)
	arena_half = 40.0
	show_ground = false             # 하늘 위 코스 — 아래는 바다가 다 가림
