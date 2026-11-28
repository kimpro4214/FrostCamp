extends Node3D
## 메인 씬. sim을 만들고, layout 데이터대로 도형을 배치하고, 매 물리 프레임 sim을 돌린다.
## 일꾼이 쓸 길찾기 메시는 배치가 끝난 뒤 굽는다.

const TreeScene := preload("res://frost_camp/scenes/tree.tscn")
const StallScene := preload("res://frost_camp/scenes/stall.tscn")
const ZoneScene := preload("res://frost_camp/scenes/zone.tscn")
const BearScene := preload("res://frost_camp/scenes/bear.tscn")
const RegionScene := preload("res://frost_camp/scenes/region.tscn")
const WorkerScene := preload("res://frost_camp/scenes/worker.tscn")
const HeatScene := preload("res://frost_camp/scenes/heat.tscn")
const StructureView := preload("res://frost_camp/scenes/structure_view.gd")
const ItemModel := preload("res://frost_camp/scenes/item_model.gd")
const TowerView := preload("res://frost_camp/scenes/tower_view.gd")
const WoodpileScene := preload("res://frost_camp/scenes/woodpile.tscn")
const WallView := preload("res://frost_camp/scenes/wall_view.gd")
const FishingView := preload("res://frost_camp/scenes/fishing_view.gd")
const GunView := preload("res://frost_camp/scenes/gun_view.gd")
const Title := preload("res://frost_camp/ui/title.gd")
const Graphics := preload("res://frost_camp/scenes/graphics.gd")
const SnowCap := preload("res://frost_camp/scenes/snow_cap.gd")
const Tutorial := preload("res://frost_camp/ui/tutorial.gd")
const PauseMenu := preload("res://frost_camp/ui/pause_menu.gd")
const Music := preload("res://frost_camp/scenes/music.gd")
const PartCutscene := preload("res://frost_camp/scenes/part_cutscene.gd")
const RaidView := preload("res://frost_camp/scenes/raid_view.gd")
const Ending := preload("res://frost_camp/scenes/ending.gd")
const ConveyorView := preload("res://frost_camp/scenes/conveyor_view.gd")
const PenguinView := preload("res://frost_camp/scenes/penguin_view.gd")
const PerkPicker := preload("res://frost_camp/ui/perk_picker.gd")
## 습격 방향 화살표가 플레이어에서 떨어진 거리, 이보다 가까운 곰은 가리키지 않는다
const ARROW_RADIUS := 2.4
const ARROW_HIDE_DIST := 8.0
## 다음 목표 존에 이만큼 가까워지면 금색 화살표를 숨긴다
const GOAL_HIDE_DIST := 4.0
const RAID_ARROW_COLOR := Color(1.0, 0.3, 0.25)
const GOAL_ARROW_COLOR := Color(1.0, 0.84, 0.3)
const Juice := preload("res://frost_camp/scenes/juice.gd")
const Sfx := preload("res://frost_camp/scenes/sfx.gd")
const MAX_FLYING_COINS := 10
const LOW_FLYING_COINS := 3
const SNOW_OFFSET := Vector3(0.0, 8.0, 2.0)
## 눈보라 화면: 안개 짙기(평소 → 눈보라), 하얀 막 투명도, 눈 속도, 바뀌는 데 걸리는 초
const FOG_CALM := 0.0018
const FOG_STORM := 0.012
const STORM_VEIL := 0.22
const STORM_SNOW_SPEED := 2.5
const STORM_FADE := 2.0
const DECOR_DIR := "res://frost_camp/assets/models/"
## 걸을 때 발소리 간격(초)
const STEP_INTERVAL := 0.3
## 나무에 눈이 쌓이는 면의 기울기 기준(세계 법선 y)
const TREE_SNOW_FROM := 0.38

## 일시정지 메뉴에서 고르는 게임 배속(1, 2, 4). 씬을 다시 불러와도 유지한다.
const SPEEDS := [1.0, 2.0, 4.0]
static var speed := 1.0

var sim: FrostSim
var _hit_stop_id := 0
var _sfx: Node
var _last_money := 0
var _last_stack := 0
var _step_timer := 0.0
var _raid_arrows: Array[Node3D] = []
var _goal_arrow: Node3D
## 0(맑음)~1(눈보라). 화면 효과가 천천히 따라간다.
var _storm := 0.0
var _storm_veil: ColorRect

