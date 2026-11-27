extends Node
## 그래픽 품질 상·중·하. 사양이 낮은 기기에서도 돌아가게 단계별로 모델과 효과를 조절한다.
## - 상: 고폴리 모델, MSAA 2x, 부드러운 그림자(40m, 2048), 눈 400, 3D 해상도 1.0.
## - 중: 일꾼·손님·곰·포탑은 저폴리 모델(주인공·가방은 원래 모델), 그림자 32m, 눈 240, 3D 해상도 최대 1080p.
## - 하: 전체 저폴리 모델, 딱딱한 그림자(20m, 1024), 일꾼·손님·곰 그림자 끄기, 모닥불 동적 불빛 끄기, 눈 100, 3D 해상도 최대 720p(0.75 이하).
##   (이 렌더러에서는 해 그림자를 아예 끄면 화면이 회색으로 어두워져서 해 그림자는 유지한다.)
## 모델을 쓰는 화면은 "graphics_models" 그룹에 들어가 refresh_models()로 단계가 바뀐 것을 받는다.
## 사람이 직접 고른 적이 없으면 플레이 중에도 주기적으로 프레임을 재서, 연속으로 낮으면 한 단계씩 낮춘다.
## 고른 값(또는 저절로 바뀐 값)은 user://에 남아 다음 판에도 쓴다.

signal changed(level: int)
## 프레임이 낮아 저절로 한 단계 낮췄다
signal auto_lowered(level: int)

enum { LOW, MID, HIGH }
const NAMES := ["하", "중", "상"]
const DESCRIPTIONS := [
	"저폴리 · 그림자·효과 최소화 · 저사양 권장",
	"균형 잡힌 모델과 그림자 · 기본 권장",
	"고화질 모델 · 선명한 윤곽 · 부드러운 그림자",
]
const PATH := "user://frost_settings.json"
const GROUP := "graphics_models"
## 시작(또는 단계 변경) 뒤 이만큼 실제 시간이 지난 뒤부터 CHECK_TIME초 단위로 프레임을 잰다
const CHECK_DELAY := 3.0
const CHECK_TIME := 5.0
## 평균 프레임이 이보다 낮은 구간이 LOW_STREAK번 이어지면 한 단계 낮춘다
const LOW_FPS := 35.0
const LOW_STREAK := 2
## 한 프레임 실제 간격이 이보다 길면 창 전환·멈춤으로 보고 구간 측정을 다시 시작한다
const MAX_FRAME_GAP := 1.0
const SNOW_AMOUNTS := [100, 240, 400]
const LOW_3D_SCALE := 0.75
const MIN_3D_SCALE := 0.5
## 단계별 3D 내부 해상도 세로 상한(px). 0이면 제한 없음.
const SCALE_CAPS := [720.0, 1080.0, 0.0]
const SHADOW_DISTANCES := [20.0, 32.0, 40.0]
const SHADOW_MAPS := [1024, 2048, 2048]
const SHADOW_FILTERS := [
	RenderingServer.SHADOW_QUALITY_HARD,
	RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
	RenderingServer.SHADOW_QUALITY_SOFT_LOW,
]
const MSAA_MODES := [Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED, Viewport.MSAA_2X]

## 지금 단계. 모델을 고르는 화면이 model()로 읽는다.
static var level := MID

var _main: Node3D
## 사람이 메뉴에서 직접 고른 적이 있으면 true(자동 하향을 멈춘다)
var _manual := false
var _ready_at := 0
var _frames := 0
var _check_start := 0
var _last_tick := 0
var _low_streak := 0


static func is_low() -> bool:
	return level == LOW


## 노드 아래 모든 메시의 그림자 캐스팅을 켜거나 끈다.
static func set_cast_shadow(root: Node, cast: bool) -> void:
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = mode


## 지금 단계에서 쓸 모델 경로. lead는 주인공처럼 하나뿐인 모델로, "하"에서만 저폴리로 바꾼다.
static func model(path: String, lead: bool = false) -> String:
	var low: Dictionary = GameData.theme().get("low", {})
	if not low.has(path) or level == HIGH or (level == MID and lead):
		return path
	return low[path]


func setup(main: Node3D) -> void:
	_main = main
	_main.get_viewport().size_changed.connect(_apply_scale)
	var saved := _read()
	_manual = saved.get("manual", false)
	# 예전 설정(보통/낮음)은 중/하로 읽는다.
	var saved_level: int = saved.get("level", LOW if saved.get("low", false) else MID)
	_apply(clampi(saved_level, LOW, HIGH))


func set_level(value: int) -> void:
	_manual = true
	_reset_monitor()
	_apply(value)
	_write()


func _apply(value: int) -> void:
	var models_changed := value != level
	level = value
	var sun: DirectionalLight3D = _main.get_node("Sun")
	sun.directional_shadow_max_distance = SHADOW_DISTANCES[level]
	RenderingServer.directional_shadow_atlas_set_size(SHADOW_MAPS[level], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(SHADOW_FILTERS[level] as RenderingServer.ShadowQuality)
	var snow: CPUParticles3D = _main.get_node("Snow")
	snow.amount = SNOW_AMOUNTS[level]
	_main.get_viewport().msaa_3d = MSAA_MODES[level] as Viewport.MSAA
	_apply_scale()
	if models_changed:
		get_tree().call_group(GROUP, "refresh_models")
	changed.emit(level)


## 고해상도·배율 화면에서도 목표 세로 픽셀 상한을 넘지 않게 3D 해상도 스케일을 맞춘다.
func _apply_scale() -> void:
	if _main == null:
		return
	var viewport := _main.get_viewport()
	var base: float = LOW_3D_SCALE if level == LOW else 1.0
	var cap: float = SCALE_CAPS[level]
	var height := float(viewport.get_visible_rect().size.y)
	if cap > 0.0 and height > 0.0:
		base = clampf(minf(base, cap / height), MIN_3D_SCALE, 1.0)
	viewport.scaling_3d_scale = base


func _process(_delta: float) -> void:
	if _manual or level <= LOW or not _main.started or get_tree().paused:
		_reset_window()
		return
	var now := Time.get_ticks_msec()
	if _ready_at == 0:
		_ready_at = now + int(CHECK_DELAY * 1000.0)
	if now < _ready_at:
		return
	if _last_tick > 0 and (now - _last_tick) / 1000.0 > MAX_FRAME_GAP:
		_reset_window()
	_last_tick = now
	if _frames == 0:
		_check_start = now
	_frames += 1
	var elapsed := (now - _check_start) / 1000.0
	if elapsed < CHECK_TIME:
		return
	var fps := _frames / elapsed
	_frames = 0
	_check_start = now
	if fps < LOW_FPS:
		_low_streak += 1
		if _low_streak >= LOW_STREAK:
			_apply(level - 1)
			_write()
			_reset_monitor()
			auto_lowered.emit(level)
	else:
		_low_streak = 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_reset_window()


func _reset_window() -> void:
	_frames = 0
	_check_start = 0
	_last_tick = 0


func _reset_monitor() -> void:
	_reset_window()
	_low_streak = 0
	_ready_at = 0


func _read() -> Dictionary:
	if not FileAccess.file_exists(PATH):
		return {}
	var file := FileAccess.open(PATH, FileAccess.READ)
	var data: Variant = JSON.parse_string(file.get_as_text()) if file else null
	return data if data is Dictionary else {}


func _write() -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({"level": level, "manual": _manual}))
