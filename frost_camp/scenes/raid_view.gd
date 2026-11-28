extends Node3D
## 보스 레이드의 겉모습과 입력.
## - 기지의 빙하 동굴 입구: 푸른 얼음 문과 빛 원판. 서 있으면 차오르고, 작살총이 없으면 잠겨 보인다.
## - 레이드 영역: 어두운 얼음 바닥, 둘레의 얼음 기둥.
## - 곰왕(북극곰 모델 2.5배, 짙은 청회색, 얼음 뿔 왕관)과 작은 곰, 바닥의 빨간 경고 원, 작살·포탄.
## - 출발·귀환 때 흰 섬광과 함께 플레이어를 옮긴다.
## - 레이드 중 마우스 클릭(또는 짧게 톡 친 터치)한 바닥 자리로 쏜다.
## - 마우스를 쓰면 레이드 중 마우스 자리 바닥에 조준 표시를 띄운다(쏠 수 있으면 금색, 재장전 중이면 회색).

const Juice := preload("res://frost_camp/scenes/juice.gd")
const BearScene := preload("res://frost_camp/scenes/bear.tscn")
const BearView := preload("res://frost_camp/scenes/bear_view.gd")
const Graphics := preload("res://frost_camp/scenes/graphics.gd")
const BOSS_SCALE := 2.5
const MINION_SCALE := 0.7
const BOSS_FUR := Color(0.2, 0.26, 0.38)
const MINION_FUR := Color(0.55, 0.6, 0.7)
const CROWN_COLOR := Color(0.6, 0.9, 1.0, 0.9)
const SLAM_COLOR := Color(1.0, 0.2, 0.15, 0.45)
const PORTAL_COLOR := Color(0.45, 0.85, 1.0, 0.75)
const FLOOR_COLOR := Color(0.32, 0.42, 0.58)
const PILLARS := 14
const TAP_TIME := 0.25
const TAP_MOVE := 20.0
const AIM_READY := Color(1.0, 0.84, 0.3, 0.9)
const AIM_WAIT := Color(0.6, 0.65, 0.72, 0.6)
## 무기별 작살 색과 굵기
const SHOT_LOOK := {
	"harpoon": [Color(0.75, 0.8, 0.88), 0.05], "spread": [Color(0.6, 0.95, 1.0), 0.04],
	"cannon": [Color(0.5, 0.85, 1.0), 0.22], "merc": [Color(1.0, 0.85, 0.4), 0.03],
}

var sim: FrostSim
var raid: BossRaid
var _main: Node3D
var _player: Node3D
var _camera: Camera3D
var _boss: Node3D
var _boss_body: Node3D
var _boss_fill: Node3D
var _boss_shield: MeshInstance3D
var _stagger_ring: Node3D
var _charge_telegraph: MeshInstance3D
var _shockwave_ring: Node3D
var _shockwave_mat: StandardMaterial3D
var _pillars: Array[Node3D] = []
var _crystals := {}
var _crystal_beams := {}
var _minions := {}
var _slams := {}
var _portal_fill: MeshInstance3D
var _portal_label: Label3D
var _flash: ColorRect
var _walk := 0.0
var _touch_start := {}
var _aim: Node3D
var _aim_material: StandardMaterial3D
var _mouse_seen := false


