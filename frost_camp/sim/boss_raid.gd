class_name BossRaid
extends RefCounted
## 보스 레이드(빙하 곰왕). 기지의 빙하 동굴 입구에 잠시 서 있으면 플레이어와 용병이 레이드 영역으로 옮겨진다.
## - 1페이즈: 추격 + 3종 패턴 순환(빙하 돌진 → 빙결 충격파 링 → 표적 낙빙).
##   돌진을 아레나의 얼음 기둥으로 유도해 부딪히게 하면 기둥이 부서지며 곰왕이 그로기(받는 피해 2배)에 빠진다.
## - 2페이즈(HP 50% 이하): 얼음 방어막(얼음 대포 3배 특효, 파괴 시 경직) + 재생 얼음 수정 소환 + 2연속 돌진.
## - 돌진, 충격파, 표적 낙빙, 근접 휘두르기 모두 용병에게도 피해를 주어 용병이 쓰러질 수 있다.

signal started
signal ended(won: bool, reward: int)
## 쏜 자리와 닿은 자리(화면이 작살·포탄을 날린다)
signal shot(from: Vector2, to: Vector2, weapon: String)
signal boss_hit(damage: int)
signal boss_state_changed(state: String)
signal charge_warned(from: Vector2, to: Vector2)
signal shockwave_warned(pos: Vector2)
signal shockwave_hit(pos: Vector2)
signal pillar_changed(index: int, alive: bool)
signal phase_changed(phase: int)
signal shield_changed(hp: int, max_hp: int)
signal shield_broken
signal boss_staggered(duration: float)
signal crystal_spawned(index: int)
signal crystal_killed(index: int)
signal slam_warned(index: int)
signal slammed(index: int)
signal minion_spawned(index: int)
signal minion_killed(index: int)
## 곰왕이나 작은 곰이 사람을 쳤다(맞은 자리)
signal agent_hit(pos: Vector2)

const WEAPONS := ["harpoon", "spread", "cannon"]
const MINION_RADIUS := 0.8
const CRYSTAL_RADIUS := 0.9

var sim: FrostSim
var config: Dictionary
var weapons: Dictionary
var merc_config: Dictionary
var active := false
## 이긴 횟수. 곰왕 체력과 보상이 이만큼 커진다.
var wins := 0
var portal_pos: Vector2
var arena_center: Vector2
var arena_radius: float
var player_start: Vector2
var boss_start: Vector2
## 곰왕: {"pos", "hp", "max_hp", "shield", "max_shield", "phase", "state", "state_left", "contact", ...}
var boss := {}
## 아레나 얼음 기둥: [{"pos", "alive", "respawn"}]
var pillars: Array = []
## 재생 얼음 수정: [{"pos", "hp", "max_hp", "alive"}]
var crystals: Array = []
## 빙결 충격파 링: {"active", "pos", "left", "duration", "inner", "outer"}
var shockwave := {}
## 작은 곰: [{"pos", "hp", "timer", "alive"}]
var minions: Array = []
## 내려찍기: [{"pos", "left", "done"}]
var slams: Array = []
## 지금 고른 무기와 다음 사격까지 남은 시간
var weapon := "harpoon"
var cooldown := 0.0
## 레이드가 끝난 뒤(이기든 지든) 입구가 다시 열리기까지 남은 초
var reopen_left := 0.0
var _portal_wait := 0.0
var _pattern_timer := 0.0
var _pattern_step := 0
var _summon_timer := 0.0
var _shield_timer := 0.0
var _crystal_timer := 0.0
var _heal_carry := 0.0
var _merc_timers := {}


func _init(frost_sim: FrostSim, balance: Dictionary, layout: Dictionary) -> void:
	sim = frost_sim
	config = balance.get("boss", {})
	weapons = balance.get("weapons", {})
	merc_config = balance.get("mercs", {})
	var arena: Dictionary = layout.get("raid_arena", {})
	if arena.is_empty():
		return
	portal_pos = FrostSim._vec(arena.portal)
	arena_center = FrostSim._vec(arena.center)
	arena_radius = float(arena.radius)
	player_start = FrostSim._vec(arena.player_start)
	boss_start = FrostSim._vec(arena.boss_start)


