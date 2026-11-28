extends "res://frost_camp/tests/test_case.gd"
## 보스 레이드(6차 QA 4, 6, 7번): 입구로 출발, 클릭 사격, 내려찍기, 용병, 보상.

const Fixtures := preload("res://frost_camp/tests/fixtures.gd")
const PORTAL := Vector2(-15, 5)


func _make_sim() -> FrostSim:
	var balance := Fixtures.balance()
	balance.boss = {
		"portal_delay": 1.0, "hp": 30, "hp_growth": 0.5, "radius": 1.5, "speed": 0.0,
		"contact_radius": 2.0, "contact_interval": 1.0, "contact_damage": 2,
		"slam_interval": 100.0, "slam_count": 1, "slam_radius": 2.0, "slam_warning": 1.0, "slam_damage": 4,
		"summon_interval": 100.0, "summon_count": 1, "minion_hp": 4, "minion_speed": 0.0, "minion_damage": 1,
		"reward": 100, "reward_growth": 0.5, "gems": 2,
	}
	balance.weapons = {
		"harpoon": {"cooldown": 0.5, "damage": [3, 5], "range": 12.0},
		"spread": {"cooldown": 0.5, "damage": 2, "shots": 3, "angle": 0.3, "range": 9.0},
		"cannon": {"cooldown": 1.0, "damage": 10, "range": 14.0, "splash": 2.5},
	}
	balance.mercs = {"damage": 2, "interval": 0.5, "range": 9.0, "speed": 3.0, "keep_distance": 4.0}
	balance.workers.merc = {"speed": 3.0, "hp": 6}
	balance.zones.merc = {"costs": [10, 10], "effect": {"hire": "merc"}, "optional": true}
	balance.zones.weapon_spread = {"costs": [10], "effect": {"unlock": "weapon_spread"}, "optional": true}
	balance.items.gem = {"price": 120}
	balance.gun = {"interval": 0.8, "range": [5.5, 7.0], "damage": [2, 3]}
	var layout := Fixtures.layout()
	layout.raid_arena = {"portal": [PORTAL.x, PORTAL.y], "center": [-60, 40], "radius": 10, "player_start": [-60, 46], "boss_start": [-60, 34]}
	layout.zones.merc = [-12, 8]
	layout.zones.weapon_spread = [-18, 8]
	return FrostSim.new(balance, layout)


func _start(sim: FrostSim) -> void:
	sim._apply_effect({"gun": 1})
	sim.player.pos = PORTAL
	Fixtures.run(sim, 1.1)


func test_portal_needs_gun_and_starts_raid() -> void:
	var sim := _make_sim()
	sim.player.pos = PORTAL
	Fixtures.run(sim, 1.5)
	check(not sim.boss_raid.active, "작살총이 없으면 출발하지 않는다")
	_start(sim)
	check(sim.boss_raid.active, "입구에 서 있으면 출발한다")
	check_eq(sim.player.pos, Vector2(-60, 46), "플레이어가 레이드 영역으로 옮겨진다")
	check_eq(sim.boss_raid.boss.hp, 30, "곰왕 체력")


func test_click_shot_hits_boss_with_cooldown() -> void:
	var sim := _make_sim()
	_start(sim)
	var raid := sim.boss_raid
	check(raid.shoot(raid.boss.pos), "쏜다")
	check_eq(raid.boss.hp, 27, "작살총 1단계 피해 3")
	check(not raid.shoot(raid.boss.pos), "쿨다운 중에는 못 쏜다")
	Fixtures.run(sim, 0.55)
	raid.shoot(sim.player.pos + Vector2(10, 0))
	check_eq(raid.boss.hp, 27, "빗나가면 피해가 없다")


func test_spread_needs_purchase() -> void:
	var sim := _make_sim()
	_start(sim)
	var raid := sim.boss_raid
	raid.select_weapon("spread")
	check_eq(raid.weapon, "harpoon", "사지 않은 무기는 고를 수 없다")
	sim.find_zone("weapon_spread").level = 1
	raid.select_weapon("spread")
	check_eq(raid.weapon, "spread", "산 무기는 고른다")


func test_slam_hurts_only_after_warning() -> void:
	var sim := _make_sim()
	_start(sim)
	var raid := sim.boss_raid
	raid.boss.pos = Vector2(-60, 30)
	raid._warn_slams()
	Fixtures.run(sim, 0.5)
	check_eq(sim.player.hp, sim.player.max_hp, "경고 중에는 다치지 않는다")
	Fixtures.run(sim, 0.6)
	check_eq(sim.player.hp, sim.player.max_hp - 4, "경고가 끝나면 원 안의 사람이 다친다")


