extends "res://scripts/core/game_module.gd"
## 물틀그라운드 (배틀그라운드 패러디 물총 싸움) 모듈 정보 — 폴더·id 는 예전 이름 water_battle 그대로


func _init() -> void:
	id = "water_battle"
	display_name = "물틀그라운드"
	description = "물총 다섯 가지 중 하나를 골라 도시에서 물총 싸움! 건물에 들어가 숨고 옥상에서 저격하고, 떨어진 총·물병·탄약을 줍고, 발사대·트램펄린·가속 트랙·맨홀로 날아다녀요. 탄이 떨어지면 맨손 밀치기! 흠뻑 젖혀 쓰러뜨린 수가 많을수록 1등 — 이겼닭! 오늘 저녁은 물닭이다"
	min_players = 2
	max_players = 12
	supports_bots = true
	supports_teams = true
	game_script_path = "res://games/water_battle/water_game.gd"
	thumbnail_path = "res://games/water_battle/thumbnail.png"
	accent = Color(0.2, 0.62, 0.98)
	arena_half = 76.0


## 경기장 크기: 블록(38m) 수 = 6명까지 4×4, 9명까지 5×5, 그보다 많으면 6×6
static func blocks_for(players: int) -> int:
	return 4 if players <= 6 else (5 if players <= 9 else 6)


## 이 경기에 들어올 인원 (water_game._entries 와 같은 규칙: 봇 채우기·팀 크기 포함)
static func players_for(cfg: Dictionary) -> int:
	if cfg.is_empty():
		var bots := 5
		if OS.get_environment("SPW_BOTS") != "":
			bots = int(OS.get_environment("SPW_BOTS"))
		return 1 + bots
	var teams := int(cfg.get("teams", 0))
	var members: Array = cfg.get("members", [])
	if teams >= 2:
		return maxi(teams * int(cfg.get("team_size", 0)), members.size())
	if bool(cfg.get("bot_fill", false)):
		return maxi(int(cfg.get("max", members.size())), members.size())
	return members.size()


func arena_half_for(cfg: Dictionary) -> float:
	return blocks_for(players_for(cfg)) * 19.0