## 시작 화면의 "이어하기"가 켜고 씬을 다시 불러온다. 다시 불러온 _ready가 저장을 되살리고 끈다.
static var _continue_next := false
## 30초마다 자동 저장한다(일시정지 메뉴를 열 때, 창을 떠날 때도).
const AUTOSAVE_EVERY := 30.0

## true면 시작 화면 없이 바로 시작한다(화면 확인용 스크립트가 쓴다).
var skip_title := false
## 시작 화면에서 "시작하기"를 누르기 전에는 시간이 흐르지 않는다.
var started := false
## 구매 존 id → 화면에 보일 이름(text.json)
var _zone_names := {}
var _perk_texts := {}
var _pause: CanvasLayer
var _graphics: Node
## 이번 판이 저장에서 되살린 판이면 true(시작 화면과 규칙 슬라이드를 건너뛴다)
var _resuming := false
var _save_timer := 0.0

@onready var _player: CharacterBody3D = $Player
@onready var _camera: Camera3D = $Camera3D
@onready var _hud: CanvasLayer = $HUD
@onready var _coin_template: Node3D = ItemModel.make("coin", Vector3(0.28, 0.08, 0.28))


func _ready() -> void:
	sim = FrostSim.new(GameData.load_json(GameData.path("balance")), GameData.load_json(GameData.path("layout")))
	# 이어하기: 화면을 만들기 전에 sim을 되살린다. 화면은 되살린 상태를 보고 만들어진다.
	if _continue_next:
		_continue_next = false
		var data := SaveGame.read()
		if not data.is_empty():
			SaveGame.restore(sim, data)
			_resuming = true
	# 그래픽 단계를 먼저 읽어, 화면들이 처음부터 그 단계의 모델로 만들어지게 한다.
	_graphics = Graphics.new()
	add_child(_graphics)
	_graphics.setup(self)
	_graphics.auto_lowered.connect(func(lv: int) -> void: _hud.show_toast("화면이 느려 그래픽을 '%s' 단계로 낮췄다" % Graphics.NAMES[lv]))
	_player.setup(sim, _hud.joystick)
	_sfx = Sfx.new()
	add_child(_sfx)
	_sfx.setup(sim)
	_connect_sounds()
	var music := Music.new()
	add_child(music)
	music.setup(sim)
	_hud.setup(sim)
	for i in sim.trees.size():
		var tree := TreeScene.instantiate()
		$Trees.add_child(tree)
		tree.setup(sim, i)
	for i in sim.stalls.size():
		var stall := StallScene.instantiate()
		$Stalls.add_child(stall)
		stall.setup(sim, i)
	var text_data: Dictionary = GameData.load_json(GameData.path("text"))
	var zone_names: Dictionary = text_data.zones
	_zone_names = zone_names
	_perk_texts = text_data.get("perks", {})
	for i in sim.zones.size():
		var zone := ZoneScene.instantiate()
		$Zones.add_child(zone)
		var purchase_zone := sim.zones[i]
		zone.setup(sim, purchase_zone, zone_names.get(purchase_zone.id, purchase_zone.id),
			func() -> bool: return sim.is_zone_available(purchase_zone) or sim.fire_needed(purchase_zone) > 0)
	for i in sim.bears.size():
		var bear := BearScene.instantiate()
		$Bears.add_child(bear)
		bear.setup(sim, sim.bears[i], false)
	for region_name in sim.regions:
		var region := RegionScene.instantiate()
		$Regions.add_child(region)
		region.setup(sim, region_name)
	for i in sim.heat_sources.size():
		var heat := HeatScene.instantiate()
		$Heat.add_child(heat)
		heat.setup(sim, i)
	_place_decor(GameData.load_json(GameData.path("layout")).decor)
	$Woodpile.setup(sim)
	var meat_pile: Node3D = WoodpileScene.instantiate()
	meat_pile.name = "MeatPile"
	add_child(meat_pile)
	meat_pile.setup(sim, "meat")
	for item in sim.extra_piles:
		var pile: Node3D = WoodpileScene.instantiate()
		pile.name = item.capitalize() + "Pile"
		add_child(pile)
		pile.setup(sim, item)
	var fishing := FishingView.new()
	add_child(fishing)
	fishing.setup(sim, _body_of)
	sim.fish_caught.connect(func(hole: int, _a: SimAgent) -> void: _sfx.play_at("pickup", sim.fishing_holes[hole], 6.0))
	sim.hole_drilled.connect(func(hole: int) -> void: _sfx.play_at("chop", sim.fishing_holes[hole]))
	var gun := GunView.new()
	add_child(gun)
	gun.setup(sim, _player)
	for i in sim.towers.size():
		var tower := TowerView.new()
		$Towers.add_child(tower)
		tower.setup(sim, i)
	for item in sim.conveyors:
		var conveyor := ConveyorView.new()
		conveyor.name = "Conveyor_" + item
		add_child(conveyor)
		conveyor.setup(sim, item)
	sim.raid_started.connect(_on_raid_started)
	sim.bear_added.connect(func(i: int) -> void:
		var bear := BearScene.instantiate()
		$Bears.add_child(bear)
		bear.setup(sim, sim.bears[i], false)
		Juice.pop(bear, Vector3(0.3, 1.6, 0.3), 0.4))
	_build_storm_veil()
	for _k in maxi(sim.raid.spawns.size(), 1):
		_raid_arrows.append(_make_arrow(RAID_ARROW_COLOR))
	_goal_arrow = _make_arrow(GOAL_ARROW_COLOR)
	var walls := WallView.new()
	walls.name = "Walls"
	add_child(walls)
	walls.setup(sim, GameData.load_json(GameData.path("layout")).base.walls)
	_build_world_bounds()
	_place_structures(zone_names.get("repair", "repair"))
	# 소나무 가지는 비탈이 가팔라서 더 기울어진 면에도 눈을 얹는다.
	SnowCap.apply($Trees, TREE_SNOW_FROM)
	for root: Node in [$Stalls, $Regions, $Decor, $Heat, walls]:
		SnowCap.apply(root)
	$Ship.setup(sim)
	for i in sim.workers.size():
		_add_worker_view(i)
	sim.worker_hired.connect(_on_worker_hired)
	sim.zone_purchased.connect(_on_zone_purchased)
	sim.part_unlocked.connect(_on_part_unlocked)
	sim.perk_offered.connect(_on_perk_offered)
	sim.game_won.connect(_on_game_won)
	sim.tree_hit.connect(_on_hit)
	sim.bear_hit.connect(_on_hit)
	sim.raider_hit.connect(_on_hit)
	sim.tree_felled.connect(_on_tree_felled)
	sim.bear_killed.connect(_on_bear_killed)
	sim.raider_killed.connect(_on_bear_killed)
	sim.cash_collected.connect(_on_cash_collected)
	_camera.target = _player
	_camera.snap()
	_bake_navigation()
	var raid_view := RaidView.new()
	add_child(raid_view)
	raid_view.setup(self, sim)
	sim.boss_raid.started.connect(func() -> void: _sfx.play("raid"))
	sim.boss_raid.ended.connect(func(won: bool, _reward: int) -> void: _sfx.play("win" if won else "break"))
	sim.boss_raid.shot.connect(func(_f: Vector2, _t: Vector2, weapon: String) -> void:
		if weapon != "merc":
			_sfx.play("shoot"))
	_pause = PauseMenu.new()
	add_child(_pause)
	_pause.setup_graphics(_graphics)
	_pause.setup_speed(self)
	Engine.time_scale = speed
	_pause.opened.connect(_save)
	_show_title()


