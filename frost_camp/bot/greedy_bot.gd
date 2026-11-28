class_name GreedyBot
extends RefCounted
## 탐욕 봇. 살 수 있는 존 중 남은 금액이 가장 싼 것을 목표로 돈을 벌고 산다.
## 습격 곰이 오면 먼저 막고, 부서진 시설은 돈이 모이는 대로 고친다.
## 길찾기 없이 직선으로 움직이되 지역 울타리는 입구로 드나든다. 규칙 판정은 게임과 같은 FrostSim이 한다.

const STOP_DIST := {"tree": 1.0, "bear": 1.0, "hole": 0.3, "stall": 1.0, "cash": 0.4, "zone": 0.4, "gate": 0.05, "heat": 1.0, "portal": 0.3}
## 온기가 이 비율 밑으로 떨어지면 불가로 가서 WARM_UNTIL까지 녹인다.
const WARM_BELOW := 0.2
const WARM_UNTIL := 0.95
## 모닥불 연료가 이 비율 밑이면 원목을 넣으러 간다.
const FUEL_BELOW := 0.3

var sim: FrostSim
var time := 0.0
## [시간, 존 id, 레벨]
var purchases: Array = []
## false면 추위를 무시한다(추위 압박이 의미 있는지 비교할 때 쓴다).
var warm_up := true
## 모닥불 특전 3장 중 몇 번 카드를 고를지(0, 1, 2).
var perk_index := 0
var _delivering := false
var _warming := false


func _init(frost_sim: FrostSim) -> void:
	sim = frost_sim
	sim.zone_purchased.connect(func(id: String, level: int) -> void: purchases.append([time, id, level]))
	sim.part_unlocked.connect(func(part: String) -> void: purchases.append([time, part, 1]))


func step(delta: float) -> void:
	if sim.pending_perk_tier > 0:
		var opts := sim.perk_options(sim.pending_perk_tier)
		if not opts.is_empty():
			sim.choose_perk(str(opts[clampi(perk_index, 0, opts.size() - 1)].id))
	if sim.boss_raid.active:
		_step_boss(delta)
	else:
		var target := _route(_choose_target())
		var agent := sim.player
		var to_target: Vector2 = target.pos - agent.pos
		if to_target.length() > STOP_DIST[target.kind]:
			agent.pos += to_target.limit_length(sim.agent_speed(agent) * delta)
	# 일꾼은 worker_brain이 정한 목표로 직선 이동한다(게임에서는 길찾기).
	for worker in sim.workers:
		if worker.role == "merc" and sim.boss_raid.active:
			continue
		if worker.pos.distance_to(worker.target.pos) > worker.target.stop:
			worker.pos = worker.pos.move_toward(worker.target.pos, sim.agent_speed(worker) * delta)
	sim.tick(delta)
	time += delta


## 보스 레이드 중에는 돌진·충격파·빨간 원을 피하며 수정과 졸개를 먼저 정리하고 곰왕을 쏜다.
func _step_boss(delta: float) -> void:
	var raid := sim.boss_raid
	var p := sim.player.pos
	var move := Vector2.ZERO
	# 1. 돌진 예고/진행 선분에서 옆으로 비킨다.
	var bstate: String = raid.boss.get("state", "chase")
	if bstate == "charge_warn" or bstate == "charge":
		var a: Vector2 = raid.boss.get("charge_from", raid.boss.pos)
		var b: Vector2 = raid.boss.get("charge_to", raid.boss.pos)
		var seg := b - a
		var len_sq := seg.length_squared()
		if len_sq > 0.01:
			var t := clampf((p - a).dot(seg) / len_sq, 0.0, 1.0)
			var closest := a + seg * t
			var safe_w := float(raid.config.get("charge_width", 2.4)) * 0.5 + 1.4
			if p.distance_to(closest) < safe_w:
				var side := Vector2(-seg.y, seg.x).normalized()
				if (p - closest).dot(side) < 0.0:
					side = -side
				move += side * 4.0
	# 2. 빙결 충격파 링 안전지대(바깥쪽 또는 아주 가까우면 안쪽)로 피한다.
	if raid.shockwave.get("active", false):
		var sw: Dictionary = raid.shockwave
		var sw_pos: Vector2 = sw.pos
		var d := p.distance_to(sw_pos)
		if d >= float(sw.inner) - 0.4 and d <= float(sw.outer) + 0.4:
			var out: Vector2 = (p - sw_pos).normalized() if d > 0.01 else Vector2.RIGHT
			if d < (float(sw.inner) + float(sw.outer)) * 0.45:
				move -= out * 3.5
			else:
				move += out * 3.5
	# 3. 빨간 원 낙빙 회피
	var slam_r := float(raid.config.slam_radius) + 0.8
	for s: Dictionary in raid.slams:
		if not s.done and p.distance_to(s.pos) < slam_r:
			var away: Vector2 = p - s.pos
			move += (away.normalized() if away.length() > 0.01 else Vector2.RIGHT) * 3.0
	if move == Vector2.ZERO:
		var threat: Vector2 = raid.boss.pos
		var threat_dist := p.distance_to(threat)
		for m: Dictionary in raid.minions:
			if m.alive and p.distance_to(m.pos) < threat_dist:
				threat = m.pos
				threat_dist = p.distance_to(m.pos)
		var away := (p - threat).normalized() if threat_dist > 0.01 else Vector2.DOWN
		var tangent := Vector2(-away.y, away.x)
		var center_pull := (raid.arena_center - p).normalized() if p.distance_to(raid.arena_center) > raid.arena_radius - 2.5 else Vector2.ZERO
		if threat_dist < 5.0:
			move = (away + tangent * 0.8 + center_pull * 0.9).normalized()
		else:
			move = (tangent + center_pull * 0.6).normalized()
	sim.player.pos = raid._clamp_arena(p + move.limit_length(1.0) * sim.agent_speed(sim.player) * delta)
	if raid.cooldown <= 0.0:
		var aim: Vector2 = raid.boss.pos
		var found_crystal := false
		for c: Dictionary in raid.crystals:
			if c.alive:
				aim = c.pos
				found_crystal = true
				break
		if not found_crystal:
			var best := 5.0
			for m: Dictionary in raid.minions:
				if m.alive and sim.player.pos.distance_to(m.pos) < best:
					best = sim.player.pos.distance_to(m.pos)
					aim = m.pos
		raid.shoot(aim)


