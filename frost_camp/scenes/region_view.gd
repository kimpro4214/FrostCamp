extends Node3D
## 지역 울타리. sim.regions의 사각형 둘레에 바위 벽을 세우고, 입구에는 얼음벽을 둔다.
## 지역을 사면 얼음벽이 사라진다. 확장 땅(open)은 나무 울타리를 두르고, 사면 울타리가 모두 땅속으로 꺼진다.

const WALL_HEIGHT := 1.6
const WALL_THICKNESS := 0.6
const GATE_WIDTH := 3.0
const FenceModel := preload("res://frost_camp/assets/models/survival/fence.glb")
## 울타리 모델 한 칸은 폭 0.5m다. 이만큼 키워 한 칸을 1.5m로 쓴다.
const FENCE_SCALE := 3.0
const FENCE_STEP := 1.5
const SINK_TIME := 0.6

var sim: FrostSim
var region_name: String
var _ice: Node3D
var _open := false
var _walls: Array[StaticBody3D] = []

@onready var _rock_material: StandardMaterial3D = $Templates/Rock.material_override
@onready var _ice_template: Node3D = $Templates/Ice


func setup(frost_sim: FrostSim, name_in_sim: String) -> void:
	sim = frost_sim
	region_name = name_in_sim
	var rect: Rect2 = sim.regions[region_name].rect
	var gate: Vector2 = sim.regions[region_name].gate
	_open = sim.regions[region_name].open
	var corners := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
	# 입구(얼음벽)와, 늘 뚫려 있는 통로(openings, 예: 항구의 부두 자리) 자리는 벽을 비운다.
	var gaps: Array = [gate] + sim.regions[region_name].openings
	for i in 4:
		_build_edge(corners[i], corners[(i + 1) % 4], gaps)
	_ice = _ice_template.duplicate()
	_ice.visible = true
	add_child(_ice)
	var along_x := is_equal_approx(gate.y, rect.position.y) or is_equal_approx(gate.y, rect.end.y)
	_ice.position = Vector3(gate.x, 0.0, gate.y)
	_ice.rotation.y = 0.0 if along_x else PI / 2.0
	# 템플릿의 얼음벽 충돌체가 원점에 남지 않게(길찾기 메시에도 잡히지 않게) 바로 떼어 낸다.
	var templates := $Templates
	remove_child(templates)
	templates.queue_free()
	sim.zone_purchased.connect(_on_zone_purchased)
	_on_zone_purchased("", 0)  # 이어하기: 이미 산 지역이면 바로 연다.


## 구매 즉시 얼음벽을 떼어 내야 메인 씬이 다시 굽는 길찾기 메시에 입구가 열린다.
func _on_zone_purchased(_id: String, _level: int) -> void:
	if _ice and sim.unlocked.has(region_name):
		remove_child(_ice)
		_ice.queue_free()
		_ice = null
		if _open:
			_sink_walls()


## 충돌체는 바로 떼어(길찾기 메시가 다시 구워질 때 길이 열리게) 두고, 겉모습만 땅속으로 꺼뜨린다.
func _sink_walls() -> void:
	for body in _walls:
		for shape in body.find_children("*", "CollisionShape3D", false, false):
			body.remove_child(shape)
			shape.queue_free()
		var tween := body.create_tween()
		tween.tween_property(body, "position:y", body.position.y - WALL_HEIGHT * 1.2, SINK_TIME) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tween.tween_callback(body.queue_free)
	_walls.clear()


## a→b 변 위에 벽을 세운다. 이 변 위에 있는 틈(입구, 통로)마다 GATE_WIDTH만큼 비운다.
func _build_edge(a: Vector2, b: Vector2, gaps: Array) -> void:
	var dir := (b - a).normalized()
	var length := a.distance_to(b)
	var cuts: Array[float] = []
	for gap: Vector2 in gaps:
		var along := (gap - a).dot(dir)
		if absf((gap - a).cross(dir)) < 0.01 and along > 0.0 and along < length:
			cuts.append(along)
	cuts.sort()
	var from := 0.0
	for along in cuts:
		if along - GATE_WIDTH / 2.0 > from:
			_add_wall(a + dir * from, a + dir * (along - GATE_WIDTH / 2.0))
		from = along + GATE_WIDTH / 2.0
	if from < length:
		_add_wall(a + dir * from, b)


func _add_wall(a: Vector2, b: Vector2) -> void:
	var length := a.distance_to(b)
	var center := (a + b) / 2.0
	var size := Vector3(length + WALL_THICKNESS, WALL_HEIGHT, WALL_THICKNESS)
	var body := StaticBody3D.new()
	body.position = Vector3(center.x, WALL_HEIGHT / 2.0, center.y)
	body.rotation.y = -(b - a).angle()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	if _open:
		var count := maxi(ceili(length / FENCE_STEP), 1)
		var step := length / count
		var pieces: Array[Transform3D] = []
		for i in count:
			var fence_basis := Basis.from_scale(Vector3(step / 0.5, FENCE_SCALE, FENCE_SCALE))
			pieces.append(Transform3D(fence_basis, Vector3(-length / 2.0 + (i + 0.5) * step, -WALL_HEIGHT / 2.0, 0.0)))
		var model: Node3D = FenceModel.instantiate()
		for source: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			var local := source.transform
			body.add_child(_multi(source.mesh, pieces.map(func(t: Transform3D) -> Transform3D: return t * local)))
		model.free()
	else:
		var mesh := MeshInstance3D.new()
		mesh.mesh = BoxMesh.new()
		mesh.mesh.size = size
		mesh.material_override = _rock_material
		body.add_child(mesh)
	add_child(body)
	_walls.append(body)


static func _multi(mesh: Mesh, transforms: Array) -> MultiMeshInstance3D:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.instance_count = transforms.size()
	for i in transforms.size():
		multi.set_instance_transform(i, transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multi
	return instance