## 방벽을 세우기 전이나 부서진 뒤에도 플레이어가 섬 바깥·바다로 빠져나가지 못하게 외곽·해안선에 보이지 않는 경계 벽을 둔다.
## nav_source 그룹에는 넣지 않아 일꾼 길찾기와 습격 시뮬레이션에는 영향을 주지 않는다.
func _build_world_bounds() -> void:
	var root := Node3D.new()
	root.name = "WorldBounds"
	add_child(root)
	var segments := [
		[Vector2(-23.0, -17.0), Vector2(-3.0, -17.0)],
		[Vector2(13.0, -14.0), Vector2(14.0, -10.0)],
		[Vector2(27.6, -10.0), Vector2(27.6, 4.0)],
		[Vector2(14.0, 4.0), Vector2(14.0, 18.0)],
		[Vector2(14.0, 18.0), Vector2(-14.0, 18.0)],
		[Vector2(-14.0, 18.0), Vector2(-14.0, 9.0)],
		[Vector2(-14.0, 9.0), Vector2(-23.0, 9.0)],
		[Vector2(-23.0, 9.0), Vector2(-23.0, -17.0)],
	]
	const THICKNESS := 0.6
	const HEIGHT := 4.0
	for seg in segments:
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		var length := a.distance_to(b)
		var body := StaticBody3D.new()
		body.position = Vector3((a.x + b.x) * 0.5, HEIGHT * 0.5, (a.y + b.y) * 0.5)
		body.rotation.y = -(b - a).angle()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(length + THICKNESS, HEIGHT, THICKNESS)
		shape.shape = box
		body.add_child(shape)
		root.add_child(body)