## 살 수 있는 존 중 남은 금액이 가장 적은 것(화면의 다음 목표와 같다). 없으면 null.
## 레이드용 존(용병, 무기)은 봇이 사지 않는다.
func cheapest_zone() -> PurchaseZone:
	return sim.next_goal()


func is_done() -> bool:
	return cheapest_zone() == null and sim.missing_boss_part() == ""


func _choose_target() -> Dictionary:
	var stack := sim.player.stack
	if stack.items.is_empty():
		_delivering = false
	elif stack.free_space() < _drop_size():
		_delivering = true

	var player := sim.player
	if player.warmth >= player.max_warmth * WARM_UNTIL:
		_warming = false
	elif player.warmth < player.max_warmth * WARM_BELOW:
		_warming = true
	# 불이 꺼져 가면 녹이기보다 먼저 원목을 넣는다(꺼진 불 앞에서는 녹지 않는다).
	var fuel := _fuel_target()
	if not fuel.is_empty():
		return fuel
	if _warming and warm_up and _any_heat_lit():
		return {"kind": "heat", "pos": _nearest_heat()}

	# 습격 곰이 있으면 먼저 막고, 부서진 시설은 돈이 되면 바로 고친다.
	var raider := _nearest_raider()
	if raider:
		# 작살총이 있으면 방벽 밖 곰은 기지 안쪽 사거리 안에서 쏜다.
		if sim.gun_level > 0 and not sim.is_in_base(raider.pos):
			var inward: Vector2 = (sim.base_rects[""].get_center() - raider.pos).normalized()
			return {"kind": "bear", "pos": raider.pos + inward * 3.5}
		return {"kind": "bear", "pos": raider.pos}
	for structure in sim.structures:
		if structure.is_broken() and sim.can_repair() and sim.money >= structure.repair.remaining():
			return {"kind": "zone", "pos": structure.repair.pos}

	var zone := cheapest_zone()
	# 빙하 코어를 들고 항구가 열려 있으면 배 앞 장착 존으로 가져가 장착한다.
	if sim.can_install_core():
		return {"kind": "portal", "pos": sim.core_install_pos}
	# 보스 처치 부품이 남았고 습격 직후 여유가 있거나 살 존이 더 없으면 빙하 동굴로 간다.
	if sim.needs_boss_kill() and sim.boss_raid.can_start():
		var safe_window := sim.gun_level >= 3 and sim.raid.state == Raid.State.WAITING and sim.raid.time_left > 50.0
		if zone == null or safe_window:
			return {"kind": "portal", "pos": sim.boss_raid.portal_pos}
	if zone and sim.money >= zone.remaining():
		return {"kind": "zone", "pos": zone.pos}
	if _delivering:
		return {"kind": "stall", "pos": _delivery_stall().pos}
	if stack.items.is_empty():
		for stall in sim.stalls:
			if stall.cash > 0:
				return {"kind": "cash", "pos": stall.cash_pos}
	var source := _harvest_target(true)
	if not source.is_empty():
		return source
	if not stack.items.is_empty():
		_delivering = true
		return {"kind": "stall", "pos": _delivery_stall().pos}
	return _harvest_target(false)