func test_win_gives_reward_and_grows_boss() -> void:
	var sim := _make_sim()
	_start(sim)
	var raid := sim.boss_raid
	raid.boss.hp = 1
	raid.shoot(raid.boss.pos)
	Fixtures.run(sim, 0.05)
	check(not raid.active, "곰왕을 쓰러뜨리면 끝난다")
	check_eq(sim.money, 100, "보상 돈")
	check_eq(sim.player.stack.items.count("gem"), 2, "보석 2개")
	check(sim.player.pos.distance_to(PORTAL) < 3.0, "입구 옆으로 돌아온다")
	_start(sim)
	check_eq(raid.boss.max_hp, 45, "이길 때마다 강해진다")


func test_lose_when_player_falls() -> void:
	var sim := _make_sim()
	_start(sim)
	sim.player.hp = 0.0
	Fixtures.run(sim, 0.05)
	check(not sim.boss_raid.active, "플레이어가 쓰러지면 끝난다")
	check_eq(sim.money, 0, "빈손")


func test_merc_follows_and_dies() -> void:
	var sim := _make_sim()
	sim._apply_effect({"hire": "merc"})
	sim.workers[0].zone_id = "merc"
	sim.find_zone("merc").level = 1
	_start(sim)
	var merc := sim.workers[0]
	check(merc.pos.distance_to(Vector2(-60, 46)) < 3.0, "용병도 함께 옮겨진다")
	Fixtures.run(sim, 3.0)
	check(sim.boss_raid.boss.hp < 30, "용병이 곰왕을 쏜다")
	sim.boss_raid._hurt_merc(0, 99.0)
	check(merc.dead, "용병도 쓰러진다")
	check_eq(sim.find_zone("merc").level, 0, "용병 존 단계가 내려간다")


## 기지 용병은 입구 북쪽 한 줄에 서고, 습격 중에는 곰 쪽으로 나간다(7차 QA 4, 5번).
func test_merc_posts_and_sortie() -> void:
	var sim := _make_sim()
	for k in 3:
		sim._apply_effect({"hire": "merc"})
	for w in sim.workers:
		var post: Vector2 = WorkerBrain.choose(sim, w).pos
		check(post.y < PORTAL.y, "용병 대기 자리는 입구 북쪽(기지 안쪽)이다 (%s)" % post)
	var bear := RaidBear.new(Vector2(-15, -10), 100, 0.0)
	sim.raid.state = Raid.State.ATTACKING
	sim.raid.bears.append(bear)
	var goal: Vector2 = WorkerBrain.choose(sim, sim.workers[0]).pos
	check(absf(goal.distance_to(bear.pos) - WorkerBrain.MERC_KEEP) < 0.01, "습격 중에는 곰에게서 MERC_KEEP 거리 자리로 나간다")


## 레이드가 끝나면 reopen_delay초 동안 입구가 닫힌다(8차 QA 1번).
func test_portal_reopens_after_delay() -> void:
	var sim := _make_sim()
	sim.balance.boss.reopen_delay = 5.0
	_start(sim)
	sim.boss_raid._finish(false)
	check(not sim.boss_raid.can_start(), "끝난 직후에는 다시 갈 수 없다")
	sim.player.pos = PORTAL
	Fixtures.run(sim, 3.0)
	check(not sim.boss_raid.active, "기다리는 동안 입구에 서 있어도 출발하지 않는다")
	Fixtures.run(sim, 2.1)
	check(sim.boss_raid.can_start(), "기다린 뒤에는 다시 갈 수 있다")


## 레이드 중에도 기지 습격 시계가 돌고 곰이 시설을 친다. 플레이어를 쫓지는 않는다(8차 QA 2번).
func test_base_raid_continues_during_boss_raid() -> void:
	var sim := _make_sim()
	sim._apply_effect({"unlock": "habitat"})
	_start(sim)
	check(sim.boss_raid.active, "레이드 중")
	sim.raid.time_left = 0.1
	Fixtures.run(sim, 0.2)
	check_eq(sim.raid.state, Raid.State.WARNING, "레이드 중에도 습격 경고가 온다")
	Fixtures.run(sim, float(sim.balance.raid.warning) + 0.1)
	check_eq(sim.raid.state, Raid.State.ATTACKING, "레이드 중에도 곰이 쳐들어온다")
	var bear := sim.raid.bears[0]
	var start := bear.pos
	Fixtures.run(sim, 1.0)
	check(bear.pos.distance_to(start) > 0.5, "곰이 기지 쪽으로 움직인다")
	check(bear.pos.distance_to(sim.player.pos) > 20.0, "레이드에 간 플레이어를 쫓지 않는다")