## 시설마다 체력 표시와 수리 존을 붙인다. 판매대는 계산대 모델, 적치장은 통나무 더미가 부서지는 대상이다.
func _place_structures(repair_name: String) -> void:
	for i in sim.structures.size():
		var structure := sim.structures[i]
		var target: Node3D = $Woodpile/Logs
		for j in sim.stalls.size():
			if sim.stalls[j].structure == structure:
				target = $Stalls.get_child(j).get_node("Counter")
		if structure == sim.meat_pile_structure:
			target = $MeatPile/Logs
		for item in sim.extra_piles:
			if structure == sim.extra_piles[item].structure:
				target = get_node(item.capitalize() + "Pile/Logs")
		for item in sim.conveyors:
			if structure == sim.conveyors[item].structure:
				target = get_node("Conveyor_" + item).model
		for j in sim.towers.size():
			if sim.towers[j].structure == structure:
				target = $Towers.get_child(j).model
		if structure.kind == "wall":
			target = $Walls.models[i]
		var view := StructureView.new()
		$Structures.add_child(view)
		view.setup(sim, i, target)
		var zone := ZoneScene.instantiate()
		$Zones.add_child(zone)
		zone.setup(sim, structure.repair, repair_name, func() -> bool: return structure.is_broken() and sim.is_structure_active(i) and sim.can_repair())


## sim 이벤트마다 효과음을 붙인다.
func _connect_sounds() -> void:
	sim.tree_hit.connect(func(i: int, _a: SimAgent) -> void: _sfx.play_at("chop", sim.trees[i].pos))
	sim.bear_hit.connect(func(i: int, _a: SimAgent) -> void: _sfx.play_at("punch", sim.bears[i].pos))
	sim.tree_felled.connect(func(i: int, _a: SimAgent) -> void: _sfx.play_at("fell", sim.trees[i].pos))
	sim.bear_killed.connect(func(i: int, _a: SimAgent) -> void: _sfx.play_at("punch_heavy", sim.bears[i].pos))
	sim.cash_collected.connect(func(i: int, _amount: int, _a: SimAgent) -> void: _sfx.play_at("coins", sim.stalls[i].cash_pos))
	sim.zone_purchased.connect(func(_id: String, _level: int) -> void: _sfx.play("purchase"))
	sim.worker_hired.connect(func(_i: int) -> void: _sfx.play("hire"))
	sim.structure_hit.connect(func(i: int, _damage: int) -> void: _sfx.play_at("crack", sim.structures[i].pos))
	sim.structure_broken.connect(func(i: int) -> void: _sfx.play_at("break", sim.structures[i].pos))
	sim.structure_repaired.connect(func(_i: int) -> void: _sfx.play("purchase"))
	sim.raider_hit.connect(func(i: int, _a: SimAgent) -> void: _sfx.play_at("punch", sim.raid.bears[i].pos))
	sim.raider_killed.connect(func(i: int, _a: SimAgent) -> void: _sfx.play_at("punch_heavy", sim.raid.bears[i].pos))
	sim.tower_fired.connect(func(t: int, _r: int) -> void: _sfx.play_at("shoot", sim.towers[t].pos))
	sim.gun_fired.connect(func(_r: int) -> void: _sfx.play("shoot"))
	sim.worker_hit.connect(func(i: int) -> void: _sfx.play_at("punch", sim.workers[i].pos))
	sim.worker_died.connect(_on_worker_died)
	sim.premium_found.connect(func(_item: String, _pos: Vector2) -> void: _sfx.play("win"))
	sim.raid_warning.connect(func(_wave: int, _pos: Vector2) -> void: _sfx.play("raid"))
	sim.raid_cleared.connect(func(_wave: int) -> void: _sfx.play("hire"))
	sim.frost_bolt_fired.connect(_on_frost_bolt_fired)
	sim.loot_stolen.connect(func(i: int, amount: int) -> void:
		if i < sim.raid.bears.size():
			var p := sim.raid.bears[i].pos
			Juice.float_text(self, Vector3(p.x, 1.8, p.y), "-$%d" % amount, Color(1.0, 0.45, 0.3), 60)
		_sfx.play("break", -4.0))
	sim.loot_escaped.connect(func(amount: int) -> void:
		_hud.show_toast("도둑 펭귄이 $%d를 훔쳐 달아났다!" % amount))
	sim.loot_recovered.connect(func(i: int, amount: int) -> void:
		if i >= 0 and i < sim.raid.bears.size():
			var p := sim.raid.bears[i].pos
			Juice.float_text(self, Vector3(p.x, 1.8, p.y), "+$%d 회수!" % amount, Color(1.0, 0.88, 0.3), 64)
		_sfx.play("coins"))


