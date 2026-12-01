extends "res://scripts/core/game_module.gd"
## 헬창 3대 측정하기 모듈 정보


func _init() -> void:
	id = "gym_lift"
	display_name = "헬창 3대 측정하기"
	description = "오늘은 3대 측정하는 날! 스쿼트 → 벤치프레스 → 데드리프트 무게를 정하고(기본 130·70·150kg, +5kg 마다 어려워짐, 최대 +150, 3대 합계 350~800kg) 미니게임으로 1RM 도전. 종목마다 기회 2번 — 성공한 무거운 쪽이 기록. 3대 합계가 가장 무거운 사람이 1등"
	min_players = 2
	max_players = 8
	supports_bots = true
	supports_teams = true
	game_script_path = "res://games/gym_lift/gym_game.gd"
	thumbnail_path = "res://games/gym_lift/thumbnail.png"
	accent = Color(0.85, 0.3, 0.25)