func setup(main: Node3D, frost_sim: FrostSim) -> void:
	_main = main
	sim = frost_sim
	raid = sim.boss_raid
	_player = main.get_node("Player")
	_camera = main.get_node("Camera3D")
	if not raid.is_available():
		return
	add_to_group(Graphics.GROUP)
	_build_portal()
	_build_arena()
	_boss = _make_bear(BOSS_SCALE, BOSS_FUR)
	_boss_body = _boss.get_node("Body")
	_boss_fill = _boss.get_node("HpBar/Fill")
	_boss.get_node("HpBar").position.y = 2.1 * BOSS_SCALE * 0.75
	_boss.get_node("HpBar").scale = Vector3(2.5, 1.5, 1.0)
	_add_crown(_boss_body)
	_build_boss_fx()
	_boss.visible = false
	_build_aim()
	var layer := CanvasLayer.new()
	layer.layer = 12
	add_child(layer)
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_flash)
	raid.started.connect(_on_started)
	raid.ended.connect(_on_ended)
	raid.shot.connect(_on_shot)
	raid.slam_warned.connect(_on_slam_warned)
	raid.slammed.connect(_on_slammed)
	raid.minion_spawned.connect(_on_minion_spawned)
	raid.minion_killed.connect(_on_minion_killed)
	raid.charge_warned.connect(_on_charge_warned)
	raid.boss_state_changed.connect(_on_boss_state_changed)
	raid.shockwave_warned.connect(_on_shockwave_warned)
	raid.shockwave_hit.connect(_on_shockwave_hit)
	raid.pillar_changed.connect(_on_pillar_changed)
	raid.phase_changed.connect(_on_phase_changed)
	raid.shield_changed.connect(_on_shield_changed)
	raid.shield_broken.connect(_on_shield_broken)
	raid.boss_staggered.connect(_on_boss_staggered)
	raid.crystal_spawned.connect(_on_crystal_spawned)
	raid.crystal_killed.connect(_on_crystal_killed)
	raid.boss_hit.connect(func(damage: int) -> void:
		var color := Color(0.55, 0.92, 1.0) if raid.boss.get("shield", 0) > 0 else (Color(1.0, 0.88, 0.25) if raid.boss.get("state", "") == "staggered" else Color(1.0, 0.5, 0.4))
		var size := 88 if raid.boss.get("state", "") == "staggered" else 72
		Juice.float_text(self, _boss.global_position + Vector3(0.0, 4.5, 0.0), "-%d" % damage, color, size))
	raid.agent_hit.connect(func(_pos: Vector2) -> void: _camera.add_trauma(0.25))


func _process(delta: float) -> void:
	if _portal_fill == null:
		return
	var ready := raid.can_start()
	var part_hint := " (빙하 코어)" if sim.needs_boss_kill() else ""
	_portal_fill.scale = Vector3.ONE * maxf(raid.portal_progress(), 0.001)
	if ready or raid.active:
		_portal_label.text = "빙하 동굴\n곰왕 레이드" + part_hint
	elif raid.reopen_left > 0.0:
		var left := ceili(raid.reopen_left)
		_portal_label.text = "빙하 동굴\n다시 열리기까지 %d:%02d" % [left / 60, left % 60]
	elif sim.gun_level == 0:
		_portal_label.text = "빙하 동굴\n작살총 필요" + part_hint
	else:
		_portal_label.text = "빙하 동굴\n습격을 막은 뒤"
	_portal_label.modulate = Color.WHITE if ready else Color(0.7, 0.78, 0.9)
	_aim.visible = raid.active and _mouse_seen
	if not raid.active:
		return
	if _aim.visible:
		var at: Variant = _ground_at(get_viewport().get_mouse_position())
		if at != null:
			_aim.position = Vector3(at.x, 0.06, at.y)
		_aim_material.albedo_color = AIM_READY if raid.cooldown <= 0.0 else AIM_WAIT
	# 플레이어가 영역 밖으로 나가지 못하게 붙잡는다.
	var here := Vector2(_player.position.x, _player.position.z)
	var clamped := raid._clamp_arena(here)
	if clamped != here:
		_player.position = Vector3(clamped.x, _player.position.y, clamped.y)
	_sync_bear(_boss, _boss_body, raid.boss.pos, delta)
	_boss_fill.scale.x = maxf(float(raid.boss.hp) / raid.boss.max_hp, 0.001)
	_boss_fill.position.x = -0.6 * (1.0 - _boss_fill.scale.x)
	_boss_shield.visible = raid.boss.get("shield", 0) > 0
	if _boss_shield.visible:
		_boss_shield.rotation.y += delta * 1.2
	_stagger_ring.visible = raid.boss.get("state", "") == "staggered"
	if _stagger_ring.visible:
		_stagger_ring.rotation.y += delta * 5.5
	if raid.shockwave.get("active", false):
		var sw: Dictionary = raid.shockwave
		var t := 1.0 - float(sw.left) / maxf(float(sw.duration), 0.01)
		_shockwave_ring.visible = true
		_shockwave_ring.position = Vector3(sw.pos.x, 0.07, sw.pos.y)
		_shockwave_mat.albedo_color = Color(0.35 + t * 0.65, 0.78 - t * 0.55, 1.0 - t * 0.75, 0.28 + t * 0.38)
	else:
		_shockwave_ring.visible = false
	for i in _crystals:
		var c: Dictionary = raid.crystals[i] if i < raid.crystals.size() else {}
		if c.is_empty() or not c.alive:
			continue
		_crystals[i].rotation.y += delta * 2.4
		if _crystal_beams.has(i):
			_sync_beam(_crystal_beams[i], Vector3(c.pos.x, 1.1, c.pos.y), _boss.position + Vector3(0.0, 2.0, 0.0))
	for i in _minions:
		var m: Dictionary = raid.minions[i] if i < raid.minions.size() else {}
		if m.is_empty():
			continue
		_sync_bear(_minions[i], _minions[i].get_node("Body"), m.pos, delta)
	for i in _slams:
		var s: Dictionary = raid.slams[i] if i < raid.slams.size() else {}
		if s.is_empty() or s.done:
			continue
		var t: float = 1.0 - s.left / float(raid.config.slam_warning)
		_slams[i].scale = Vector3(t, 1.0, t) * float(raid.config.slam_radius)


