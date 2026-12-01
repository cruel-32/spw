extends RefCounted
## 물총 대작전 무기. 모두 물 — 맞으면 젖음(체력 감소), 0 이 되면 흠뻑 젖어 쓰러짐
##   auto: 누르고 있으면 계속 · rate: 초당 발 수 · dmg: 한 발 피해 · pellets: 한 번에 나가는 물방울
##   speed·grav: 물방울 속도·중력 · range: 날아가는 거리 · hip/aim: 퍼짐(도) · mag: 탄창 · res: 여분 탄(탄창 밖)
##   reload: 재장전 초 · splash: 터지면 반경 피해 (물풍선) · move: 들고 있을 때 이동 배율 · fov: 조준 시야각
##   spin: 쏘기 전 돌리는 시간 · knock: 맞으면 밀려나는 세기 · slow: 맞으면 느려지는 초 (거품)
## 처음·다시 나올 때 고르는 무기 = LIST, 경기장에 떨어진 것으로만 줍는 무기 = ITEM_ONLY
## 탄(탄창+여분)을 다 쓰면 그 총은 빈 총 — 가진 총이 모두 비면 맨손 밀치기 (총이나 탄약통을 주울 때까지)

const LIST := ["rifle", "shotgun", "sniper", "balloon", "gatling"]
const ITEM_ONLY := ["hose", "burst", "bubble"]
const ALL := ["rifle", "shotgun", "sniper", "balloon", "gatling", "hose", "burst", "bubble"]
const FIST := ""                        ## 맨손 (탄이 다 떨어짐)
const MAX_GUNS := 2                     ## 동시에 들 수 있는 총

const W := {
	"rifle": {"name": "스플래셔", "kind": "물총 소총", "desc": "빠르게 연사 · 어디서나 무난",
		"auto": true, "rate": 9.0, "dmg": 12, "pellets": 1, "speed": 70.0, "grav": 2.0, "range": 48.0,
		"hip": 3.2, "aim": 0.7, "mag": 30, "res": 90, "reload": 1.6, "splash": 0.0, "move": 1.0, "fov": 52.0, "spin": 0.0,
		"knock": 0.0, "slow": 0.0, "color": Color(0.3, 0.75, 1.0)},
	"shotgun": {"name": "소나기", "kind": "물 샷건", "desc": "가까이서 한 방이 큼 · 멀면 약함",
		"auto": false, "rate": 1.25, "dmg": 11, "pellets": 9, "speed": 55.0, "grav": 4.0, "range": 17.0,
		"hip": 8.5, "aim": 6.0, "mag": 6, "res": 18, "reload": 2.0, "splash": 0.0, "move": 1.05, "fov": 60.0, "spin": 0.0,
		"knock": 0.6, "slow": 0.0, "color": Color(0.35, 0.9, 0.85)},
	"sniper": {"name": "물대포 저격총", "kind": "저격총", "desc": "조준하면 멀리 정확히 · 한 방 75",
		"auto": false, "rate": 0.8, "dmg": 75, "pellets": 1, "speed": 170.0, "grav": 0.5, "range": 150.0,
		"hip": 7.0, "aim": 0.0, "mag": 5, "res": 10, "reload": 2.3, "splash": 0.0, "move": 0.92, "fov": 22.0, "spin": 0.0,
		"knock": 3.0, "slow": 0.0, "color": Color(0.45, 0.55, 1.0)},
	"balloon": {"name": "물풍선 바주카", "kind": "물풍선 발사기", "desc": "포물선 · 터지면 둘레까지 흠뻑 (점프와 함께 쓰면 높이 날아요)",
		"auto": false, "rate": 0.9, "dmg": 70, "pellets": 1, "speed": 26.0, "grav": 9.0, "range": 60.0,
		"hip": 2.0, "aim": 0.8, "mag": 4, "res": 8, "reload": 2.4, "splash": 3.6, "move": 0.95, "fov": 50.0, "spin": 0.0,
		"knock": 0.0, "slow": 0.0, "color": Color(1.0, 0.45, 0.6)},
	"gatling": {"name": "물보라 개틀링", "kind": "개틀링", "desc": "쏟아붓기 · 무거워서 느림 · 돌리는 데 0.4초",
		"auto": true, "rate": 16.0, "dmg": 7, "pellets": 1, "speed": 60.0, "grav": 2.5, "range": 40.0,
		"hip": 5.0, "aim": 3.0, "mag": 90, "res": 180, "reload": 3.0, "splash": 0.0, "move": 0.78, "fov": 56.0, "spin": 0.4,
		"knock": 0.0, "slow": 0.0, "color": Color(0.55, 0.85, 1.0)},
	# ---- 주워야만 나오는 총
	"hose": {"name": "소방 호스", "kind": "물줄기", "desc": "가까이서 쉬지 않고 뿜어 밀어냄",
		"auto": true, "rate": 20.0, "dmg": 5, "pellets": 1, "speed": 34.0, "grav": 6.0, "range": 15.0,
		"hip": 3.5, "aim": 2.2, "mag": 160, "res": 160, "reload": 2.6, "splash": 0.0, "move": 0.9, "fov": 62.0, "spin": 0.0,
		"knock": 1.1, "slow": 0.0, "color": Color(0.85, 0.95, 1.0)},
	"burst": {"name": "삼단 물총", "kind": "세 발 연속", "desc": "한 번에 세 줄기 · 가운데 거리 강자",
		"auto": false, "rate": 2.4, "dmg": 15, "pellets": 3, "speed": 85.0, "grav": 1.5, "range": 60.0,
		"hip": 2.4, "aim": 0.9, "mag": 8, "res": 16, "reload": 1.8, "splash": 0.0, "move": 1.0, "fov": 48.0, "spin": 0.0,
		"knock": 0.0, "slow": 0.0, "color": Color(0.4, 0.95, 0.55)},
	"bubble": {"name": "거품 대포", "kind": "끈적 거품", "desc": "맞으면 2초 동안 느려짐",
		"auto": false, "rate": 3.0, "dmg": 18, "pellets": 1, "speed": 32.0, "grav": 1.2, "range": 38.0,
		"hip": 2.2, "aim": 1.0, "mag": 10, "res": 20, "reload": 2.0, "splash": 0.0, "move": 1.0, "fov": 54.0, "spin": 0.0,
		"knock": 0.0, "slow": 2.0, "color": Color(0.85, 0.55, 1.0)},
}


static func get_w(k: String) -> Dictionary:
	return W.get(k, W["rifle"])


static func display_name(k: String) -> String:
	return "맨손 밀치기" if k == FIST else String(get_w(k).name)


## 한 방에 거리별 피해 (샷건만 멀수록 줄어듦)
static func damage_at(k: String, dist: float) -> int:
	var w := get_w(k)
	var d := int(w.dmg)
	if k == "shotgun":
		d = int(round(d * clampf(1.25 - dist / 16.0, 0.35, 1.0)))
	return d