## 일하는 판매대가 있는 품목 중 가장 비싼 것의 공급원을 노린다(빙결정 > 곰 > 연어 > 나무).
## available_only면 지금 얻을 수 있는 것 중 가장 가까운 것, 아니면 가장 빨리 다시 나타나는 것.
func _harvest_target(available_only: bool) -> Dictionary:
	var items := ["crystal", "meat", "salmon", "log"].filter(func(i: String) -> bool: return sim.balance.items.has(i))
	items.sort_custom(func(a: String, b: String) -> bool:
		return int(sim.balance.items[a].price) > int(sim.balance.items[b].price))
	for item in items:
		if not _has_open_stall(item):
			continue
		var target := _source_of(item, available_only)
		if not target.is_empty():
			return target
	return {}


func _source_of(item: String, available_only: bool) -> Dictionary:
	if item == "salmon":
		var hole := Vector2.INF
		for i in sim.holes_open:
			var p: Vector2 = sim.fishing_holes[i]
			if sim.is_hole_free(i, sim.player) and sim.player.pos.distance_to(p) < sim.player.pos.distance_to(hole):
				hole = p
		return {} if hole == Vector2.INF else {"kind": "hole", "pos": hole}
	var hunting := item == "meat"
	if hunting and not sim.unlocked.has("habitat"):
		return {}
	var sources: Array = sim.bears if hunting else sim.trees
	var best: RefCounted = null
	var best_score := INF
	for source in sources:
		if not hunting and source.item != item:
			continue
		var ready: bool = source.is_alive() if hunting else sim.is_tree_ready(source)
		if available_only and not ready:
			continue
		if not hunting and source.unlock != "" and not sim.unlocked.has(source.unlock):
			continue  # 아직 안 산 확장 땅의 나무
		var score: float = sim.player.pos.distance_to(source.pos) if available_only else source.respawn_left
		if score < best_score:
			best = source
			best_score = score
	if best == null:
		return {}
	return {"kind": "bear" if hunting else "tree", "pos": best.pos}


func _nearest_raider() -> RaidBear:
	var best: RaidBear = null
	for bear in sim.raid.bears:
		if bear.is_alive() and (best == null or sim.player.pos.distance_to(bear.pos) < sim.player.pos.distance_to(best.pos)):
			best = bear
	return best


func _drop_size() -> int:
	return maxi(int(sim.balance.tree.logs_dropped), int(sim.balance.bear.meat_dropped))


## 들고 있는 아이템을 받는 열린 판매대 중 가장 가까운 것.
func _delivery_stall() -> Stall:
	var best: Stall = null
	for stall in sim.stalls:
		var accepted := sim.player.stack.items.has(stall.item)
		for premium in stall.premium:
			accepted = accepted or sim.player.stack.items.has(premium)
		if sim.is_stall_working(stall) and accepted:
			if best == null or sim.player.pos.distance_to(stall.pos) < sim.player.pos.distance_to(best.pos):
				best = stall
	return best if best else sim.stalls[0]


## 모닥불이 저절로 채워지지 않고 연료가 FUEL_BELOW 밑이면 원목을 넣으러 간다(없으면 먼저 원목을 구한다).
func _fuel_target() -> Dictionary:
	for source in sim.heat_sources:
		if source.fuel_max <= 0.0 or sim.is_fire_auto(source) or source.fuel > source.fuel_max * FUEL_BELOW:
			continue
		if sim.player.stack.items.has("log"):
			return {"kind": "heat", "pos": source.pos}
		if sim.woodpile > 0 and sim.player.stack.free_space() > 0:
			return {"kind": "stall", "pos": sim.woodpile_pos}
		if sim.player.stack.free_space() >= int(sim.balance.tree.logs_dropped):
			var tree := _source_of("log", true)
			if not tree.is_empty():
				return tree
		elif not sim.player.stack.items.is_empty():
			# 등이 차서 원목을 못 구하면 먼저 팔아 자리를 만든다(꺼진 불 앞에서 멈추지 않게).
			return {"kind": "stall", "pos": _delivery_stall().pos}
	return {}


func _any_heat_lit() -> bool:
	for source in sim.heat_sources:
		if sim.is_heat_active(source):
			return true
	return false


func _nearest_heat() -> Vector2:
	var best := Vector2.INF
	for source in sim.heat_sources:
		if sim.is_heat_active(source) and sim.player.pos.distance_to(source.pos) < sim.player.pos.distance_to(best):
			best = source.pos
	return best if best != Vector2.INF else sim.heat_sources[0].pos


func _has_open_stall(item: String) -> bool:
	for stall in sim.stalls:
		if stall.item == item and sim.is_stall_working(stall):
			return true
	return false


## 목표와 봇이 울타리 안팎으로 갈려 있으면 먼저 입구로 간다.
func _route(target: Dictionary) -> Dictionary:
	var pos := sim.player.pos
	for region_name in sim.regions:
		var region: Dictionary = sim.regions[region_name]
		if region.open and sim.unlocked.has(region_name):
			continue  # 산 확장 땅은 울타리가 없다.
		var rect: Rect2 = region.rect
		if rect.has_point(pos) != rect.has_point(target.pos) and pos.distance_to(region.gate) > STOP_DIST.gate:
			return {"kind": "gate", "pos": region.gate}
	return target