## 레이드 중 클릭(또는 짧은 톡)한 바닥 자리로 쏜다. 버튼 위 클릭은 UI가 먼저 가져간다.
func _unhandled_input(event: InputEvent) -> void:
	if raid == null or not raid.active:
		return
	# 터치가 흉내 낸 마우스 이벤트는 건너뛴다(터치는 아래 톡 치기로만 쏜다).
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseMotion:
		_mouse_seen = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_mouse_seen = true
		_shoot_at(event.position)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touch_start[event.index] = [event.position, Time.get_ticks_msec()]
		elif _touch_start.has(event.index):
			var start: Array = _touch_start[event.index]
			_touch_start.erase(event.index)
			var quick: bool = Time.get_ticks_msec() - start[1] < TAP_TIME * 1000.0
			if quick and event.position.distance_to(start[0]) < TAP_MOVE:
				_shoot_at(event.position)


func _shoot_at(screen_pos: Vector2) -> void:
	var target: Variant = _ground_at(screen_pos)
	if target != null and raid.shoot(target):
		_player.call("aim_and_shoot", target)


## 화면 자리에서 바닥(y = 0)에 닿는 자리. 바닥과 나란하면 null.
func _ground_at(screen_pos: Vector2) -> Variant:
	var camera := get_viewport().get_camera_3d()
	var origin := camera.project_ray_origin(screen_pos)
	var direction := camera.project_ray_normal(screen_pos)
	if absf(direction.y) < 0.001:
		return null
	var hit := origin + direction * (-origin.y / direction.y)
	return Vector2(hit.x, hit.z)


## 바닥에 눕힌 고리와 십자 조준 표시
func _build_aim() -> void:
	_aim = Node3D.new()
	_aim.visible = false
	add_child(_aim)
	_aim_material = _material(AIM_READY, true)
	_aim_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_aim_material.no_depth_test = true
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.7
	torus.material = _aim_material
	ring.mesh = torus
	_aim.add_child(ring)
	for angle in [0.0, PI / 2.0]:
		var bar := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.0, 0.04, 0.1)
		box.material = _aim_material
		bar.mesh = box
		bar.rotation.y = angle
		_aim.add_child(bar)


func _on_started() -> void:
	_teleport()
	_boss.visible = true
	_boss.position = Vector3(raid.boss.pos.x, 0.0, raid.boss.pos.y)
	_boss_shield.visible = false
	_stagger_ring.visible = false
	_charge_telegraph.visible = false
	_shockwave_ring.visible = false
	_rebuild_pillars()
	Juice.pop(_boss, Vector3(0.3, 1.6, 0.3), 0.5)  # 몸통은 크기를 바꿔 두었으니 뿌리를 튕긴다


func _on_ended(won: bool, reward: int) -> void:
	_boss.visible = false
	_boss_shield.visible = false
	_stagger_ring.visible = false
	_charge_telegraph.visible = false
	_shockwave_ring.visible = false
	for p in _pillars:
		p.queue_free()
	_pillars.clear()
	for i in _crystals:
		_crystals[i].queue_free()
	_crystals.clear()
	for i in _crystal_beams:
		_crystal_beams[i].queue_free()
	_crystal_beams.clear()
	for i in _minions:
		_minions[i].queue_free()
	_minions.clear()
	for i in _slams:
		_slams[i].queue_free()
	_slams.clear()
	_teleport()
	var hud := _main.get_node("HUD")
	if won:
		if sim.needs_boss_kill():
			hud.show_toast("빙하 코어 획득! 항구의 배에 장착하자 · +$%d, 보석 +%d" % [reward, int(raid.config.gems)])
		else:
			hud.show_toast("곰왕 처치! +$%d, 보석 +%d" % [reward, int(raid.config.gems)])
	else:
		hud.show_toast("후퇴... 다시 도전하자")