## 돈이 줄면(구매 존에 넣는 중) 틱, 등 뒤 스택이 늘면 집는 소리, 줄면 내려놓는 소리, 걸으면 발소리.
func _play_player_sounds(delta: float) -> void:
	if sim.money < _last_money:
		_sfx.play("pay")
	_last_money = sim.money
	var stack_size := sim.player.stack.items.size()
	if stack_size > _last_stack:
		_sfx.play("pickup")
	elif stack_size < _last_stack:
		_sfx.play("drop")
	_last_stack = stack_size
	if _player.velocity.length() > 0.1:
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = STEP_INTERVAL
			_sfx.play("step")
	else:
		_step_timer = 0.0


## 꾸밈용 모델을 배치한다. 모델 크기에 맞춘 충돌 상자를 붙여 지나가지 못하게 한다.
func _place_decor(entries: Array) -> void:
	for entry in entries:
		var model: Node3D = load(DECOR_DIR + entry.model + ".glb").instantiate()
		model.scale = Vector3.ONE * float(entry.scale)
		var body := StaticBody3D.new()
		body.position = Vector3(entry.pos[0], 0.0, entry.pos[1])
		body.rotation.y = deg_to_rad(float(entry.rot))
		body.add_child(model)
		$Decor.add_child(body)
		var box := AABB()
		for mesh in model.find_children("*", "MeshInstance3D", true, false):
			box = box.merge(body.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb())
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = box.size
		shape.position = box.get_center()
		body.add_child(shape)


## 웨이브가 오면 습격 적마다 겉모습을 붙인다(도둑 펭귄은 PenguinView, 곰·서리 곰은 BearScene).
func _on_raid_started(_wave: int) -> void:
	for raider in sim.raid.bears:
		var view: Node3D
		if raider.kind == "penguin":
			view = PenguinView.new()
			$Bears.add_child(view)
			view.setup(sim, raider)
		else:
			view = BearScene.instantiate()
			$Bears.add_child(view)
			view.setup(sim, raider, true)
		Juice.pop(view, Vector3(0.3, 1.6, 0.3), 0.35)


## 서리 투척 곰이 용병·포탑에 던지는 얼음 덩어리 투사체 연출.
func _on_frost_bolt_fired(raider_index: int, target_pos: Vector2) -> void:
	if raider_index < 0 or raider_index >= sim.raid.bears.size():
		return
	var from_v2 := sim.raid.bears[raider_index].pos
	var from := Vector3(from_v2.x, 1.4, from_v2.y)
	var to := Vector3(target_pos.x, 1.1, target_pos.y)
	var bolt := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.24
	sm.height = 0.48
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.9, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.35, 0.85, 1.0)
	sm.material = mat
	bolt.mesh = sm
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bolt)
	bolt.global_position = from
	var tween := bolt.create_tween()
	tween.tween_method(func(t: float) -> void:
		bolt.global_position = from.lerp(to, t) + Vector3(0.0, sin(t * PI) * 1.1, 0.0), 0.0, 1.0, 0.28)
	tween.tween_callback(func() -> void:
		var burst := Juice.make_burst(self, Color(0.55, 0.92, 1.0), 10, 0.16)
		burst.global_position = to
		burst.restart()
		bolt.queue_free())
	_sfx.play_at("shoot", from_v2, -3.0)


