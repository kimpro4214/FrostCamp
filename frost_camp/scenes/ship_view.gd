extends Node3D
## 부두의 쇄빙선. 아직 사지 않은 부품은 반투명 윤곽으로 보여서 목표가 눈에 들어온다.
## 앞바다에는 얼음 조각이 떠 있고, 엔딩에 배가 지나가면 뱃머리에 밀려 갈라진다.
## 선체와 돛은 Kenney Pirate Kit의 범선 모델 하나에서 나온다. 돛·깃발은 돛대 부품으로 옮겨 따로 산다.

const GhostMaterial := preload("res://frost_camp/scenes/ghost_material.tres")
const Juice := preload("res://frost_camp/scenes/juice.gd")

var sim: FrostSim
## 해금 이름 → 그 부품의 메시들
var _parts := {}
const ICE_COUNT := 46
const ICE_SEED := 7
const BOW := 4.2  # 배 기준 뱃머리 x
const SAIL_DISTANCE := 70.0
var _floes: Array[MeshInstance3D] = []
var _sailing := false
var _sail_time := 0.0
var _spray: CPUParticles3D
var _install_zone: Node3D
var _install_fill: MeshInstance3D
var _install_label: Label3D
var _install_beam: MeshInstance3D
var _beam_pulse := 0.0


func setup(frost_sim: FrostSim) -> void:
	sim = frost_sim
	position = Vector3(sim.ship_pos.x, 0.0, sim.ship_pos.y)
	# 범선 모델의 돛·깃발을 돛대 부품으로 옮긴다(자리는 그대로).
	for node in $Parts/Hull.find_children("*", "MeshInstance3D", true, false):
		if node.name.begins_with("sail") or node.name.begins_with("flag"):
			node.reparent($Parts/Mast)
	for part in $Parts.get_children():
		_parts["ship_" + part.name.to_lower()] = part.find_children("*", "MeshInstance3D", true, false)
	_scatter_ice()
	_build_install_zone()
	_spray = Juice.make_burst(self, Color(0.9, 0.96, 1.0), 14, 0.16)
	_spray.one_shot = false
	_spray.position = Vector3(BOW, 0.4, 0.0)
	_spray.direction = Vector3(-0.3, 1.0, 0.0)


func _process(delta: float) -> void:
	if _sailing:
		_sail_time += delta
		rotation.z = sin(_sail_time * 2.2) * 0.035
		rotation.x = sin(_sail_time * 1.6) * 0.025
		_push_ice()
	_update_install_zone(delta)
	for unlock in _parts:
		var material: Material = null if sim.unlocked.has(unlock) else GhostMaterial
		for mesh in _parts[unlock]:
			if mesh.material_override == GhostMaterial and material == null:
				Juice.pop(mesh, Vector3(1.3, 0.6, 1.3), 0.35)
			mesh.material_override = material


## 빙하 코어를 플레이어 위치에서 배의 코어 받침대로 날려 박는 짧은 연출(마지막 6/6 완성 시 엔딩 직전 재생).
func play_core_fly_in(from_pos: Vector3) -> void:
	var target_node: Node3D = get_node_or_null("Parts/Core/Crystal")
	var to_pos := target_node.global_position if target_node else global_position + Vector3(-2.9, 2.75, 0.65)
	var orb := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.32
	mesh.height = 0.78
	mesh.radial_segments = 6
	mesh.rings = 2
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.92, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.35, 0.9, 1.0)
	mat.emission_energy_multiplier = 2.0
	mesh.material = mat
	orb.mesh = mesh
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(orb)
	orb.global_position = from_pos
	var tween := orb.create_tween()
	tween.tween_method(func(t: float) -> void:
		orb.global_position = from_pos.lerp(to_pos, t) + Vector3(0.0, sin(t * PI) * 3.2, 0.0)
		orb.rotation.y = t * TAU * 2.0, 0.0, 1.0, 0.95).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	var burst := Juice.make_burst(get_parent(), Color(0.55, 0.95, 1.0), 22, 0.24)
	burst.global_position = to_pos
	burst.restart()
	orb.queue_free()
	await get_tree().create_timer(0.35).timeout