func _build_boss_fx() -> void:
	# 얼음 방어막 반투명 구체
	_boss_shield = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 2.6
	sm.height = 5.2
	var smat := _material(Color(0.45, 0.88, 1.0, 0.35), true)
	smat.emission_enabled = true
	smat.emission = Color(0.35, 0.85, 1.0)
	smat.emission_energy_multiplier = 0.8
	sm.material = smat
	_boss_shield.mesh = sm
	_boss_shield.position.y = 2.1
	_boss_shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_boss_shield.visible = false
	_boss.add_child(_boss_shield)
	# 그로기 회전 별 고리
	_stagger_ring = Node3D.new()
	_stagger_ring.position.y = 4.6
	_stagger_ring.visible = false
	var star_mat := _material(Color(1.0, 0.88, 0.25), false)
	star_mat.emission_enabled = true
	star_mat.emission = Color(1.0, 0.8, 0.2)
	for k in 4:
		var star := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.38, 0.38, 0.38)
		bm.material = star_mat
		star.mesh = bm
		var a := TAU * k / 4.0
		star.position = Vector3(cos(a) * 1.1, 0.0, sin(a) * 1.1)
		star.rotation = Vector3(0.6, a, 0.6)
		star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_stagger_ring.add_child(star)
	_boss.add_child(_stagger_ring)
	# 돌진 예고 붉은 직선 장판
	_charge_telegraph = MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(1.0, 0.05, 1.0)
	var cmat := _material(Color(1.0, 0.22, 0.18, 0.5), true)
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.material = cmat
	_charge_telegraph.mesh = cm
	_charge_telegraph.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_charge_telegraph.visible = false
	add_child(_charge_telegraph)
	# 빙결 충격파 도넛 링(세그먼트 원)
	_shockwave_ring = Node3D.new()
	_shockwave_ring.visible = false
	_shockwave_mat = _material(Color(0.35, 0.78, 1.0, 0.4), true)
	_shockwave_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var inner := float(raid.config.get("shockwave_inner", 2.8))
	var outer := float(raid.config.get("shockwave_outer", 6.5))
	var mid_r := (inner + outer) * 0.5
	var thickness := maxf(outer - inner, 0.5)
	var segs := 28
	var seg_len := TAU * mid_r / segs * 1.08
	var seg_mesh := BoxMesh.new()
	seg_mesh.size = Vector3(seg_len, 0.05, thickness)
	seg_mesh.material = _shockwave_mat
	for k in segs:
		var seg := MeshInstance3D.new()
		seg.mesh = seg_mesh
		var a := TAU * k / segs
		seg.position = Vector3(cos(a) * mid_r, 0.0, sin(a) * mid_r)
		seg.rotation.y = -a + PI / 2.0
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_shockwave_ring.add_child(seg)
	add_child(_shockwave_ring)


func _rebuild_pillars() -> void:
	for p in _pillars:
		p.queue_free()
	_pillars.clear()
	var mat := _material(Color(0.58, 0.88, 1.0, 0.92), true)
	mat.emission_enabled = true
	mat.emission = Color(0.25, 0.6, 0.85)
	mat.emission_energy_multiplier = 0.5
	for i in raid.pillars.size():
		var p: Dictionary = raid.pillars[i]
		var pillar := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(1.5, 3.2, 1.5)
		pm.material = mat
		pillar.mesh = pm
		pillar.position = Vector3(p.pos.x, 1.6, p.pos.y)
		pillar.visible = p.alive
		add_child(pillar)
		_pillars.append(pillar)


func _on_pillar_changed(index: int, alive: bool) -> void:
	if index < 0 or index >= _pillars.size():
		return
	var pillar := _pillars[index]
	pillar.visible = alive
	if alive:
		Juice.pop(pillar, Vector3(0.4, 1.5, 0.4), 0.35)
	else:
		var burst := Juice.make_burst(self, Color(0.65, 0.92, 1.0), 26, 0.28)
		burst.global_position = pillar.global_position
		burst.restart()
		_camera.add_trauma(0.55)