func is_available() -> bool:
	return not config.is_empty() and portal_pos != Vector2.ZERO


## 출발 조건: 작살총이 있고, 기지에 습격이 오는 중이 아니며, 이미 레이드 중이 아니고, 지난 레이드 뒤 입구가 다시 열렸다.
func can_start() -> bool:
	return is_available() and not active and reopen_left <= 0.0 and sim.gun_level > 0 and sim.raid.state != Raid.State.ATTACKING


## 가진 무기인가(작살총은 작살총 존, 나머지는 각 무기 존을 사야 한다).
func has_weapon(name: String) -> bool:
	match name:
		"harpoon":
			return sim.gun_level > 0
		"spread":
			var zone := sim.find_zone("weapon_spread")
			return zone != null and zone.level > 0
		"cannon":
			var zone := sim.find_zone("weapon_cannon")
			return zone != null and zone.level > 0
	return false


func select_weapon(name: String) -> void:
	if has_weapon(name):
		weapon = name


## 레이드에 데려갈 수 있는 용병 번호들(sim.workers)
func mercs() -> Array[int]:
	var result: Array[int] = []
	for i in sim.workers.size():
		var w := sim.workers[i]
		if w.role == "merc" and not w.retired:
			result.append(i)
	return result


## 입구 위에 portal_delay초 서 있으면 출발한다.
func tick_portal(delta: float) -> void:
	reopen_left = maxf(reopen_left - delta, 0.0)
	if not can_start() or sim.player.pos.distance_to(portal_pos) > float(sim.balance.purchase.zone_radius):
		_portal_wait = 0.0
		return
	_portal_wait += delta
	if _portal_wait >= float(config.portal_delay):
		_portal_wait = 0.0
		start()


func portal_progress() -> float:
	return clampf(_portal_wait / float(config.portal_delay), 0.0, 1.0) if is_available() else 0.0


func start() -> void:
	active = true
	var max_hp := int(float(config.hp) * (1.0 + float(config.hp_growth) * wins))
	boss = {
		"pos": boss_start, "hp": max_hp, "max_hp": max_hp,
		"shield": 0, "max_shield": 0, "phase": 1,
		"state": "chase", "state_left": 0.0, "contact": 0.0,
		"charge_from": boss_start, "charge_to": boss_start, "charge_dir": Vector2.DOWN,
		"charge_hits": {}, "charge_combos": 0,
	}
	pillars.clear()
	var pillar_count := int(config.get("pillar_count", 0))
	var ring_r := float(config.get("pillar_ring_radius", arena_radius * 0.55))
	for k in pillar_count:
		var angle := PI / 4.0 + TAU * k / maxf(pillar_count, 1)
		pillars.append({"pos": arena_center + Vector2.from_angle(angle) * ring_r, "alive": true, "respawn": 0.0})
	crystals.clear()
	shockwave = {"active": false, "pos": boss_start, "left": 0.0, "duration": 1.0, "inner": 0.0, "outer": 0.0}
	minions.clear()
	slams.clear()
	_pattern_timer = 0.0
	_pattern_step = 0
	_summon_timer = 0.0
	_shield_timer = 0.0
	_crystal_timer = 0.0
	_heal_carry = 0.0
	cooldown = 0.0
	sim.player.pos = player_start
	sim.player.hp = sim.player.max_hp
	sim.player.dazed_left = 0.0
	var ids := mercs()
	for k in ids.size():
		var angle := TAU * k / maxf(ids.size(), 1.0)
		sim.workers[ids[k]].pos = player_start + Vector2.from_angle(angle) * 1.5
		sim.workers[ids[k]].hp = sim.workers[ids[k]].max_hp
	if not WEAPONS.has(weapon) or not has_weapon(weapon):
		weapon = "harpoon"
	started.emit()


func tick(delta: float) -> void:
	if not active:
		return
	cooldown = maxf(cooldown - delta, 0.0)
	_tick_pillars(delta)
	_tick_crystals(delta)
	_tick_boss(delta)
	_tick_slams(delta)
	_tick_minions(delta)
	_tick_mercs(delta)
	if boss.hp <= 0:
		_finish(true)
	elif sim.player.hp <= 0.0:
		_finish(false)


