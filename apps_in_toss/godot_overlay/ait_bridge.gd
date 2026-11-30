extends Node
## 앱인토스(Apps in Toss) 웹 프레임워크 v3 브릿지 오토로드.
## apps_in_toss 빌드 스테이징 단계에서만 주입되며 원본 게임 파일은 수정하지 않는다.
## - 사운드 On/Off 토글 및 백그라운드 즉시 음소거/포그라운드 복귀
## - Safe Area 및 토스 상단 닫기 버튼 여백 계산
## - 햅틱 피드백(Device.triggerHaptic)
## - Toss Storage 저장소 동기화(기록·설정·이어하기 데이터)
## - 토스 게임센터 리더보드 연동(Game.setLeaderboardScore / Game.openLeaderboard)
## - 시스템 뒤로가기(backEvent) 및 미니앱 종료(Screen.close)

signal mute_changed(muted: bool)
signal safe_area_changed
signal backgrounded
signal foregrounded
signal back_pressed

const AUDIO_PATH := "user://frost_audio.json"
const HAPTIC_MIN_GAP_MS := 45
## 토스 네이티브 상단 우측(더보기 + 닫기 X) 버튼 영역 회피용 기본 여백(UI 픽셀)
const TOSS_TOP_RIGHT_CLEARANCE := 112.0

var muted := false
var _bg_muted := false
var _is_toss := false
var _has_leaderboard := false
var _age_rating := "전체이용가"
var _age_rating_code := ""
var _last_haptic_ms := 0

var safe_top := 0.0
var safe_bottom := 0.0
var safe_left := 0.0
var safe_right := 0.0

var _js_bridge: JavaScriptObject = null
var _cb_visibility: JavaScriptObject = null
var _cb_safe_area: JavaScriptObject = null
var _cb_back: JavaScriptObject = null
var _cb_mute: JavaScriptObject = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_audio_pref()
	if OS.has_feature("web"):
		_setup_web_bridge()
	_apply_audio_mute()
	get_viewport().size_changed.connect(_refresh_safe_area)


func _setup_web_bridge() -> void:
	var win := JavaScriptBridge.get_interface("window")
	if win == null:
		return
	var bridge: Variant = win.__AIT_BRIDGE__
	if not bridge is JavaScriptObject:
		return
	_js_bridge = bridge
	_is_toss = bool(_js_bridge.isTossEnv())
	_has_leaderboard = bool(_js_bridge.hasLeaderboard())
	var rating_str: Variant = _js_bridge.getAgeRating()
	if rating_str is String and not rating_str.is_empty():
		_age_rating = rating_str
	var rating_code: Variant = _js_bridge.getAgeRatingCode()
	if rating_code is String:
		_age_rating_code = rating_code

	_hydrate_from_toss_storage()
	_refresh_safe_area()

	_cb_visibility = JavaScriptBridge.create_callback(_on_js_visibility)
	_cb_safe_area = JavaScriptBridge.create_callback(_on_js_safe_area)
	_cb_back = JavaScriptBridge.create_callback(_on_js_back)
	_cb_mute = JavaScriptBridge.create_callback(_on_js_mute)
	_js_bridge.registerGodotCallbacks(_cb_visibility, _cb_safe_area, _cb_back, _cb_mute)
	_js_bridge.setUserMuted(muted)
	_js_bridge.notifyGameReady()


func is_toss() -> bool:
	return _is_toss


func has_leaderboard() -> bool:
	return _has_leaderboard


func age_rating() -> String:
	return _age_rating


func age_rating_code() -> String:
	return _age_rating_code


func top_right_clearance() -> float:
	return TOSS_TOP_RIGHT_CLEARANCE if _is_toss else 0.0


func set_muted(value: bool) -> void:
	if muted == value:
		return
	muted = value
	_apply_audio_mute()
	_save_audio_pref()
	if _js_bridge != null:
		_js_bridge.setUserMuted(muted)
	mute_changed.emit(muted)


func toggle_muted() -> bool:
	set_muted(not muted)
	return muted


func _apply_audio_mute() -> void:
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, muted or _bg_muted)


func _on_js_visibility(args: Array) -> void:
	var hidden := bool(args[0]) if args.size() > 0 else false
	_set_background_state(hidden)


func _set_background_state(hidden: bool) -> void:
	if _bg_muted == hidden:
		return
	_bg_muted = hidden
	_apply_audio_mute()
	if hidden:
		backgrounded.emit()
	else:
		foregrounded.emit()


func _on_js_safe_area(_args: Array) -> void:
	_refresh_safe_area()


func _on_js_back(_args: Array) -> void:
	back_pressed.emit()