func test_boss_win_unlocks_ship_part_and_completes_ending() -> void:
	var sim := _make_sim()
	sim.balance.boss.ship_part = "ship_core"
	sim.balance.ending.ship_parts = ["ship_hull", "ship_mast", "ship_core"]
	var got: Array[String] = []
	sim.part_unlocked.connect(func(p: String) -> void: got.append(p))
	sim._apply_effect({"unlock": "ship_hull"})
	sim._apply_effect({"unlock": "ship_mast"})
	check(not sim.won, "보스 부품이 없으면 아직 엔딩이 아니다")
	check_eq(sim.missing_boss_part(), "ship_core", "남은 보스 부품을 알려 준다")
	_start(sim)
	sim.boss_raid.boss.hp = 1
	sim.boss_raid.shoot(sim.boss_raid.boss.pos)
	Fixtures.run(sim, 0.05)
	check(sim.unlocked.has("ship_core"), "곰왕을 잡으면 빙하 코어를 얻는다")
	check_eq(sim.missing_boss_part(), "", "얻은 뒤에는 남은 보스 부품이 없다")
	check_eq(got, ["ship_core"], "부품 해금 신호가 한 번 나온다")
	check(sim.won, "보스 부품까지 모으면 엔딩")


func test_boss_ship_part_unlocks_once_before_ending() -> void:
	var sim := _make_sim()
	sim.balance.boss.ship_part = "ship_core"
	sim.balance.ending.ship_parts = ["ship_hull", "ship_mast", "ship_core"]
	var got: Array[String] = []
	sim.part_unlocked.connect(func(p: String) -> void: got.append(p))
	_start(sim)
	sim.boss_raid.boss.hp = 1
	sim.boss_raid.shoot(sim.boss_raid.boss.pos)
	Fixtures.run(sim, 0.05)
	check(not sim.won, "다른 부품이 남았으면 끝나지 않는다")
	check_eq(got, ["ship_core"], "첫 처치에 부품 획득")
	_start(sim)
	sim.boss_raid.boss.hp = 1
	sim.boss_raid.shoot(sim.boss_raid.boss.pos)
	Fixtures.run(sim, 0.05)
	check_eq(got, ["ship_core"], "두 번째 처치에는 중복 획득하지 않는다")


func test_boss_win_carries_core_then_installs_at_ship_for_ending() -> void:
	var sim := _make_sim()
	sim.balance.boss.ship_part = "ship_core"
	sim.balance.boss.core_install_delay = 1.0
	sim.balance.boss.core_install_radius = 1.6
	sim.balance.ending.ship_parts = ["ship_hull", "ship_mast", "ship_core"]
	sim.core_install_pos = Vector2(25, 0)
	sim._apply_effect({"unlock": "ship_hull"})
	sim._apply_effect({"unlock": "ship_mast"})
	_start(sim)
	sim.boss_raid.boss.hp = 1
	sim.boss_raid.shoot(sim.boss_raid.boss.pos)
	Fixtures.run(sim, 0.05)
	check(sim.core_carried, "곰왕을 잡으면 먼저 빙하 코어를 보유 상태가 된다")
	check(not sim.won, "배에 가져가기 전에는 엔딩이 나오지 않는다")
	check(not sim.unlocked.has("ship_core"), "아직 배에 장착 전이다")
	sim.player.pos = Vector2(25, 0)
	Fixtures.run(sim, 0.5)
	check(not sim.won, "장착 시간 전에는 아직 끝나지 않는다")
	Fixtures.run(sim, 0.6)
	check(not sim.core_carried, "장착이 끝나면 보유 상태가 풀린다")
	check(sim.unlocked.has("ship_core"), "배에 빙하 코어가 장착된다")
	check(sim.won, "6번째 부품 장착과 함께 엔딩")