## 클릭한 자리 쪽으로 고른 무기를 쏜다. 쿨다운 중이면 false.
func shoot(target: Vector2) -> bool:
	if not active or cooldown > 0.0 or not has_weapon(weapon):
		return false
	var spec: Dictionary = weapons[weapon]
	cooldown = float(spec.cooldown)
	var from := sim.player.pos
	var dir := (target - from).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.UP
	var damage := _weapon_damage(weapon)
	var shots := int(spec.get("shots", 1))
	var spread := float(spec.get("angle", 0.0))
	for k in shots:
		var angle := (k - (shots - 1) / 2.0) * spread
		var d := dir.rotated(angle)
		var end := from + d * float(spec.range)
		var hit := _first_hit(from, end)
		var stop: Vector2 = hit.pos if hit.has("pos") else end
		if spec.has("splash"):
			_splash(stop, float(spec.splash), damage, weapon)
		elif hit.has("target"):
			_damage_target(hit.target, damage, weapon)
		shot.emit(from, stop, weapon)
	return true


func _weapon_damage(name: String) -> int:
	var spec: Dictionary = weapons[name]
	var base := int(spec.damage[clampi(sim.gun_level, 1, spec.damage.size()) - 1]) if spec.damage is Array else int(spec.damage)
	return maxi(roundi(float(base) * sim.perk_mult("player_damage_mult")), 1)


## from→to 선분에 처음 닿는 적(곰왕, 재생 수정, 작은 곰).
func _first_hit(from: Vector2, to: Vector2) -> Dictionary:
	var best := {}
	var best_t := INF
	var candidates: Array = [["boss", boss.pos, float(config.radius)]] if boss.hp > 0 else []
	for i in crystals.size():
		if crystals[i].alive:
			candidates.append([["crystal", i], crystals[i].pos, CRYSTAL_RADIUS])
	for i in minions.size():
		if minions[i].alive:
			candidates.append([i, minions[i].pos, MINION_RADIUS])
	var seg := to - from
	var length_sq := seg.length_squared()
	for c in candidates:
		var t := clampf((c[1] - from).dot(seg) / length_sq, 0.0, 1.0) if length_sq > 0.0 else 0.0
		var closest: Vector2 = from + seg * t
		if closest.distance_to(c[1]) <= c[2] and t < best_t:
			best_t = t
			best = {"target": c[0], "pos": closest}
	return best


func _splash(at: Vector2, radius: float, damage: int, weapon_name: String = "") -> void:
	if boss.hp > 0 and at.distance_to(boss.pos) <= radius + float(config.radius):
		_damage_target("boss", damage, weapon_name)
	for i in crystals.size():
		if crystals[i].alive and at.distance_to(crystals[i].pos) <= radius + CRYSTAL_RADIUS:
			_damage_target(["crystal", i], damage, weapon_name)
	for i in minions.size():
		if minions[i].alive and at.distance_to(minions[i].pos) <= radius:
			_damage_target(i, damage, weapon_name)


func _damage_target(target, damage: int, weapon_name: String = "") -> void:
	if typeof(target) == TYPE_STRING:
		if boss.shield > 0:
			var mult := float(config.get("shield_cannon_mult", 3.0)) if weapon_name == "cannon" else float(config.get("shield_normal_mult", 0.5))
			var s_dmg := maxi(roundi(float(damage) * mult), 1)
			boss.shield = maxi(boss.shield - s_dmg, 0)
			shield_changed.emit(boss.shield, boss.max_shield)
			boss_hit.emit(s_dmg)
			if boss.shield == 0:
				shield_broken.emit()
				_stagger(float(config.get("shield_break_stagger", 1.5)))
			return
		var final_dmg := damage
		if boss.state == "staggered":
			final_dmg = roundi(float(damage) * float(config.get("stagger_mult", 2.0)))
		boss.hp = maxi(boss.hp - final_dmg, 0)
		boss_hit.emit(final_dmg)
		return
	if typeof(target) == TYPE_ARRAY and target[0] == "crystal":
		var idx: int = target[1]
		var c: Dictionary = crystals[idx]
		if not c.alive:
			return
		c.hp -= damage
		if c.hp <= 0:
			c.alive = false
			crystal_killed.emit(idx)
		return
	var m: Dictionary = minions[target]
	m.hp -= damage
	if m.hp <= 0 and m.alive:
		m.alive = false
		minion_killed.emit(target)