func _on_js_mute(args: Array) -> void:
	if args.size() > 0:
		set_muted(bool(args[0]))


func _refresh_safe_area() -> void:
	if _js_bridge == null:
		return
	var raw: Variant = _js_bridge.getSafeAreaJson()
	if not raw is String or raw.is_empty():
		return
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		return
	var css_w := maxf(float(parsed.get("viewportWidth", 1.0)), 1.0)
	var css_h := maxf(float(parsed.get("viewportHeight", 1.0)), 1.0)
	var vp_size := get_viewport().get_visible_rect().size
	var scale_x := vp_size.x / css_w if vp_size.x > 0.0 else 1.0
	var scale_y := vp_size.y / css_h if vp_size.y > 0.0 else 1.0
	safe_top = maxf(0.0, float(parsed.get("top", 0.0)) * scale_y)
	safe_bottom = maxf(0.0, float(parsed.get("bottom", 0.0)) * scale_y)
	safe_left = maxf(0.0, float(parsed.get("left", 0.0)) * scale_x)
	safe_right = maxf(0.0, float(parsed.get("right", 0.0)) * scale_x)
	safe_area_changed.emit()


func haptic(kind: String) -> void:
	if _js_bridge == null:
		return
	var now := Time.get_ticks_msec()
	if now - _last_haptic_ms < HAPTIC_MIN_GAP_MS:
		return
	_last_haptic_ms = now
	_js_bridge.haptic(kind)


func submit_clear_time(seconds: float) -> void:
	if _js_bridge != null:
		_js_bridge.submitClearTime(seconds)


func open_leaderboard() -> void:
	if _js_bridge != null:
		_js_bridge.openLeaderboard()


func close_app() -> void:
	if _js_bridge != null:
		_js_bridge.closeApp()
	elif not OS.has_feature("web"):
		get_tree().quit()


func sync_storage_text(key: String, value: String) -> void:
	if _js_bridge != null:
		_js_bridge.setStorageItem(key, value)


func remove_storage_key(key: String) -> void:
	if _js_bridge != null:
		_js_bridge.removeStorageItem(key)


func sync_save_file(path: String) -> void:
	if _js_bridge == null or not FileAccess.file_exists(path):
		return
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return
	_js_bridge.setStorageItem("save_b64_" + GameData.stage, Marshalls.raw_to_base64(bytes))


func delete_save_file() -> void:
	remove_storage_key("save_b64_" + GameData.stage)


func sync_records_file(path: String) -> void:
	if _js_bridge == null or not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file:
		_js_bridge.setStorageItem("records_" + GameData.stage, file.get_as_text())


func _hydrate_from_toss_storage() -> void:
	if _js_bridge == null:
		return
	var raw: Variant = _js_bridge.getInitialStorageJson()
	if not raw is String or raw.is_empty():
		return
	var data: Variant = JSON.parse_string(raw)
	if not data is Dictionary:
		return
	var audio_raw: String = str(data.get("frost_audio", ""))
	if not audio_raw.is_empty() and not FileAccess.file_exists(AUDIO_PATH):
		var audio_parsed: Variant = JSON.parse_string(audio_raw)
		if audio_parsed is Dictionary:
			muted = bool(audio_parsed.get("muted", false))
			_save_audio_pref()
	var records_key := "records_" + GameData.stage
	var records_path := "user://%s_records.json" % GameData.stage
	var records_raw: String = str(data.get(records_key, ""))
	if not records_raw.is_empty() and not FileAccess.file_exists(records_path):
		var rf := FileAccess.open(records_path, FileAccess.WRITE)
		if rf:
			rf.store_string(records_raw)
	var save_key := "save_b64_" + GameData.stage
	var save_path := "user://%s_save.dat" % GameData.stage
	var save_b64: String = str(data.get(save_key, ""))
	if not save_b64.is_empty() and not FileAccess.file_exists(save_path):
		var raw_bytes := Marshalls.base64_to_raw(save_b64)
		if not raw_bytes.is_empty():
			var sf := FileAccess.open(save_path, FileAccess.WRITE)
			if sf:
				sf.store_buffer(raw_bytes)


func _load_audio_pref() -> void:
	if not FileAccess.file_exists(AUDIO_PATH):
		return
	var file := FileAccess.open(AUDIO_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		muted = bool(parsed.get("muted", false))


func _save_audio_pref() -> void:
	var payload := JSON.stringify({"muted": muted})
	var file := FileAccess.open(AUDIO_PATH, FileAccess.WRITE)
	if file:
		file.store_string(payload)
	sync_storage_text("frost_audio", payload)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_set_background_state(true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_set_background_state(false)
