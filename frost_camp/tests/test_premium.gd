extends "res://frost_camp/tests/test_case.gd"
## 플레이어만 얻는 고급 자원: 황금 연어와 보석(빙결정 채광 시 확률 드랍).

const Fixtures := preload("res://frost_camp/tests/fixtures.gd")


func _make_sim(gold_chance: float = 1.0, gem_chance: float = 1.0) -> FrostSim:
	var balance := Fixtures.balance()
	balance.items.salmon = {"price": 9}
	balance.items.crystal = {"price": 30}
	balance.items.gold_salmon = {"price": 60, "sold_at": "salmon"}
	balance.items.gem = {"price": 120, "sold_at": "crystal"}
	balance.premium = {"gold_salmon_chance": gold_chance, "gem_chance": gem_chance}
	var layout := Fixtures.layout()
	layout.stalls.append({"item": "salmon", "pos": [10, 6], "cash_pos": [10, 9], "repair_pos": [7, 6]})
	layout.stalls.append({"item": "crystal", "pos": [10, 12], "cash_pos": [10, 15], "repair_pos": [7, 12]})
	var sim := FrostSim.new(balance, layout)
	sim._apply_effect({"unlock": "fish_stall"})
	sim._apply_effect({"unlock": "expand_1"})
	return sim


func test_player_catches_gold_salmon_but_fisher_never() -> void:
	var sim := _make_sim(1.0)
	sim.player.pos = sim.fishing_holes[0]
	Fixtures.run(sim, 1.05)
	check_eq(sim.player.stack.items.count("gold_salmon"), 1, "플레이어는 황금 연어를 낚는다")
	sim._apply_effect({"hire": "fisher"})
	var fisher := sim.workers[0]
	fisher.pos = sim.fishing_holes[1]
	Fixtures.run(sim, 1.05)
	check_eq(fisher.stack.items.count("gold_salmon"), 0, "낚시꾼은 황금 연어를 못 잡는다")
	check_eq(fisher.stack.items.count("salmon"), 1, "낚시꾼은 보통 연어를 잡는다")


func test_salmon_stall_buys_gold_salmon_at_once() -> void:
	var sim := _make_sim()
	var stall: Stall = sim.stalls[2]
	sim.player.stack.push("gold_salmon")
	sim.player.pos = stall.pos
	Fixtures.run(sim, 0.05)
	check_eq(stall.cash, 60, "줄과 상관없이 바로 사 간다")
	check(not sim.player.stack.items.has("gold_salmon"), "등에서 빠진다")


func test_player_mines_gem_but_miner_never() -> void:
	var sim := _make_sim(0.0, 1.0)
	var rocks: Array[HarvestTree] = []
	for t in sim.trees:
		if t.item == "crystal":
			rocks.append(t)
	var found := []
	sim.premium_found.connect(func(item: String, _pos: Vector2) -> void: found.append(item))
	sim.player.pos = rocks[0].pos + Vector2(1, 0)
	Fixtures.run(sim, 2.2)
	check_eq(sim.player.stack.items.count("gem"), 1, "플레이어가 캐면 보석 하나")
	check_eq(found, ["gem"], "보석 발견 알림")
	sim._apply_effect({"hire": "miner"})
	var miner := sim.workers[0]
	miner.pos = rocks[1].pos + Vector2(1, 0)
	Fixtures.run(sim, 2.2)
	check_eq(miner.stack.items.count("gem"), 0, "광부는 보석을 못 캔다")
	check_eq(miner.stack.items.count("crystal"), 2, "광부는 모든 바위에서 보통 빙결정을 캔다")


func test_crystal_stall_buys_gem_at_once() -> void:
	var sim := _make_sim()
	var stall: Stall = sim.stalls[3]
	sim.player.stack.push("gem")
	sim.player.pos = stall.pos
	Fixtures.run(sim, 0.05)
	check_eq(stall.cash, 120, "빙결정 판매대가 보석을 바로 사 간다")
	check(not sim.player.stack.items.has("gem"), "등에서 빠진다")