## 파괴된 얼음 기둥은 일정 시간 뒤 다시 솟아오른다.
func _tick_pillars(delta: float) -> void:
	for i in pillars.size():
		var p: Dictionary = pillars[i]
		if p.alive:
			continue
		p.respawn -= delta
		if p.respawn <= 0.0:
			p.alive = true
			p.respawn = 0.0
			pillar_changed.emit(i, true)


## 살아 있는 재생 수정은 보스 체력을 조금씩 회복시킨다.
func _tick_crystals(delta: float) -> void:
	var alive := 0
	for c: Dictionary in crystals:
		if c.alive:
			alive += 1
	if alive > 0 and boss.hp > 0 and boss.hp < boss.max_hp:
		_heal_carry += float(config.get("crystal_heal_per_sec", 4.0)) * alive * delta
		var heal := int(_heal_carry)
		if heal > 0:
			_heal_carry -= heal
			boss.hp = mini(boss.hp + heal, boss.max_hp)


## 곰왕 행동 상태 머신: 추격 ↔ 돌진(기둥 충돌 그로기) ↔ 충격파 링 ↔ 표적 낙빙, HP 50% 이하 2페이즈.
func _tick_boss(delta: float) -> void:
	var phase2_ratio := float(config.get("phase2_ratio", 0.0))
	if boss.phase == 1 and phase2_ratio > 0.0 and boss.hp > 0 and float(boss.hp) <= float(boss.max_hp) * phase2_ratio:
		_enter_phase2()
		return
	# 2페이즈 방어막·재생 수정 재소환 시계
	if boss.phase >= 2:
		var shield_cd := float(config.get("shield_cooldown", 0.0))
		if boss.shield == 0 and shield_cd > 0.0 and int(config.get("shield_hp", 0)) > 0:
			_shield_timer += delta
			if _shield_timer >= shield_cd:
				_shield_timer = 0.0
				_activate_shield()
		var crystal_cd := float(config.get("crystal_interval", 0.0))
		if crystal_cd > 0.0 and int(config.get("crystal_count", 0)) > 0 and _alive_crystals() == 0:
			_crystal_timer += delta
			if _crystal_timer >= crystal_cd:
				_crystal_timer = 0.0
				_spawn_crystals()

	match boss.state:
		"phase_roar":
			boss.state_left -= delta
			if boss.state_left <= 0.0:
				_set_boss_state("chase")
			return
		"staggered":
			boss.state_left -= delta
			if boss.state_left <= 0.0:
				_set_boss_state("chase")
			return
		"charge_warn":
			boss.state_left -= delta
			if boss.state_left <= 0.0:
				boss.charge_hits = {}
				var dist := float(config.get("charge_dist", 14.0))
				var speed := float(config.get("charge_speed", 13.0))
				boss.state_left = dist / maxf(speed, 1.0)
				_set_boss_state("charge")
			return
		"charge":
			_tick_charge(delta)
			return
		"shockwave_warn":
			boss.state_left -= delta
			shockwave.left = maxf(boss.state_left, 0.0)
			if boss.state_left <= 0.0:
				_resolve_shockwave()
				_set_boss_state("chase")
			return

	# 기본 chase 상태: 플레이어 추격, 근접 접촉 피해(플레이어+용병), 패턴 및 졸개 소환
	var move_speed := float(config.speed) * (1.15 if boss.phase >= 2 else 1.0)
	var to_player: Vector2 = sim.player.pos - boss.pos
	if to_player.length() > float(config.contact_radius) * 0.8:
		boss.pos = _clamp_arena(boss.pos + to_player.limit_length(move_speed * delta))
	_tick_contact(delta)
	_tick_pattern_schedule(delta)
	_tick_summons(delta)