## 땅에 눕힌 삼각형. 빨간 것은 경고 중에는 곰이 나올 곳을, 습격 중에는 가장 가까운 곰을 가리킨다.
## 금색 것은 다음 목표 존을 가리키고, 빨간 화살표가 보일 때는 숨는다.
func _make_arrow(color: Color) -> Node3D:
	var pivot := Node3D.new()
	var arrow := MeshInstance3D.new()
	var mesh := PrismMesh.new()
	mesh.size = Vector3(0.8, 1.0, 0.08)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	mesh.material = material
	arrow.mesh = mesh
	arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arrow.rotation.x = -PI / 2.0  # 꼭짓점(+Y)이 앞(-Z)을 보게 눕힌다
	arrow.position = Vector3(0.0, 0.15, -ARROW_RADIUS)
	pivot.add_child(arrow)
	pivot.visible = false
	add_child(pivot)
	return pivot


func _update_arrow() -> void:
	var here := sim.player.pos
	var targets: Array[Vector2] = []
	if not sim.boss_raid.active:
		if sim.raid.state == Raid.State.WARNING:
			var gates: Array[int] = sim.raid.spawn_indices
			if gates.is_empty():
				targets.append(sim.raid.spawn_pos)
			else:
				for gate_idx in gates:
					if gate_idx >= 0 and gate_idx < sim.raid.spawns.size():
						targets.append(sim.raid.spawns[gate_idx])
		elif sim.raid.state == Raid.State.ATTACKING:
			var per_gate := {}
			for raider in sim.raid.bears:
				if not raider.is_alive():
					continue
				var g: int = raider.spawn_index
				if not per_gate.has(g) or here.distance_to(raider.pos) < here.distance_to(per_gate[g]):
					per_gate[g] = raider.pos
			for pos: Vector2 in per_gate.values():
				targets.append(pos)
	var shown := 0
	for i in _raid_arrows.size():
		var arrow := _raid_arrows[i]
		if i < targets.size() and here.distance_to(targets[i]) > ARROW_HIDE_DIST:
			arrow.visible = true
			_point_arrow(arrow, targets[i] - here)
			shown += 1
		else:
			arrow.visible = false
	var goal := sim.next_goal()
	var goal_pos := Vector2.INF
	if sim.can_install_core():
		goal_pos = sim.core_install_pos
	elif goal != null:
		goal_pos = goal.pos
	elif sim.needs_boss_kill() and sim.boss_raid.is_available():
		goal_pos = sim.boss_raid.portal_pos
	_goal_arrow.visible = started and goal_pos != Vector2.INF and shown == 0 and not sim.boss_raid.active \
		and not sim.won and here.distance_to(goal_pos) > GOAL_HIDE_DIST
	if _goal_arrow.visible:
		_point_arrow(_goal_arrow, goal_pos - here)


func _point_arrow(arrow: Node3D, dir: Vector2) -> void:
	arrow.position = _player.position
	arrow.rotation.y = atan2(-dir.x, -dir.y)


## 일꾼이 쓰러지면 알리고, 다시 고용해야 한다고 덧붙인다.
func _on_worker_died(index: int) -> void:
	var worker := sim.workers[index]
	var name: String = _zone_names.get(worker.zone_id, worker.role)
	_sfx.play_at("break", worker.pos)
	_hud.show_toast("%s%s 쓰러졌다! 다시 고용하자" % [name, _subject_particle(name)])


## 받침이 있으면 "이", 없으면 "가"
static func _subject_particle(word: String) -> String:
	var code := word.unicode_at(word.length() - 1)
	if code < 0xAC00 or code > 0xD7A3:
		return "이"
	return "이" if (code - 0xAC00) % 28 != 0 else "가"


func _on_worker_hired(index: int) -> void:
	var worker := _add_worker_view(index)
	Juice.pop(worker.get_node("Pivot"), Vector3(0.2, 1.6, 0.2), 0.4)


func _add_worker_view(index: int) -> Node3D:
	var worker := WorkerScene.instantiate()
	$Workers.add_child(worker)
	worker.setup(sim, index)
	return worker


## 플레이어가 친 한 방마다 화면을 살짝 흔들고 아주 짧게 멈춘다. 일꾼이 친 것은 흔들지 않는다.
func _on_hit(_index: int, agent: SimAgent) -> void:
	if agent == sim.player:
		_camera.add_trauma(0.12)
		_hit_stop(0.03)


