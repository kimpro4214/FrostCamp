extends "res://frost_camp/tests/test_case.gd"
## 이어하기(8차 QA 다음 개발): 저장한 sim을 새 sim에 되살리면 같은 상태가 되고, 이어서 돌려도 같게 흐른다.

const Fixtures := preload("res://frost_camp/tests/fixtures.gd")


func _real_sim() -> FrostSim:
	return FrostSim.new(GameData.load_json(GameData.path("balance")), GameData.load_json(GameData.path("layout")), 3)


## 저장 대상 필드(일꾼·추가 곰·적치장·컨베이어·포탑·모닥불·레이드·눈보라·부분 결제 등)를 고루 채워 짧게 돌린다.
func _played(seconds: float) -> FrostSim:
	var sim := _real_sim()
	sim.money = 1234
	sim.total_earned = 5678
	sim.bears_killed = 7
	for unlock in ["fish_stall", "habitat", "meat_stall", "expand_1", "expand_2"]:
		sim._apply_effect({"unlock": unlock})
	sim._apply_effect({"holes": 2})
	sim._apply_effect({"gun": 2})
	sim._apply_effect({"fire": "campfire"})
	sim._apply_effect({"walls": 1})
	sim._apply_effect({"tower": "tower_1"})
	sim._apply_effect({"bears": 3})
	for role in ["lumberjack", "fisher", "hunter", "miner", "cashier", "merc"]:
		sim._apply_effect({"hire": role})
	sim._apply_effect({"haul": "log"})
	sim._apply_effect({"haul": "log"})
	sim._apply_effect({"haul": "crystal"})
	sim.woodpile = 6
	sim.meat_pile = 4
	sim.extra_piles["salmon"].count = 3
	sim.extra_piles["crystal"].count = 5
	sim.player.stack.push("log")
	sim.player.stack.push("gem")
	sim.find_zone("boots").paid = 15
	sim.structures[0].hp = 18
	sim.boss_raid.wins = 1
	sim.boss_raid.reopen_left = 42.5
	sim.core_carried = true
	if sim.pending_perk_tier > 0:
		sim.choose_perk(str(sim.perk_options(sim.pending_perk_tier)[0].id))
	Fixtures.run_with_workers(sim, seconds, 0.1)
	if not SaveGame.can_save(sim):
		sim.raid.state = Raid.State.WAITING
		sim.raid.bears.clear()
	return sim


## 파일에 쓰고 읽는 것과 같은 변환을 거쳐 새 sim에 되살린다.
func _reloaded(sim: FrostSim) -> FrostSim:
	var data: Dictionary = bytes_to_var(var_to_bytes(SaveGame.capture(sim)))
	var copy := _real_sim()
	SaveGame.restore(copy, data)
	return copy


func test_restore_matches_saved_state() -> void:
	var sim := _played(20.0)
	var copy := _reloaded(sim)
	check(sim.workers.size() > 3, "일꾼을 고용한 판이다")
	check_eq(copy.money, sim.money, "돈")
	check_eq(copy.time, sim.time, "시간")
	check_eq(copy.workers.size(), sim.workers.size(), "일꾼 수")
	check_eq(copy.bears.size(), sim.bears.size(), "사냥 곰 수")
	check_eq(var_to_str(SaveGame.capture(copy)), var_to_str(SaveGame.capture(sim)), "저장 내용 전체가 같다")


func test_restored_game_runs_the_same() -> void:
	var sim := _played(15.0)
	var copy := _reloaded(sim)
	Fixtures.run_with_workers(sim, 20.0, 0.1)
	Fixtures.run_with_workers(copy, 20.0, 0.1)
	check_eq(copy.money, sim.money, "20초 뒤 돈이 같다")
	check_eq(var_to_str(SaveGame.capture(copy)), var_to_str(SaveGame.capture(sim)), "20초 뒤 상태 전체가 같다")


func test_no_save_during_raids_or_after_ending() -> void:
	var sim := _real_sim()
	check(SaveGame.can_save(sim), "평소에는 저장한다")
	sim.raid.state = Raid.State.ATTACKING
	check(not SaveGame.can_save(sim), "습격이 쳐들어온 중에는 저장하지 않는다")
	sim.raid.state = Raid.State.WAITING
	sim.boss_raid.active = true
	check(not SaveGame.can_save(sim), "곰왕 레이드 중에는 저장하지 않는다")
	sim.boss_raid.active = false
	sim.won = true
	check(not SaveGame.can_save(sim), "엔딩 뒤에는 저장하지 않는다")


func test_merc_stuck_outside_walls_comes_back_inside() -> void:
	var sim := _real_sim()
	sim._apply_effect({"hire": "merc"})
	sim.workers[0].pos = Vector2(-70, 40)  # 예전 판: 레이드가 끝난 뒤 방벽 밖에 갇힌 자리
	var copy := _reloaded(sim)
	check(copy.is_in_base(copy.workers[0].pos), "이어하면 방벽 밖 용병이 기지 안에서 시작한다")


func test_perk_pending_blocks_save_and_restore_syncs_discounts() -> void:
	var sim := _real_sim()
	sim._apply_effect({"fire": "campfire"})
	check(not SaveGame.can_save(sim), "특전 선택 대기 중에는 저장하지 않는다")
	sim.choose_perk("merchant_sense")
	check(SaveGame.can_save(sim), "특전 선택 뒤에는 저장한다")
	sim._apply_effect({"fire": "campfire"})
	sim.choose_perk("iron_engineer")
	sim._apply_effect({"fire": "campfire"})
	sim.choose_perk("ship_express")
	sim.damage_structure(0, 999)
	var copy := _reloaded(sim)
	check_eq(copy.perks, ["merchant_sense", "iron_engineer", "ship_express"], "선택한 특전이 복원된다")
	check_eq(copy.find_zone("ship_hull").cost(), sim.find_zone("ship_hull").cost(), "쇄빙선 부품 할인 가격이 복원된다")
	check_eq(copy.structures[0].repair.cost(), sim.structures[0].repair.cost(), "수리비 할인이 복원된다")