func _tick_contact(delta: float) -> void:
	var reach := float(config.contact_radius)
	var hit_player := sim.player.pos.distance_to(boss.pos) <= reach
	var near_mercs: Array[int] = []
	for id in mercs():
		if sim.workers[id].pos.distance_to(boss.pos) <= reach:
			near_mercs.append(id)
	if not hit_player and near_mercs.is_empty():
		boss.contact = 0.0
		return
	boss.contact += delta
	if boss.contact >= float(config.contact_interval):
		boss.contact = 0.0
		var dmg := float(config.contact_damage)
		if hit_player:
			_hurt_player(dmg)
		for id in near_mercs:
			_hurt_merc(id, dmg)


func _tick_pattern_schedule(delta: float) -> void:
	var has_patterns := config.has("pattern_interval")
	var interval := float(config.get("pattern_interval", config.get("slam_interval", 4.5)))
	if boss.phase >= 2:
		interval *= float(config.get("phase2_interval_mult", 0.78))
	_pattern_timer += delta
	if _pattern_timer < interval:
		return
	_pattern_timer = 0.0
	if not has_patterns:
		_warn_slams()
		return
	match _pattern_step:
		0:
			_start_charge_warn(2 if boss.phase >= 2 else 1)
		1:
			_start_shockwave_warn()
		2:
			_warn_slams()
	_pattern_step = (_pattern_step + 1) % 3


func _tick_summons(delta: float) -> void:
	_summon_timer += delta
	if _summon_timer >= float(config.summon_interval):
		_summon_timer = 0.0
		for k in int(config.summon_count):
			var spot: Vector2 = boss.pos + Vector2.from_angle(sim.rng.randf() * TAU) * 2.5
			minions.append({"pos": _clamp_arena(spot), "hp": int(config.minion_hp), "timer": 0.0, "alive": true})
			minion_spawned.emit(minions.size() - 1)


func _start_charge_warn(combos: int, warn_scale: float = 1.0) -> void:
	var dir: Vector2 = (sim.player.pos - boss.pos).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.DOWN
	var dist := float(config.get("charge_dist", 14.0))
	boss.charge_from = boss.pos
	boss.charge_dir = dir
	boss.charge_to = _clamp_arena(boss.pos + dir * dist)
	boss.charge_combos = combos
	boss.state_left = float(config.get("charge_warn", 1.0)) * warn_scale
	_set_boss_state("charge_warn")
	charge_warned.emit(boss.charge_from, boss.charge_to)


func _tick_charge(delta: float) -> void:
	var speed := float(config.get("charge_speed", 13.0))
	var next_pos := _clamp_arena(boss.pos + boss.charge_dir * speed * delta)
	var hit_edge := next_pos.distance_to(boss.pos) < speed * delta * 0.25
	var boss_r := float(config.radius)
	var pillar_r := float(config.get("pillar_radius", 0.9))
	# 얼음 기둥에 부딪히면 기둥이 부서지고 곰왕이 그로기(받는 피해 2배)에 빠진다!
	for i in pillars.size():
		var p: Dictionary = pillars[i]
		if p.alive and next_pos.distance_to(p.pos) <= boss_r + pillar_r:
			p.alive = false
			p.respawn = float(config.get("pillar_respawn", 16.0))
			boss.pos = next_pos
			boss.charge_combos = 0
			pillar_changed.emit(i, false)
			_stagger(float(config.get("stagger_time", 3.0)))
			return
	var half_w := float(config.get("charge_width", 2.4)) * 0.5 + 0.5
	var dmg := float(config.get("charge_damage", 4.0))
	if not boss.charge_hits.has("player") and next_pos.distance_to(sim.player.pos) <= half_w:
		boss.charge_hits["player"] = true
		_hurt_player(dmg)
	for id in mercs():
		if not boss.charge_hits.has(id) and next_pos.distance_to(sim.workers[id].pos) <= half_w:
			boss.charge_hits[id] = true
			_hurt_merc(id, dmg)
	boss.pos = next_pos
	boss.state_left -= delta
	if boss.state_left <= 0.0 or hit_edge:
		if boss.charge_combos > 1:
			_start_charge_warn(boss.charge_combos - 1, 0.75)
		else:
			_set_boss_state("chase")