func _build_install_zone() -> void:
	if sim.core_install_pos == Vector2.ZERO:
		return
	var r := float(sim.balance.get("boss", {}).get("core_install_radius", 1.6))
	_install_zone = Node3D.new()
	_install_zone.position = Vector3(sim.core_install_pos.x, 0.0, sim.core_install_pos.y)
	_install_zone.visible = false
	var base := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = r
	bm.bottom_radius = r
	bm.height = 0.04
	bm.material = _translucent(Color(0.18, 0.42, 0.65, 0.75))
	base.mesh = bm
	base.position.y = 0.02
	base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_install_zone.add_child(base)
	_install_fill = MeshInstance3D.new()
	var fm := CylinderMesh.new()
	fm.top_radius = r
	fm.bottom_radius = r
	fm.height = 0.05
	var fmat := _translucent(Color(0.45, 0.92, 1.0, 0.85))
	fmat.emission_enabled = true
	fmat.emission = Color(0.35, 0.88, 1.0)
	fm.material = fmat
	_install_fill.mesh = fm
	_install_fill.position.y = 0.03
	_install_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_install_zone.add_child(_install_fill)
	_install_beam = MeshInstance3D.new()
	var beam_m := CylinderMesh.new()
	beam_m.top_radius = 0.35
	beam_m.bottom_radius = 0.55
	beam_m.height = 3.2
	var beam_mat := _translucent(Color(0.45, 0.9, 1.0, 0.25))
	beam_mat.emission_enabled = true
	beam_mat.emission = Color(0.35, 0.88, 1.0)
	beam_m.material = beam_mat
	_install_beam.mesh = beam_m
	_install_beam.position.y = 1.6
	_install_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_install_zone.add_child(_install_beam)
	_install_label = Label3D.new()
	_install_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_install_label.no_depth_test = true
	_install_label.font_size = 64
	_install_label.outline_size = 14
	_install_label.modulate = Color(0.75, 0.96, 1.0)
	_install_label.position.y = 2.4
	_install_zone.add_child(_install_label)
	get_parent().add_child.call_deferred(_install_zone)


func _update_install_zone(delta: float) -> void:
	if _install_zone == null:
		return
	var show := sim.can_install_core() and not sim.won
	_install_zone.visible = show
	if not show:
		return
	var p := sim.core_install_progress()
	_install_fill.scale = Vector3.ONE * maxf(p, 0.001)
	_beam_pulse += delta * 3.0
	var s := 1.0 + sin(_beam_pulse) * 0.12 + p * 0.5
	_install_beam.scale = Vector3(s, 1.0 + p * 0.4, s)
	var owned := 0
	for part in sim.balance.ending.ship_parts:
		if sim.unlocked.has(part):
			owned += 1
	var is_final: bool = owned >= sim.balance.ending.ship_parts.size() - 1
	_install_label.text = "빙하 코어 장착 · 출항!" if is_final else "빙하 코어 장착"


static func _translucent(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


## 엔딩 연출: 배가 천천히 출발해 속도를 붙이며 바다로 떠난다. 흔들리며 물보라를 뿌리고 얼음을 밀어낸다.
func sail_away(duration: float) -> void:
	_sailing = true
	_spray.emitting = true
	var tween := create_tween()
	tween.tween_property(self, "position:x", position.x + SAIL_DISTANCE, duration).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_SINE)
	await tween.finished
	_sailing = false
	_spray.emitting = false


## 배 앞바다(배 경로와 그 양옆)에 얼음 조각을 고정된 배치로 띄운다.
func _scatter_ice() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = ICE_SEED
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.9, 0.95, 1.0)
	for i in ICE_COUNT:
		var floe := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(rng.randf_range(1.0, 2.6), 0.3, rng.randf_range(0.9, 2.2))
		mesh.material = material
		floe.mesh = mesh
		floe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var side := rng.randf_range(-9.0, 9.0)
		floe.position = Vector3(position.x + rng.randf_range(6.0, SAIL_DISTANCE - 4.0), 0.08, position.z + side)
		floe.rotation.y = rng.randf_range(0.0, TAU)
		_floes.append(floe)
	for floe in _floes:
		get_parent().add_child.call_deferred(floe)


## 뱃머리에 닿은 얼음 조각을 옆으로 밀어내며 기울여 가라앉힌다.
func _push_ice() -> void:
	var bow := position.x + BOW
	for floe in _floes:
		if floe.has_meta("pushed") or absf(floe.position.x - bow) > 1.5 or absf(floe.position.z - position.z) > 3.0:
			continue
		floe.set_meta("pushed", true)
		var away := signf(floe.position.z - position.z)
		if away == 0.0:
			away = 1.0
		var tween := floe.create_tween().set_parallel()
		tween.tween_property(floe, "position:z", floe.position.z + away * 3.5, 0.8).set_ease(Tween.EASE_OUT)
		tween.tween_property(floe, "rotation:x", away * 0.5, 0.8)
		tween.tween_property(floe, "position:y", -0.15, 0.8)

