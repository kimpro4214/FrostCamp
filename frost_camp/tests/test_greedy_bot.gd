extends "res://frost_camp/tests/test_case.gd"

const Fixtures := preload("res://frost_camp/tests/fixtures.gd")


func test_bot_earns_and_buys_first_zone() -> void:
	var sim := FrostSim.new(Fixtures.balance(), Fixtures.layout())
	var bot := GreedyBot.new(sim)
	while bot.time < 120.0 and bot.purchases.is_empty():
		bot.step(0.05)
	check(not bot.purchases.is_empty(), "2분 안에 첫 존을 산다")
	check(sim.stalls[0].served > 0, "원목을 팔아서 번 돈으로 산다")


func test_bot_hunts_after_meat_stall_opens() -> void:
	var sim := FrostSim.new(Fixtures.balance(), Fixtures.layout())
	sim.unlocked["habitat"] = true
	sim.unlocked["meat_stall"] = true
	var bot := GreedyBot.new(sim)
	while bot.time < 90.0 and sim.stalls[1].served == 0:
		bot.step(0.05)
	check(sim.bears_killed > 0, "고기 판매대가 열리면 곰을 사냥한다")
	check(sim.stalls[1].served > 0, "잡은 고기를 판다")


func test_bot_defeats_boss_for_ship_core() -> void:
	var balance := Fixtures.balance()
	balance.boss = {
		"portal_delay": 1.0, "hp": 30, "hp_growth": 0.5, "radius": 1.5, "speed": 1.0,
		"contact_radius": 2.0, "contact_interval": 1.0, "contact_damage": 1,
		"slam_interval": 5.0, "slam_count": 1, "slam_radius": 2.0, "slam_warning": 1.0, "slam_damage": 3,
		"summon_interval": 20.0, "summon_count": 1, "minion_hp": 4, "minion_speed": 2.0, "minion_damage": 1,
		"reward": 100, "reward_growth": 0.5, "gems": 1, "ship_part": "ship_core",
	}
	balance.weapons = {"harpoon": {"cooldown": 0.35, "damage": [3, 4, 6], "range": 12.0}}
	balance.gun = {"interval": 0.8, "range": [5.5, 7.0, 8.5], "damage": [2, 3, 5]}
	balance.items.gem = {"price": 120}
	balance.ending.ship_parts = ["ship_hull", "ship_mast", "ship_core"]
	var layout := Fixtures.layout()
	layout.raid_arena = {"portal": [-15, 5], "center": [-60, 40], "radius": 10, "player_start": [-60, 46], "boss_start": [-60, 34]}
	layout.core_install = [25, 0]
	balance.boss.core_install_delay = 0.5
	balance.boss.core_install_radius = 1.6
	var sim := FrostSim.new(balance, layout)
	for zone in sim.zones:
		zone.level = zone.costs.size()
	sim.unlocked["ship_hull"] = true
	sim.unlocked["ship_mast"] = true
	sim.gun_level = 3
	var bot := GreedyBot.new(sim)
	while bot.time < 60.0 and not sim.won:
		bot.step(0.05)
	check(sim.unlocked.has("ship_core"), "봇이 곰왕을 잡고 빙하 코어를 배에 장착한다")
	check(not sim.core_carried, "장착 뒤에는 보유 상태가 풀린다")
	check(sim.won, "빙하 코어를 배에 장착해 엔딩에 도달한다")
