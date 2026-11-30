extends CanvasLayer
## 앱인토스용 게임 정보·등급·오픈소스 및 에셋 라이선스 크레딧 모달.
## 외부 링크를 포함하지 않으며(앱인토스 정책 준수), 모든 라이선스 출처를 표시한다.

signal closed

const UiStyle := preload("res://frost_camp/ui/ui_style.gd")


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.06, 0.12, 0.72)
	root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel(22, 28.0))
	panel.custom_minimum_size = Vector2(680, 420)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)

	var title := UiStyle.label("게임 정보 및 라이선스", 34, UiStyle.ICE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(620, 270)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)

	var version := str(ProjectSettings.get_setting("application/config/version", "0.9.6"))
	var rating := AitBridge.age_rating()
	var rating_code := AitBridge.age_rating_code()
	var rating_line := "이용등급: %s" % rating
	if not rating_code.is_empty():
		rating_line += " (%s)" % rating_code

	var lines := PackedStringArray([
		"얼음 위의 작은 상점 (FrostCamp) v%s" % version,
		rating_line,
		"",
		"[엔진]",
		"- Godot Engine 4.7 (MIT License)",
		"",
		"[폰트]",
		"- Jua (Copyright 2018 The Jua Project Authors, SIL Open Font License 1.1)",
		"",
		"[3D 모델 / 효과음 / 아이콘]",
		"- Kenney Assets (Mini Characters, Nature Kit, Survival Kit, Pirate Kit, Impact/Interface/RPG Audio, Music Jingles, Game Icons) - CC0 1.0",
		"- Wintery loop (Emma_MA) - CC0 1.0",
		"- 일부 캐릭터/동물/포탑/도구 3D 모델: Meshy AI 제작 (CC BY 4.0 Attribution)",
	])

	var body := UiStyle.label("\n".join(lines), 20, Color(0.9, 0.94, 1.0))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(590, 0)
	scroll.add_child(body)

	var close_btn := Button.new()
	close_btn.text = "닫기"
	close_btn.custom_minimum_size = Vector2(220, 56)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UiStyle.style_button(close_btn, 26)
	close_btn.pressed.connect(_close)
	box.add_child(close_btn)
	close_btn.grab_focus.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	closed.emit()
	queue_free()