func _on_charge_warned(from: Vector2, to: Vector2) -> void:
	var length := maxf(from.distance_to(to), 1.0)
	var mid := (from + to) * 0.5
	var width := float(raid.config.get("charge_width", 2.4))
	_charge_telegraph.position = Vector3(mid.x, 0.06, mid.y)
	_charge_telegraph.scale = Vector3(width, 1.0, length)
	var dir := to - from
	_charge_telegraph.rotation.y = atan2(-dir.x, -dir.y)
	_charge_telegraph.visible = true


func _on_boss_state_changed(state: String) -> void:
	if state != "charge_warn" and state != "charge":
		_charge_telegraph.visible = false
	if state == "charge":
		_camera.add_trauma(0.2)


func _on_shockwave_warned(pos: Vector2) -> void:
	_shockwave_ring.position = Vector3(pos.x, 0.07, pos.y)
	_shockwave_ring.visible = true


func _on_shockwave_hit(pos: Vector2) -> void:
	_shockwave_ring.visible = false
	var burst := Juice.make_burst(self, Color(0.6, 0.92, 1.0), 28, 0.28)
	burst.global_position = Vector3(pos.x, 0.5, pos.y)
	burst.restart()
	_camera.add_trauma(0.4)


func _on_phase_changed(_phase: int) -> void:
	_camera.add_trauma(0.6)
	Juice.pop(_boss, Vector3(1.3, 1.25, 1.3), 0.4)
	Juice.float_text(self, _boss.global_position + Vector3(0.0, 5.2, 0.0), "2페이즈! 빙하 분노!", Color(0.6, 0.92, 1.0), 86)


func _on_shield_changed(hp: int, _max_hp: int) -> void:
	_boss_shield.visible = hp > 0
	if hp > 0:
		Juice.pop(_boss_shield, Vector3(1.15, 1.15, 1.15), 0.2)


func _on_shield_broken() -> void:
	_boss_shield.visible = false
	var burst := Juice.make_burst(self, Color(0.55, 0.95, 1.0), 26, 0.25)
	burst.global_position = _boss.global_position + Vector3(0.0, 2.2, 0.0)
	burst.restart()
	_camera.add_trauma(0.45)
	Juice.float_text(self, _boss.global_position + Vector3(0.0, 5.0, 0.0), "방어막 파괴!", Color(0.6, 0.95, 1.0), 84)


func _on_boss_staggered(_duration: float) -> void:
	Juice.pop(_boss, Vector3(1.25, 0.75, 1.25), 0.25)
	Juice.float_text(self, _boss.global_position + Vector3(0.0, 5.0, 0.0), "그로기! 피해 2배!", Color(1.0, 0.88, 0.25), 88)


func _on_crystal_spawned(index: int) -> void:
	var c: Dictionary = raid.crystals[index]
	var mesh_node := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.65
	sm.height = 1.6
	sm.radial_segments = 6
	sm.rings = 2
	var mat := _material(Color(0.55, 0.95, 0.85), false)
	mat.emission_enabled = true
	mat.emission = Color(0.35, 0.95, 0.75)
	mat.emission_energy_multiplier = 1.2
	sm.material = mat
	mesh_node.mesh = sm
	mesh_node.position = Vector3(c.pos.x, 0.9, c.pos.y)
	add_child(mesh_node)
	Juice.pop(mesh_node, Vector3(0.3, 1.6, 0.3), 0.35)
	_crystals[index] = mesh_node
	var beam := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.08
	bm.bottom_radius = 0.08
	bm.height = 1.0
	var bmat := _material(Color(0.45, 1.0, 0.8, 0.55), true)
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.material = bmat
	beam.mesh = bm
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	_crystal_beams[index] = beam


func _on_crystal_killed(index: int) -> void:
	if _crystals.has(index):
		var node: Node3D = _crystals[index]
		_crystals.erase(index)
		var burst := Juice.make_burst(self, Color(0.45, 1.0, 0.82), 18, 0.22)
		burst.global_position = node.global_position
		burst.restart()
		node.queue_free()
	if _crystal_beams.has(index):
		_crystal_beams[index].queue_free()
		_crystal_beams.erase(index)


