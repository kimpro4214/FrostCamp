extends "res://frost_camp/tests/test_case.gd"
## 모닥불 단계별 3택 1 캠프 특전 카드 규칙 테스트.

const Fixtures := preload("res://frost_camp/tests/fixtures.gd")


func _make_sim() -> FrostSim:
	var balance := Fixtures.balance()
	balance.cold.sources.campfire.radius = [3.0, 5.0, 7.0, 9.0]
	balance.zones.fire.costs = [10, 10, 10]
	balance.zones.merc = {"costs": [100], "effect": {"hire": "merc"}, "optional": true}
	balance.workers.merc = {"speed": 3.5, "hp": 8}
	balance.mercs = {"damage": 2, "interval": 1.0, "range": 9.0, "speed": 3.5, "keep_distance": 5.0}
	balance.gun = {"interval": 0.5, "range": [6.0], "damage": [4]}
	balance.premium = {"gold_salmon_chance": 0.1, "gem_chance": 0.1}
	balance.items.gold_salmon = {"price": 50, "sold_at": "log"}
	balance.perks = {
		"1": [
			{"id": "merchant_sense", "sell_price_mult": 1.15},
			{"id": "nimble_hands", "player_speed_mult": 1.2, "player_capacity_add": 6},
			{"id": "worker_cheer", "worker_speed_mult": 1.25, "worker_capacity_add": 3},
		],
		"2": [
			{"id": "golden_touch", "premium_chance_mult": 2.0, "premium_price_mult": 1.25},
			{"id": "hunter_blood", "player_damage_mult": 1.25, "bear_respawn_mult": 0.65},
			{"id": "iron_engineer", "tower_damage_mult": 1.5, "repair_cost_mult": 0.5, "structure_hp_mult": 1.4},
		],
		"3": [
			{"id": "ship_express", "ship_cost_mult": 0.88, "conveyor_speed_mult": 1.4},
			{"id": "elite_mercs", "merc_damage_mult": 1.5, "merc_hp_mult": 1.5, "merc_cost_mult": 0.75},
			{"id": "flame_blessing", "cold_drain_mult": 0.5, "player_hp_mult": 1.5, "raider_bounty_mult": 2.0},
		],
	}
	var layout := Fixtures.layout()
	layout.zones.merc = [-12, 8]
	return FrostSim.new(balance, layout)


func test_fire_upgrade_offers_three_perks_and_picks_once() -> void:
	var sim := _make_sim()
	var offered := []
	var chosen := []
	sim.perk_offered.connect(func(tier: int, opts: Array) -> void: offered.append([tier, opts.size()]))
	sim.perk_chosen.connect(func(id: String) -> void: chosen.append(id))
	sim._apply_effect({"fire": "campfire"})
	check_eq(sim.pending_perk_tier, 1, "1단계 업그레이드 시 선택 대기")
	check_eq(offered, [[1, 3]], "3종 특전 제시")
	check(not sim.choose_perk("unknown"), "목록에 없는 특전은 거절")
	check(sim.choose_perk("merchant_sense"), "목록의 특전 선택")
	check_eq(sim.pending_perk_tier, 0, "선택 후 대기 해제")
	check_eq(sim.perks, ["merchant_sense"], "특전 기록")
	check_eq(chosen, ["merchant_sense"], "선택 신호 발생")
	check(not sim.choose_perk("nimble_hands"), "같은 단계에서 중복 선택 불가")


func test_tier1_perks_apply_sell_speed_and_worker_bonuses() -> void:
	# 1) 장사의 감각: 판매대 가격 +15%
	var sim := _make_sim()
	sim._apply_effect({"fire": "campfire"})
	sim.choose_perk("merchant_sense")
	sim.stalls[0].stock = 1
	sim.stalls[0].queue = 1
	Fixtures.run(sim, 0.6)
	check_eq(sim.stalls[0].cash, 6, "원목 $5 × 1.15 = $6 반올림")

	# 2) 빠른 손놀림: 플레이어 속도 +20%, 배낭 +6칸
	var sim2 := _make_sim()
	var base_speed := sim2.agent_speed(sim2.player)
	var base_cap := sim2.player.stack.capacity
	sim2._apply_effect({"fire": "campfire"})
	sim2.choose_perk("nimble_hands")
	check(is_equal_approx(sim2.agent_speed(sim2.player), base_speed * 1.2), "이동 속도 +20%")
	check_eq(sim2.player.stack.capacity, base_cap + 6, "배낭 +6칸")

	# 3) 일꾼 격려: 일꾼 속도 +25%, 기존·신규 일꾼 적재 +3칸
	var sim3 := _make_sim()
	sim3._apply_effect({"hire": "lumberjack"})
	sim3._apply_effect({"fire": "campfire"})
	sim3.choose_perk("worker_cheer")
	sim3._apply_effect({"hire": "lumberjack"})
	check(is_equal_approx(sim3.agent_speed(sim3.workers[0]), 4.0 * 1.25), "일꾼 속도 +25%")
	check_eq(sim3.workers[0].stack.capacity, 7, "기존 일꾼 적재 +3")
	check_eq(sim3.workers[1].stack.capacity, 7, "신규 일꾼 적재 +3")