func _start_shockwave_warn() -> void:
	var warn := float(config.get("shockwave_warn", 1.1))
	shockwave = {
		"active": true, "pos": boss.pos, "left": warn, "duration": warn,
		"inner": float(config.get("shockwave_inner", 2.8)),
		"outer": float(config.get("shockwave_outer", 6.5)),
	}
	boss.state_left = warn
	_set_boss_state("shockwave_warn")
	shockwave_warned.emit(boss.pos)


func _resolve_shockwave() -> void:
	shockwave.active = false
	var center: Vector2 = shockwave.pos
	var inner: float = shockwave.inner
	var outer: float = shockwave.outer
	var dmg := float(config.get("shockwave_damage", 3.0))
	var pd := sim.player.pos.distance_to(center)
	if pd >= inner and pd <= outer:
		_hurt_player(dmg)
	for id in mercs():
		var md := sim.workers[id].pos.distance_to(center)
		if md >= inner and md <= outer:
			_hurt_merc(id, dmg)
	shockwave_hit.emit(center)


func _enter_phase2() -> void:
	boss.phase = 2
	boss.charge_combos = 0
	shockwave.active = false
	boss.state_left = 0.8
	_set_boss_state("phase_roar")
	_activate_shield()
	_spawn_crystals()
	phase_changed.emit(2)


func _activate_shield() -> void:
	var sh := int(float(config.get("shield_hp", 0)) * (1.0 + float(config.hp_growth) * 0.5 * wins))
	if sh <= 0:
		return
	boss.shield = sh
	boss.max_shield = sh
	shield_changed.emit(sh, sh)


func _spawn_crystals() -> void:
	var count := int(config.get("crystal_count", 0))
	var hp := int(config.get("crystal_hp", 14))
	for k in count:
		var angle := sim.rng.randf() * TAU
		var spot := _clamp_arena(arena_center + Vector2.from_angle(angle) * (arena_radius * 0.65))
		crystals.append({"pos": spot, "hp": hp, "max_hp": hp, "alive": true})
		crystal_spawned.emit(crystals.size() - 1)


func _alive_crystals() -> int:
	var count := 0
	for c: Dictionary in crystals:
		if c.alive:
			count += 1
	return count


func _stagger(duration: float) -> void:
	shockwave.active = false
	boss.state_left = duration
	_set_boss_state("staggered")
	boss_staggered.emit(duration)


func _set_boss_state(new_state: String) -> void:
	boss.state = new_state
	boss_state_changed.emit(new_state)


## 플레이어 자리 하나와 살아 있는 용병(또는 둘레 무작위) 자리에 빨간 원을 띄운다.
func _warn_slams() -> void:
	var count := int(config.slam_count) + (1 if boss.phase >= 2 else 0)
	var alive_mercs := mercs()
	var picked := 0
	for k in count:
		var spot := sim.player.pos
		if k > 0:
			if picked < alive_mercs.size() and picked < 2:
				var m_id := alive_mercs[(sim.rng.randi() + picked) % alive_mercs.size()]
				spot = sim.workers[m_id].pos
				picked += 1
			else:
				spot += Vector2.from_angle(sim.rng.randf() * TAU) * sim.rng.randf_range(2.0, 5.0)
		slams.append({"pos": _clamp_arena(spot), "left": float(config.slam_warning), "done": false})
		slam_warned.emit(slams.size() - 1)


func _tick_slams(delta: float) -> void:
	for i in slams.size():
		var s: Dictionary = slams[i]
		if s.done:
			continue
		s.left -= delta
		if s.left > 0.0:
			continue
		s.done = true
		slammed.emit(i)
		var radius := float(config.slam_radius)
		if sim.player.pos.distance_to(s.pos) <= radius:
			_hurt_player(float(config.slam_damage))
		for id in mercs():
			if sim.workers[id].pos.distance_to(s.pos) <= radius:
				_hurt_merc(id, float(config.slam_damage))


