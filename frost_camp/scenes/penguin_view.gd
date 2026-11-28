extends Node3D
## 도둑 펭귄 한 마리의 겉모습. Godot 기본 메시로 둥글고 귀여운 펭귄을 만들고,
## 빠르게 뒤뚱뒤뚱 달리며 약탈 후에는 머리 위에 황금 돈주머니를 이고 도주한다.

const Juice := preload("res://frost_camp/scenes/juice.gd")
const NAVY := Color(0.12, 0.16, 0.28)
const BELLY := Color(0.95, 0.96, 1.0)
const ORANGE := Color(1.0, 0.56, 0.14)
const GOLD := Color(1.0, 0.84, 0.25)

var sim: FrostSim
var bear: RaidBear
var _body: Node3D
var _wing_l: Node3D
var _wing_r: Node3D
var _loot_sack: Node3D
var _hp_bar: Node3D
var _hp_fill: Node3D
var _dying := false
var _last_hp := 0
var _waddle := 0.0


func setup(frost_sim: FrostSim, sim_raider: RaidBear) -> void:
	sim = frost_sim
	bear = sim_raider
	_last_hp = bear.hp
	_build_model()
	_build_hp_bar()
	sim.raider_hit.connect(func(i: int, _agent: SimAgent) -> void:
		if i < sim.raid.bears.size() and sim.raid.bears[i] == bear:
			_on_hit())
	sim.raider_killed.connect(func(i: int, _agent: SimAgent) -> void:
		if i < sim.raid.bears.size() and sim.raid.bears[i] == bear:
			_on_killed())
	_sync(true)


func _process(delta: float) -> void:
	if _dying:
		return
	if bear.escaped:
		queue_free()
		return
	_sync(false, delta)


func _sync(snap: bool, delta: float = 0.0) -> void:
	visible = bear.is_alive()
	var target := Vector3(bear.pos.x, 0.0, bear.pos.y)
	var step := target - position
	var moving := not snap and step.length() > 0.001
	if moving:
		_body.rotation.y = atan2(-step.x, -step.z)
		_waddle += delta * 14.0
		_body.rotation.z = sin(_waddle) * 0.16
		_wing_l.rotation.z = 0.4 + sin(_waddle) * 0.35
		_wing_r.rotation.z = -0.4 - sin(_waddle) * 0.35
	else:
		_body.rotation.z = 0.0
	position = target
	_loot_sack.visible = bear.fleeing and bear.stolen_money > 0
	if _loot_sack.visible:
		_loot_sack.rotation.y += delta * 3.5
	_hp_bar.visible = bear.hp < bear.max_hp
	if _hp_bar.visible:
		var ratio := clampf(float(bear.hp) / maxf(bear.max_hp, 1), 0.001, 1.0)
		_hp_fill.scale.x = ratio
		_hp_fill.position.x = -0.35 * (1.0 - ratio)
	if bear.hp < _last_hp:
		Juice.float_text(self, global_position + Vector3(0.0, 1.5, 0.0), "-%d" % (_last_hp - bear.hp), Color(1.0, 0.55, 0.35))
	_last_hp = bear.hp


func _build_model() -> void:
	_body = Node3D.new()
	add_child(_body)
	var mat_navy := _mat(NAVY)
	var mat_belly := _mat(BELLY)
	var mat_orange := _mat(ORANGE)
	var torso := MeshInstance3D.new()
	var tm := CapsuleMesh.new()
	tm.radius = 0.34
	tm.height = 1.05
	tm.material = mat_navy
	torso.mesh = tm
	torso.position.y = 0.56
	_body.add_child(torso)
	var belly := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.28
	bm.height = 0.68
	bm.material = mat_belly
	belly.mesh = bm
	belly.position = Vector3(0.0, 0.52, -0.14)
	_body.add_child(belly)
	var beak := MeshInstance3D.new()
	var km := CylinderMesh.new()
	km.top_radius = 0.01
	km.bottom_radius = 0.09
	km.height = 0.22
	km.material = mat_orange
	beak.mesh = km
	beak.position = Vector3(0.0, 0.84, -0.36)
	beak.rotation.x = -PI / 2.0
	_body.add_child(beak)
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.045
		em.height = 0.09
		em.material = mat_belly
		eye.mesh = em
		eye.position = Vector3(side * 0.13, 0.92, -0.27)
		_body.add_child(eye)
		var foot := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(0.14, 0.06, 0.24)
		fm.material = mat_orange
		foot.mesh = fm
		foot.position = Vector3(side * 0.14, 0.03, -0.05)
		_body.add_child(foot)
		var wing := MeshInstance3D.new()
		var wm := BoxMesh.new()
		wm.size = Vector3(0.1, 0.42, 0.18)
		wm.material = mat_navy
		wing.mesh = wm
		wing.position = Vector3(side * 0.34, 0.58, 0.0)
		_body.add_child(wing)
		if side < 0.0:
			_wing_l = wing
		else:
			_wing_r = wing
	# 약탈 후 머리 위에 이고 도망가는 황금 돈주머니
	_loot_sack = Node3D.new()
	_loot_sack.position = Vector3(0.0, 1.32, 0.0)
	_loot_sack.visible = false
	var sack := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.24
	sm.height = 0.42
	var gmat := _mat(GOLD)
	gmat.emission_enabled = true
	gmat.emission = GOLD
	gmat.emission_energy_multiplier = 0.5
	sm.material = gmat
	sack.mesh = sm
	sack.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_loot_sack.add_child(sack)
	_body.add_child(_loot_sack)


func _build_hp_bar() -> void:
	_hp_bar = Node3D.new()
	_hp_bar.position = Vector3(0.0, 1.75, 0.0)
	_hp_bar.visible = false
	add_child(_hp_bar)
	var back := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.75, 0.1, 0.05)
	bm.material = _mat(Color(0.12, 0.14, 0.2), true)
	back.mesh = bm
	back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hp_bar.add_child(back)
	_hp_fill = MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(0.7, 0.08, 0.07)
	fm.material = _mat(Color(1.0, 0.4, 0.3), true)
	_hp_fill.mesh = fm
	_hp_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hp_bar.add_child(_hp_fill)


func _on_hit() -> void:
	var tween := create_tween()
	tween.tween_property(_body, "scale", Vector3(1.2, 0.8, 1.2), 0.05)
	tween.tween_property(_body, "scale", Vector3.ONE, 0.12)


func _on_killed() -> void:
	_dying = true
	visible = true
	_hp_bar.visible = false
	var burst := Juice.make_burst(get_parent(), GOLD if bear.stolen_money > 0 else BELLY, 12, 0.18)
	burst.global_position = global_position + Vector3(0.0, 0.7, 0.0)
	burst.restart()
	var tween := create_tween()
	tween.tween_property(_body, "rotation:z", PI / 2.0, 0.22)
	tween.tween_property(self, "scale", Vector3(1.0, 0.01, 1.0), 0.2)
	tween.tween_callback(queue_free)


static func _mat(color: Color, unshaded: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m