func test_boss_charge_pillar_stagger_and_double_damage() -> void:
	var sim := _make_sim()
	sim.balance.boss.merge({
		"hp": 200, "pattern_interval": 3.0, "charge_warn": 0.2, "charge_speed": 15.0,
		"charge_dist": 14.0, "charge_width": 2.4, "charge_damage": 4.0,
		"stagger_time": 3.0, "stagger_mult": 2.0,
		"pillar_count": 4, "pillar_ring_radius": 6.0, "pillar_radius": 1.0, "pillar_respawn": 15.0,
	}, true)
	_start(sim)
	var raid := sim.boss_raid
	check_eq(raid.pillars.size(), 4, "아레나에 얼음 기둥 4개가 선다")
	# 플레이어를 0번 기둥 뒤쪽에 세워 돌진을 기둥으로 유도한다.
	var pillar_pos: Vector2 = raid.pillars[0].pos
	raid.boss.pos = raid.arena_center
	sim.player.pos = raid._clamp_arena(pillar_pos + (pillar_pos - raid.arena_center).normalized() * 3.0)
	raid._start_charge_warn(1)
	Fixtures.run(sim, 0.25)
	check_eq(raid.boss.state, "charge", "돌진 시작")
	Fixtures.run(sim, 0.8)
	check(not raid.pillars[0].alive, "돌진이 기둥에 부딪혀 기둥이 부서진다")
	check_eq(raid.boss.state, "staggered", "곰왕이 그로기 상태가 된다")
	var hp_before: int = raid.boss.hp
	raid.cooldown = 0.0
	raid.shoot(raid.boss.pos)
	check_eq(hp_before - raid.boss.hp, 6, "그로기 중에는 피해 2배(3 -> 6)")


func test_boss_phase2_shield_cannon_and_healing_crystals() -> void:
	var sim := _make_sim()
	sim.balance.boss.merge({
		"hp": 200, "pattern_interval": 100.0, "phase2_ratio": 0.5,
		"shield_hp": 60, "shield_normal_mult": 0.5, "shield_cannon_mult": 3.0, "shield_break_stagger": 1.5,
		"crystal_count": 2, "crystal_hp": 10, "crystal_heal_per_sec": 5.0,
	}, true)
	sim.balance.zones.weapon_cannon = {"costs": [10], "effect": {"unlock": "weapon_cannon"}, "optional": true}
	sim.zones.append(PurchaseZone.new("weapon_cannon", Vector2(-19, 2), sim.balance.zones.weapon_cannon))
	sim.find_zone("weapon_cannon").level = 1
	_start(sim)
	var raid := sim.boss_raid
	raid.boss.hp = 90
	Fixtures.run(sim, 0.1)
	check_eq(raid.boss.phase, 2, "HP 50% 이하에서 2페이즈 진입")
	check_eq(raid.boss.shield, 60, "2페이즈 얼음 방어막 생성")
	check_eq(raid.crystals.size(), 2, "재생 수정 2개 생성")
	# 수정이 보스 체력을 회복시키는지 확인
	var hp_mid: int = raid.boss.hp
	Fixtures.run(sim, 0.5)
	check(raid.boss.hp > hp_mid, "재생 수정이 살아 있으면 보스 체력이 회복된다")
	# 얼음 대포로 방어막 3배 피해(10 * 3 = 30, 2발에 파괴)
	raid.select_weapon("cannon")
	raid.cooldown = 0.0
	raid.shoot(raid.boss.pos)
	check_eq(raid.boss.shield, 30, "얼음 대포는 방어막에 3배 피해")
	raid.cooldown = 0.0
	raid.shoot(raid.boss.pos)
	check_eq(raid.boss.shield, 0, "방어막 파괴")
	check_eq(raid.boss.state, "staggered", "방어막 파괴 시 경직")


func test_boss_patterns_damage_and_kill_mercs() -> void:
	var sim := _make_sim()
	sim.balance.boss.merge({
		"hp": 200, "pattern_interval": 100.0,
		"shockwave_warn": 0.2, "shockwave_inner": 2.5, "shockwave_outer": 6.5, "shockwave_damage": 3.0,
		"charge_warn": 0.2, "charge_speed": 15.0, "charge_dist": 12.0, "charge_width": 2.4, "charge_damage": 4.0,
	}, true)
	sim._apply_effect({"hire": "merc"})
	sim.workers[0].zone_id = "merc"
	sim.find_zone("merc").level = 1
	_start(sim)
	var raid := sim.boss_raid
	var merc := sim.workers[0]
	# 용병을 충격파 링 안쪽(거리 4.5m)에 두고 충격파 발동
	merc.pos = raid.boss.pos + Vector2(4.5, 0.0)
	raid._start_shockwave_warn()
	Fixtures.run(sim, 0.3)
	check(merc.hp < merc.max_hp, "빙결 충격파에 용병이 피해를 입는다")
	# 두 번째 충격파로 용병 사망
	merc.pos = raid.boss.pos + Vector2(4.5, 0.0)
	raid._start_shockwave_warn()
	Fixtures.run(sim, 0.3)
	check(merc.dead, "보스 패턴을 맞고 용병이 쓰러진다")
	check_eq(sim.find_zone("merc").level, 0, "쓰러진 용병 존 단계가 내려간다")