func _on_tree_felled(_index: int, agent: SimAgent) -> void:
	if agent == sim.player:
		_camera.add_trauma(0.45)
		_hit_stop(0.07)


## 내가 잡았을 때만 크게 흔든다(포탑이 잡은 습격 곰은 흔들지 않는다).
func _on_bear_killed(_index: int, agent: SimAgent) -> void:
	if agent == sim.player:
		_camera.add_trauma(0.7)
		_hit_stop(0.12)


## sim 일꾼(또는 플레이어)의 화면 노드
func _body_of(agent: SimAgent) -> Node3D:
	if agent is Worker:
		return $Workers.get_child(sim.workers.find(agent))
	return _player


## 돈 더미에서 동전이 튀어나와 주운 사람에게 빨려 들어간다.
func _on_cash_collected(stall_index: int, amount: int, agent: SimAgent) -> void:
	var collector: Node3D = _player
	if agent is Worker:
		collector = $Workers.get_child(sim.workers.find(agent))
	var stall := sim.stalls[stall_index]
	var start := Vector3(stall.cash_pos.x, 0.3, stall.cash_pos.y)
	var cap := LOW_FLYING_COINS if Graphics.is_low() else MAX_FLYING_COINS
	var count := clampi(amount / stall.price, 1, cap)
	for i in count:
		var coin: Node3D = _coin_template.duplicate()
		coin.visible = true
		coin.position = start + Vector3(randf_range(-0.3, 0.3), 0.0, randf_range(-0.3, 0.3))
		$Coins.add_child(coin)
		var from := coin.position
		var tween := coin.create_tween()
		tween.tween_interval(i * 0.03)
		tween.tween_method(func(t: float) -> void:
			var to := collector.position + Vector3(0.0, 1.2, 0.0)
			coin.position = from.lerp(to, t) + Vector3(0.0, sin(t * PI) * 1.5, 0.0)
			coin.rotation.y = t * TAU, 0.0, 1.0, 0.35).set_ease(Tween.EASE_IN)
		tween.tween_callback(coin.queue_free)


## 아주 잠깐 시간을 거의 멈춰 충격을 살린다. 가장 최근 호출만 시간을 되돌린다.
func _hit_stop(duration: float) -> void:
	_hit_stop_id += 1
	var my_id := _hit_stop_id
	Engine.time_scale = 0.05
	await get_tree().create_timer(duration, true, false, true).timeout
	if my_id == _hit_stop_id:
		Engine.time_scale = speed


## 배속을 바꾼다. 히트 스톱 중이면 끝날 때 이 배속으로 돌아간다.
func set_speed(value: float) -> void:
	speed = value
	_hit_stop_id += 1
	Engine.time_scale = speed


## 구매로 판매대가 열리거나 얼음벽이 사라지면 길이 바뀌므로 한 프레임 뒤 길찾기 메시를 다시 굽는다.
func _on_zone_purchased(id: String, _level: int) -> void:
	_play_part_cutscene(id)
	await get_tree().process_frame
	_bake_navigation()


## 보스 처치 등 구매 외 경로로 쇄빙선 부품을 얻으면 컷신을 튼다.
func _on_part_unlocked(part: String) -> void:
	_play_part_cutscene(part)


## 모닥불 단계가 오르면 게임을 잠시 멈추고 3택 1 캠프 특전 카드를 띄운다.
func _on_perk_offered(tier: int, options: Array) -> void:
	if sim.won or options.is_empty():
		return
	started = false
	_player.set_physics_process(false)
	_pause.set_available(false)
	_sfx.play("win")
	var picker := PerkPicker.new()
	add_child(picker)
	picker.setup(tier, options, _perk_texts)
	picker.picked.connect(func(perk_id: String) -> void:
		sim.choose_perk(perk_id)
		var pname: String = str(_perk_texts.get(perk_id, {}).get("name", perk_id))
		_sfx.play("hire")
		_hud.show_toast("특전 획득: %s!" % pname)
		started = true
		_player.set_physics_process(true)
		_save())


## 쇄빙선 부품을 얻으면 "두둥" 컷신. 마지막 부품은 엔딩이 대신한다.
func _play_part_cutscene(part: String) -> void:
	if part in sim.balance.ending.ship_parts and not sim.won:
		var cutscene := PartCutscene.new()
		add_child(cutscene)
		cutscene.play(self, sim, part, _zone_names.get(part, part))