## 작은 곰은 가장 가까운 사람(플레이어나 용병)에게 달려들어 문다.
func _tick_minions(delta: float) -> void:
	for m in minions:
		if not m.alive:
			continue
		var target_pos: Vector2 = sim.player.pos
		var target_merc := -1
		for id in mercs():
			if m.pos.distance_to(sim.workers[id].pos) < m.pos.distance_to(target_pos):
				target_pos = sim.workers[id].pos
				target_merc = id
		if m.pos.distance_to(target_pos) > 1.0:
			m.pos = m.pos.move_toward(target_pos, float(config.minion_speed) * delta)
			m.timer = 0.0
			continue
		m.timer += delta
		if m.timer >= 1.0:
			m.timer = 0.0
			if target_merc == -1:
				_hurt_player(float(config.minion_damage))
			else:
				_hurt_merc(target_merc, float(config.minion_damage))


## 용병은 곰왕 둘레 자기 자리로 가서, 사거리 안의 가장 가까운 적(수정/졸개 우선, 없으면 보스)을 쏜다.
func _tick_mercs(delta: float) -> void:
	var ids := mercs()
	for k in ids.size():
		var w := sim.workers[ids[k]]
		var angle := TAU * k / maxf(ids.size(), 1.0)
		var post: Vector2 = boss.pos + Vector2.from_angle(angle) * float(merc_config.keep_distance)
		w.pos = _clamp_arena(w.pos.move_toward(post, float(merc_config.speed) * delta))
		_merc_timers[ids[k]] = _merc_timers.get(ids[k], 0.0) + delta
		if _merc_timers[ids[k]] < float(merc_config.interval):
			continue
		var target = null
		var target_pos := Vector2.ZERO
		var best := float(merc_config.range)
		for i in minions.size():
			if minions[i].alive and w.pos.distance_to(minions[i].pos) < best:
				best = w.pos.distance_to(minions[i].pos)
				target = i
				target_pos = minions[i].pos
		for i in crystals.size():
			if crystals[i].alive and w.pos.distance_to(crystals[i].pos) < best:
				best = w.pos.distance_to(crystals[i].pos)
				target = ["crystal", i]
				target_pos = crystals[i].pos
		if target == null and w.pos.distance_to(boss.pos) <= float(merc_config.range):
			target = "boss"
			target_pos = boss.pos
		if target == null:
			continue
		_merc_timers[ids[k]] = 0.0
		var m_dmg := maxi(roundi(float(merc_config.damage) * sim.perk_mult("merc_damage_mult")), 1)
		_damage_target(target, m_dmg, "merc")
		shot.emit(w.pos, target_pos, "merc")


func _hurt_player(damage: float) -> void:
	sim.player.hp = maxf(sim.player.hp - damage, 0.0)
	agent_hit.emit(sim.player.pos)


func _hurt_merc(index: int, damage: float) -> void:
	agent_hit.emit(sim.workers[index].pos)
	sim._hurt_worker(index, damage)


func _clamp_arena(p: Vector2) -> Vector2:
	var offset := p - arena_center
	return arena_center + offset.limit_length(arena_radius)


## 레이드를 끝내고 기지 입구 옆으로 돌아온다. 이기면 돈과 보석을 받고(첫 처치 시 빙하 코어 획득) 곰왕이 다음엔 더 강해진다.
func _finish(won: bool) -> void:
	active = false
	reopen_left = float(config.get("reopen_delay", 0.0))
	var reward := 0
	var part := ""
	if won:
		reward = int(float(config.reward) * (1.0 + float(config.reward_growth) * wins))
		wins += 1
		sim.money += reward
		sim.total_earned += reward
		for k in int(config.gems):
			if not sim.player.stack.push("gem"):
				sim.money += int(sim.balance.items.gem.price)
		part = str(config.get("ship_part", ""))
	minions.clear()
	crystals.clear()
	pillars.clear()
	slams.clear()
	shockwave = {"active": false}
	var back := portal_pos + Vector2(2.0, -0.6)  # 입구 옆, 남쪽 방벽 안쪽
	sim.player.pos = back
	sim.player.hp = sim.player.max_hp
	sim.player.dazed_left = 0.0
	for id in mercs():
		sim.workers[id].pos = back
	ended.emit(won, reward)
	if part != "":
		sim.obtain_boss_core()
