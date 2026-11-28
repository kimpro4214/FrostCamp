class_name Raid
extends RefCounted
## 습격 웨이브 진행. 서식지를 연 뒤 start_delay초가 지나면 interval초마다 경고가 뜨고,
## warning초 뒤 적 무리가 스폰 지점(후반에는 2개 길목 동시)에서 나온다. 무리를 다 막아야 다음 웨이브 시계가 돈다.
## 웨이브가 오르면 북극곰 외에 도둑 펭귄 떼(약탈), 서리 투척 곰(원거리 견제)이 섞여 나온다.

enum State { DORMANT, WAITING, WARNING, ATTACKING }

var config: Dictionary
var spawns: Array[Vector2] = []
var state := State.DORMANT
## 다음 단계까지 남은 시간(대기 중이면 경고까지, 경고 중이면 습격까지)
var time_left := 0.0
## 지금까지 시작된 웨이브 수. 첫 웨이브가 1이다.
var wave := 0
var spawn_pos := Vector2.ZERO
## 이번 웨이브가 나오는 주 스폰 번호(spawns)와 전체 스폰 번호 목록(2길목 동시 습격 포함)
var spawn_index := 0
var spawn_indices: Array[int] = []
## 이번 웨이브 테마("bear", "penguin", "frost", "mixed")
var wave_theme := "bear"
var bears: Array[RaidBear] = []


func _init(raid_config: Dictionary, spawn_points: Array[Vector2]) -> void:
	config = raid_config
	spawns = spawn_points


## 서식지를 열면 부른다. 첫 경고까지 시계가 돌기 시작한다.
func activate() -> void:
	if state == State.DORMANT:
		state = State.WAITING
		time_left = float(config.start_delay)


func alive_count() -> int:
	var count := 0
	for bear in bears:
		if bear.is_alive():
			count += 1
	return count


## 웨이브 n에 나올 곰 수와 체력
func wave_count(n: int) -> int:
	return mini(int(config.count_base) + int(config.count_growth) * (n - 1), int(config.count_max))


func wave_hp(n: int) -> int:
	return int(config.hp_base) + int(config.hp_growth) * (n - 1)


## 상태가 바뀌면 그 이름을 돌려준다("warning", "attack", "cleared"). 아니면 빈 문자열.
func tick(delta: float, rng: RandomNumberGenerator) -> String:
	match state:
		State.WAITING:
			time_left -= delta
			if time_left <= 0.0:
				state = State.WARNING
				time_left = float(config.warning)
				_plan_next_wave(wave + 1, rng)
				return "warning"
		State.WARNING:
			time_left -= delta
			if time_left <= 0.0:
				wave += 1
				state = State.ATTACKING
				_spawn_wave(wave, rng)
				return "attack"
		State.ATTACKING:
			if alive_count() == 0:
				state = State.WAITING
				time_left = float(config.interval)
				return "cleared"
	return ""


func _plan_next_wave(next_wave: int, rng: RandomNumberGenerator) -> void:
	spawn_index = rng.randi() % spawns.size()
	spawn_pos = spawns[spawn_index]
	spawn_indices = [spawn_index]
	var peng_cfg: Dictionary = config.get("penguin", {})
	var frost_cfg: Dictionary = config.get("frost_bear", {})
	var dual_wave := int(config.get("dual_gate_wave", 999))
	var peng_wave := int(peng_cfg.get("unlock_wave", 999))
	var frost_wave := int(frost_cfg.get("unlock_wave", 999))
	if next_wave >= dual_wave and spawns.size() >= 2:
		var second := (spawn_index + 1 + rng.randi() % (spawns.size() - 1)) % spawns.size()
		spawn_indices.append(second)
		wave_theme = "mixed"
	elif not peng_cfg.is_empty() and next_wave >= peng_wave and (next_wave == peng_wave or next_wave % 3 == 0):
		wave_theme = "penguin"
	elif not frost_cfg.is_empty() and next_wave >= frost_wave:
		wave_theme = "frost"
	else:
		wave_theme = "bear"


func _spawn_wave(n: int, rng: RandomNumberGenerator) -> void:
	bears.clear()
	if spawn_indices.is_empty():
		spawn_indices = [spawn_index]
	var peng_cfg: Dictionary = config.get("penguin", {})
	var frost_cfg: Dictionary = config.get("frost_bear", {})
	match wave_theme:
		"penguin":
			_spawn_penguins(n, spawn_indices[0], rng, peng_cfg)
		"frost":
			_spawn_frost_squad(n, spawn_indices[0], rng, frost_cfg, wave_count(n))
		"mixed":
			var gate_a := spawn_indices[0]
			var gate_b := spawn_indices[1] if spawn_indices.size() > 1 else gate_a
			var main_count := maxi(wave_count(n) - 1, 3)
			_spawn_frost_squad(n, gate_a, rng, frost_cfg, main_count)
			if not peng_cfg.is_empty() and n % 2 == 0:
				_spawn_penguins(n, gate_b, rng, peng_cfg, 5)
			else:
				_spawn_bears(n, gate_b, rng, 2)
		_:
			_spawn_bears(n, spawn_indices[0], rng, wave_count(n))


func _spawn_bears(n: int, gate_idx: int, rng: RandomNumberGenerator, count: int) -> void:
	var origin := spawns[gate_idx]
	for i in count:
		var offset := Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5))
		var b := RaidBear.new(origin + offset, wave_hp(n), float(config.speed), "bear")
		b.spawn_index = gate_idx
		bears.append(b)


func _spawn_frost_squad(n: int, gate_idx: int, rng: RandomNumberGenerator, frost_cfg: Dictionary, total: int) -> void:
	var frost_count := 1 if n < 7 else 2
	frost_count = mini(frost_count, maxi(total - 1, 1))
	_spawn_bears(n, gate_idx, rng, maxi(total - frost_count, 1))
	var origin := spawns[gate_idx]
	var f_hp := roundi(float(wave_hp(n)) * float(frost_cfg.get("hp_mult", 1.3)))
	var f_speed := float(frost_cfg.get("speed", 1.6))
	for i in frost_count:
		var offset := Vector2(rng.randf_range(-1.8, 1.8), rng.randf_range(-1.8, 1.8))
		var fb := RaidBear.new(origin + offset, f_hp, f_speed, "frost_bear")
		fb.spawn_index = gate_idx
		bears.append(fb)


func _spawn_penguins(n: int, gate_idx: int, rng: RandomNumberGenerator, peng_cfg: Dictionary, max_override: int = 0) -> void:
	var base := int(peng_cfg.get("count_base", 5))
	var growth := int(peng_cfg.get("count_growth", 1))
	var cap := max_override if max_override > 0 else int(peng_cfg.get("count_max", 8))
	var count := mini(base + maxi(n - int(peng_cfg.get("unlock_wave", 3)), 0) * growth, cap)
	var p_hp := int(peng_cfg.get("hp_base", 4)) + int(peng_cfg.get("hp_growth", 1)) * maxi(n - 3, 0)
	var p_speed := float(peng_cfg.get("speed", 3.6))
	var origin := spawns[gate_idx]
	for i in count:
		var offset := Vector2(rng.randf_range(-2.2, 2.2), rng.randf_range(-2.2, 2.2))
		var p := RaidBear.new(origin + offset, p_hp, p_speed, "penguin")
		p.spawn_index = gate_idx
		p.flee_pos = origin
		bears.append(p)