## 탈출 컷신을 틀고, 끝나면 컷신이 결과 화면을 띄운다.
## 마지막 부품이 빙하 코어면 배로 코어가 날아가 꽂히는 짧은 연출 뒤 엔딩으로 자연스럽게 이어진다.
func _on_game_won() -> void:
	SaveGame.delete()
	var boss_part: String = str(sim.balance.get("boss", {}).get("ship_part", ""))
	if boss_part != "" and sim.last_unlocked_part == boss_part and sim.core_install_pos != Vector2.ZERO:
		_player.set_physics_process(false)
		_hud.visible = false
		_sfx.play("win")
		await $Ship.play_core_fly_in(_player.global_position + Vector3(0.0, 2.0, 0.0))
		_camera.add_trauma(0.4)
		_sfx.play("break", 4.0)
	var ending := Ending.new()
	add_child(ending)
	ending.play(self, sim)


func _bake_navigation() -> void:
	$NavigationRegion3D.bake_navigation_mesh(false)


func _physics_process(delta: float) -> void:
	if started:
		sim.tick(delta)


## 시작 화면을 띄우고, 누르기 전까지 플레이어와 HUD를 멈춰 둔다.
func _show_title() -> void:
	if skip_title or _resuming:
		_on_started()
		return
	_hud.visible = false
	_player.set_physics_process(false)
	var title := Title.new()
	add_child(title)
	title.setup_graphics(_graphics)
	# 새로 시작하면 지난 저장을 지운다.
	title.started.connect(func() -> void:
		SaveGame.delete()
		_show_tutorial())
	title.continued.connect(func() -> void:
		_continue_next = true
		get_tree().reload_current_scene())


## 시작하기 다음에 규칙 슬라이드를 넘기고, 다 넘기면(또는 건너뛰면) 게임이 흐른다.
func _show_tutorial() -> void:
	var tutorial := Tutorial.new()
	add_child(tutorial)
	tutorial.finished.connect(_on_started)


func _on_started() -> void:
	started = true
	_hud.visible = true
	_player.set_physics_process(true)
	_sfx.play("purchase")


func _process(delta: float) -> void:
	# 게임이 흐르는 동안에만 일시정지 버튼을 보인다(시작 화면·슬라이드·컷신에서는 숨김).
	_pause.set_available(started and not sim.won)
	if started and not sim.won:
		_save_timer += delta
		if _save_timer >= AUTOSAVE_EVERY:
			_save()
	_play_player_sounds(delta)
	_update_arrow()
	# 눈은 플레이어 위 하늘에서 내린다(입자는 월드 좌표라 걸어도 같이 미끄러지지 않는다).
	$Snow.position = _player.position + SNOW_OFFSET
	_update_storm(delta)


func _build_storm_veil() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 0  # HUD(1)보다 아래, 3D 화면 위
	add_child(layer)
	_storm_veil = ColorRect.new()
	_storm_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_storm_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_storm_veil.color = Color(0.92, 0.96, 1.0, 0.0)
	layer.add_child(_storm_veil)


## 눈보라가 불면 안개가 짙어지고, 화면에 하얀 막이 끼고, 눈이 옆으로 빠르게 날린다. 레이드(동굴) 중에는 맑다.
func _update_storm(delta: float) -> void:
	var target := 1.0 if sim.blizzard.state == Blizzard.State.ACTIVE and not sim.boss_raid.active else 0.0
	_storm = move_toward(_storm, target, delta / STORM_FADE)
	$WorldEnvironment.environment.fog_density = lerpf(FOG_CALM, FOG_STORM, _storm)
	_storm_veil.color.a = STORM_VEIL * _storm
	$Snow.speed_scale = lerpf(1.0, STORM_SNOW_SPEED, _storm)
	$Snow.direction = Vector3(lerpf(0.2, 1.4, _storm), -1.0, 0.0)


## 저장할 수 없는 때(레이드, 습격 중, 엔딩 뒤)면 SaveGame이 건너뛴다.
func _save() -> void:
	_save_timer = 0.0
	if started:
		SaveGame.write(sim)


## 창을 닫거나 다른 탭으로 떠날 때도 저장한다(웹에서 새로고침해도 이어할 수 있게).
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if sim:
			_save()

