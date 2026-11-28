class_name RaidBear
extends RefCounted
## 습격 웨이브의 적 한 마리.
## - "bear": 방벽과 시설, 가까운 일꾼을 부수는 북극곰.
## - "penguin": 방벽을 넘어 판매대 돈·적치장 자원을 훔쳐 도망가는 도둑 펭귄.
## - "frost_bear": 멀리서 얼음 덩어리를 던져 용병과 포탑을 공격·둔화시키는 서리 투척 곰.

var pos: Vector2
var max_hp: int
var hp: int
var speed: float
var kind := "bear"
var attack_timer := 0.0
var ranged_timer := 0.0
## 지금 노리는 시설 번호(sim.structures). 없으면 -1.
var target := -1
## 방벽을 뚫었는지. 뚫은 뒤에는 방벽을 더 노리지 않고 안쪽 시설로 간다.
var breached := false
## 이 적이 노리는 길목 방벽 구간(시설 번호). 없으면 -1.
var gate := -1
## 이 적이 나온 스폰 번호(sim.raid.spawns)
var spawn_index := 0
## 아직 거쳐 가야 할 점들(길목 바깥 접근점, 길목 안쪽 점). 비면 목표로 곧장 간다.
var path: Array = []
## 도둑 펭귄 전용: 약탈 후 도주 중인지, 도망쳤는지, 훔친 금액, 도주 목표 지점
var fleeing := false
var escaped := false
var stolen_money := 0
var flee_pos := Vector2.ZERO


func _init(spawn_pos: Vector2, bear_hp: int, bear_speed: float, enemy_kind: String = "bear") -> void:
	pos = spawn_pos
	max_hp = bear_hp
	hp = bear_hp
	speed = bear_speed
	kind = enemy_kind
	flee_pos = spawn_pos


func is_alive() -> bool:
	return hp > 0 and not escaped


## damage만큼 맞는다. 이번 공격으로 쓰러지면 true.
func take_hit(damage: int) -> bool:
	if not is_alive():
		return false
	hp = maxi(hp - damage, 0)
	return hp == 0