func test_tier2_perks_apply_combat_and_engineer_bonuses() -> void:
	# 사냥꾼의 피: 작살총 피해 +25%, 서식지 곰 리스폰 35% 단축
	var sim := _make_sim()
	sim._apply_effect({"fire": "campfire"})
	sim.choose_perk("merchant_sense")
	sim._apply_effect({"fire": "campfire"})
	sim.choose_perk("hunter_blood")
	sim.gun_level = 1
	sim.gun_timer = 0.5
	var raider := RaidBear.new(sim.player.pos + Vector2(2, 0), 20, 0.0)
	sim.raid.state = Raid.State.ATTACKING
	sim.raid.bears.append(raider)
	sim.tick(0.05)
	check_eq(raider.hp, 15, "작살총 피해 4 × 1.25 = 5")
	sim.bears[0].respawn_left = 10.0
	Fixtures.run(sim, 6.6)
	check(sim.bears[0].is_alive(), "리스폰 시간 35% 단축(6.5초 만에 부활)")

	# 철벽 공학자: 포탑 피해 +50%, 수리비 50% 할인, 시설 체력 +40%
	var sim2 := _make_sim()
	var old_hp := sim2.structures[0].max_hp
	sim2.damage_structure(0, 999)
	var old_rep := sim2.structures[0].repair.cost()
	sim2._apply_effect({"fire": "campfire"})
	sim2.choose_perk("merchant_sense")
	sim2._apply_effect({"fire": "campfire"})
	sim2.choose_perk("iron_engineer")
	check_eq(sim2.structures[0].max_hp, roundi(old_hp * 1.4), "시설 최대 체력 +40%")
	check_eq(sim2.structures[0].repair.cost(), roundi(old_rep * 0.5), "수리비 50% 할인")
	sim2._apply_effect({"tower": "tower_1"})
	var r2 := RaidBear.new(Vector2(0, 12), 10, 0.0)
	sim2.raid.state = Raid.State.ATTACKING
	sim2.raid.bears.append(r2)
	sim2.tick(0.05)
	check_eq(r2.hp, 7, "포탑 피해 2 × 1.5 = 3")


func test_tier3_perks_apply_ship_mercs_and_flame_bonuses() -> void:
	# 쇄빙선 특급 조달: 선박 부품 12% 할인
	var sim := _make_sim()
	sim.find_zone("ship_hull").costs = [1000]
	for t in 3:
		sim._apply_effect({"fire": "campfire"})
		sim.choose_perk(str(sim.perk_options(t + 1)[0].id))
	check_eq(sim.find_zone("ship_hull").cost(), 880, "쇄빙선 부품 12% 할인")

	# 최정예 용병단: 용병 공격력·체력 +50%, 고용비 25% 할인
	var sim2 := _make_sim()
	sim2._apply_effect({"hire": "merc"})
	for t in 3:
		sim2._apply_effect({"fire": "campfire"})
		sim2.choose_perk(str(sim2.perk_options(t + 1)[1].id))
	check_eq(sim2.find_zone("merc").cost(), 75, "용병 고용비 25% 할인")
	check(is_equal_approx(sim2.workers[0].max_hp, 12.0), "기존 용병 체력 +50%")
	var r := RaidBear.new(sim2.workers[0].pos + Vector2(2, 0), 10, 0.0)
	sim2.raid.state = Raid.State.ATTACKING
	sim2.raid.bears.append(r)
	sim2.workers[0].attack_timer = 1.0
	sim2.tick(0.05)
	check_eq(r.hp, 7, "용병 피해 2 × 1.5 = 3")

	# 불꽃의 가호: 추위 50% 완화, 플레이어 체력 +50%, 습격 현상금 2배
	var sim3 := _make_sim()
	for t in 3:
		sim3._apply_effect({"fire": "campfire"})
		sim3.choose_perk(str(sim3.perk_options(t + 1)[2].id))
	check(is_equal_approx(sim3.player.max_hp, 15.0), "플레이어 체력 +50%")
	sim3.player.pos = Vector2(50, 50)
	var before_w := sim3.player.warmth
	Fixtures.run(sim3, 2.0)
	check(is_equal_approx(before_w - sim3.player.warmth, 1.0), "추위 감소 50% 완화(2초에 1)")
	sim3._reward_raider_kill(null)
	check_eq(sim3.money, 20, "습격 현상금 2배(10 -> 20)")