static func _sync_beam(beam: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var dist := a.distance_to(b)
	if dist < 0.05:
		return
	beam.look_at_from_position((a + b) * 0.5, b, Vector3.UP)
	beam.rotate_object_local(Vector3.RIGHT, -PI / 2.0)
	beam.scale = Vector3(1.0, dist, 1.0)


## 흰 섬광 속에서 플레이어 몸을 sim이 정한 자리로 옮기고 카메라를 붙인다.
func _teleport() -> void:
	_flash.color.a = 1.0
	create_tween().tween_property(_flash, "color:a", 0.0, 0.6)
	_player.position = Vector3(sim.player.pos.x, 0.0, sim.player.pos.y)
	_camera.snap()


func _on_shot(from: Vector2, to: Vector2, weapon: String) -> void:
	var look: Array = SHOT_LOOK.get(weapon, SHOT_LOOK.harpoon)
	var bolt := MeshInstance3D.new()
	var mesh: Mesh
	if weapon == "cannon":
		mesh = SphereMesh.new()
		mesh.radius = look[1]
		mesh.height = look[1] * 2.0
	else:
		mesh = CylinderMesh.new()
		mesh.top_radius = look[1]
		mesh.bottom_radius = look[1]
		mesh.height = 0.8
	mesh.material = _material(look[0], true)
	bolt.mesh = mesh
	add_child(bolt)
	var a := Vector3(from.x, 0.9, from.y)
	var b := Vector3(to.x, 0.9, to.y)
	bolt.look_at_from_position(a, b, Vector3.UP)
	if weapon != "cannon":
		bolt.rotate_object_local(Vector3.RIGHT, -PI / 2.0)
	var tween := bolt.create_tween()
	tween.tween_property(bolt, "global_position", b, 0.12 if weapon != "cannon" else 0.3)
	tween.tween_callback(func() -> void:
		if weapon == "cannon":
			var burst := Juice.make_burst(self, look[0], 18, 0.25)
			burst.global_position = b
			burst.restart()
			_camera.add_trauma(0.35)
		bolt.queue_free())


func _on_slam_warned(index: int) -> void:
	var s: Dictionary = raid.slams[index]
	var disc := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 1.0
	mesh.bottom_radius = 1.0
	mesh.height = 0.04
	mesh.material = _material(SLAM_COLOR, true)
	disc.mesh = mesh
	disc.position = Vector3(s.pos.x, 0.05, s.pos.y)
	disc.scale = Vector3(0.01, 1.0, 0.01)
	add_child(disc)
	_slams[index] = disc


func _on_slammed(index: int) -> void:
	if not _slams.has(index):
		return
	var disc: Node3D = _slams[index]
	_slams.erase(index)
	var burst := Juice.make_burst(self, Color(0.9, 0.95, 1.0), 16, 0.22)
	burst.global_position = disc.global_position + Vector3(0.0, 0.3, 0.0)
	burst.restart()
	_camera.add_trauma(0.3)
	Juice.pop(_boss, Vector3(1.2, 0.8, 1.2), 0.2)
	var tween := disc.create_tween()
	tween.tween_property(disc, "scale:y", 6.0, 0.08)
	tween.tween_property(disc, "scale", Vector3(0.01, 1.0, 0.01), 0.2)
	tween.tween_callback(disc.queue_free)


func _on_minion_spawned(index: int) -> void:
	var bear := _make_bear(MINION_SCALE, MINION_FUR)
	var m: Dictionary = raid.minions[index]
	bear.position = Vector3(m.pos.x, 0.0, m.pos.y)
	Juice.pop(bear, Vector3(0.3, 1.6, 0.3), 0.35)
	_minions[index] = bear


func _on_minion_killed(index: int) -> void:
	if not _minions.has(index):
		return
	var bear: Node3D = _minions[index]
	_minions.erase(index)
	var tween := bear.create_tween()
	tween.tween_property(bear.get_node("Body"), "rotation:z", PI / 2.0, 0.25)
	tween.tween_property(bear, "scale", Vector3(1.0, 0.01, 1.0), 0.25)
	tween.tween_callback(bear.queue_free)


## 북극곰 모델을 스크립트 없이 꺼내 크기와 털색을 바꾼다(움직임은 이 화면이 직접 맞춘다).
func _make_bear(size: float, fur: Color) -> Node3D:
	var bear: Node3D = BearScene.instantiate()
	bear.set_script(null)
	BearView.add_model(bear.get_node("Body"), fur)
	bear.get_node("Body").scale = Vector3.ONE * size
	bear.get_node("HpBar").visible = size >= BOSS_SCALE
	add_child(bear)
	return bear


## 그래픽 단계가 바뀌면 보스와 졸개 곰 모델을 다시 붙인다(graphics.gd가 부른다).
func refresh_models() -> void:
	if _boss:
		_swap_bear(_boss_body, BOSS_FUR)
	for bear: Node3D in _minions.values():
		_swap_bear(bear.get_node("Body"), MINION_FUR)


static func _swap_bear(body: Node3D, fur: Color) -> void:
	body.get_node("Model").free()
	BearView.add_model(body, fur)


func _sync_bear(bear: Node3D, body: Node3D, pos: Vector2, delta: float) -> void:
	var target := Vector3(pos.x, 0.0, pos.y)
	var step := target - bear.position
	var moving := step.length() > 0.001
	if moving:
		body.rotation.y = atan2(-step.x, -step.z)
	bear.position = target
	_walk = _walk + delta * 7.0 if moving else 0.0
	var swing := sin(_walk) * 0.45 if moving else 0.0
	BearView.swing_legs(body, swing)


func _add_crown(body: Node3D) -> void:
	var material := _material(CROWN_COLOR, true)
	material.emission_enabled = true
	material.emission = Color(0.4, 0.8, 1.0)
	for k in 5:
		var spike := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.0
		mesh.bottom_radius = 0.07
		mesh.height = 0.3 + 0.12 * (2 - absi(k - 2))
		mesh.material = material
		spike.mesh = mesh
		spike.position = Vector3(-0.24 + k * 0.12, 1.5, -1.0)  # 곰 모델 머리 꼭대기(높이 1.37, 앞 0.96) 위
		body.add_child(spike)


func _build_portal() -> void:
	var root := Node3D.new()
	root.position = Vector3(raid.portal_pos.x, 0.0, raid.portal_pos.y)
	add_child(root)
	var base := MeshInstance3D.new()
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 1.3
	base_mesh.bottom_radius = 1.3
	base_mesh.height = 0.04
	base_mesh.material = _material(Color(0.2, 0.35, 0.55, 0.8), true)
	base.mesh = base_mesh
	base.position.y = 0.02
	root.add_child(base)
	_portal_fill = MeshInstance3D.new()
	var fill_mesh := CylinderMesh.new()
	fill_mesh.top_radius = 1.3
	fill_mesh.bottom_radius = 1.3
	fill_mesh.height = 0.05
	fill_mesh.material = _material(PORTAL_COLOR, true)
	_portal_fill.mesh = fill_mesh
	_portal_fill.position.y = 0.03
	root.add_child(_portal_fill)
	var ice := _material(Color(0.6, 0.88, 1.0, 0.7), true)
	for side in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var mesh := PrismMesh.new()
		mesh.size = Vector3(0.5, 2.6, 0.5)
		mesh.material = ice
		post.mesh = mesh
		post.position = Vector3(side * 1.3, 1.3, -0.6)
		root.add_child(post)
	var top := MeshInstance3D.new()
	var top_mesh := BoxMesh.new()
	top_mesh.size = Vector3(3.2, 0.35, 0.5)
	top_mesh.material = ice
	top.mesh = top_mesh
	top.position = Vector3(0.0, 2.55, -0.6)
	root.add_child(top)
	_portal_label = Label3D.new()
	_portal_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_portal_label.no_depth_test = true
	_portal_label.font_size = 54
	_portal_label.outline_size = 18
	_portal_label.outline_modulate = Color(0.06, 0.1, 0.18)
	_portal_label.position.y = 3.2
	root.add_child(_portal_label)


func _build_arena() -> void:
	var floor := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = raid.arena_radius + 1.5
	mesh.bottom_radius = raid.arena_radius + 1.5
	mesh.height = 0.06
	mesh.material = _material(FLOOR_COLOR, false)
	floor.mesh = mesh
	floor.position = Vector3(raid.arena_center.x, 0.03, raid.arena_center.y)
	add_child(floor)
	var ice := _material(Color(0.55, 0.8, 1.0, 0.85), true)
	for k in PILLARS:
		var pillar := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(1.2, 3.5 + (k % 3) * 1.2, 1.2)
		pm.material = ice
		pillar.mesh = pm
		var at := raid.arena_center + Vector2.from_angle(TAU * k / PILLARS) * (raid.arena_radius + 2.0)
		pillar.position = Vector3(at.x, pm.size.y / 2.0, at.y)
		add_child(pillar)


static func _material(color: Color, transparent: bool) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if transparent:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material
