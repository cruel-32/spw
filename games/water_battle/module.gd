extends "res://scripts/core/game_module.gd"
## 물총 대작전 모듈 정보


func _init() -> void:
	id = "water_battle"
	display_name = "물총 대작전"
	description = "무기를 하나 골라 물총 싸움! 엄폐물 뒤에 숨고 건물 옥상에서 저격해요. 흠뻑 젖혀 쓰러뜨린 수가 많을수록 1등 (쓰러져도 3초 뒤 다시)"
	min_players = 2
	max_players = 12
	supports_bots = true
	supports_teams = true
	game_script_path = "res://games/water_battle/water_game.gd"
	thumbnail_path = "res://games/water_battle/thumbnail.png"
	accent = Color(0.2, 0.62, 0.98)
	arena_half = 40.0
