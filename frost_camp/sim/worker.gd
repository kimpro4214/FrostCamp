class_name Worker
extends SimAgent
## 고용한 일꾼. 역할(lumberjack, miner, hunter, fisher, porter, cashier)에 따라 worker_brain이 목표를 정한다.
## 플레이어처럼 위치는 바깥이 옮기고, 근접 규칙은 sim이 판정한다.

var role: String
var speed: float
var damage: int
## 이번 프레임에 가려는 곳. {"kind": String, "pos": Vector2, "stop": float}
var target := {}
## 짐을 다 내릴 때까지 배달 중인지
var delivering := false
## 전담 판매대 번호(계산원). -1이면 돈이 가장 많이 쌓인 판매대를 돌아다닌다.
var stall := -1
## 운반꾼이 이번에 나르는 품목("log" 또는 "meat")
var carry_item := "log"
## 전담 라인 품목(라인 운반꾼). 비어 있으면 더 많이 쌓인 적치장을 나른다.
var line := ""
## 컨베이어로 바뀌어 물러난 운반꾼. 아무 일도 하지 않고 나간다.
var retired := false
## 습격 곰에게 쓰러졌다. 물러난 일꾼처럼 아무 일도 하지 않는다(화면은 넘어져 사라진다).
var dead := false
## 이 일꾼을 고용한 구매 존 id. 쓰러지면 그 존 단계가 하나 내려가 다시 고용해야 한다.
var zone_id := ""
## 서리 투척 곰에게 맞아 둔화된 남은 시간(초)
var chill_left := 0.0


func _init(worker_role: String, start_pos: Vector2, config: Dictionary) -> void:
	super(start_pos, int(config.get("capacity", 0)), float(config.get("hp", 1.0)))
	role = worker_role
	speed = float(config.speed)
	damage = int(config.get("damage", 0))
	target = {"kind": "idle", "pos": start_pos, "stop": 0.0}
