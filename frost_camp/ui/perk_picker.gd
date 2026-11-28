extends CanvasLayer
## 모닥불 단계 달성 시 뜨는 3택 1 캠프 특전 선택 모달.
## 게임 시간·이동·습격을 잠시 멈추고, 클릭/터치 또는 숫자 키 1·2·3으로 1장을 고른다.

signal picked(perk_id: String)

const UiStyle := preload("res://frost_camp/ui/ui_style.gd")
const ICON_DIR := "res://frost_camp/assets/icons/"
const INPUT_GUARD := 0.25

const TAG_STYLE := {
	"경제": [Color(1.0, 0.84, 0.3), "shoppingCart"],
	"플레이어": [Color(1.0, 0.62, 0.35), "larger"],
	"자동화": [Color(0.55, 0.9, 1.0), "multiplayer"],
	"전투": [Color(1.0, 0.45, 0.4), "target"],
	"방어": [Color(0.58, 0.85, 1.0), "wrench"],
	"생존": [Color(0.55, 1.0, 0.72), "star"],
}

var _options: Array = []
var _guard_left := 0.0
var _panel: Control


func _ready() -> void:
	layer = 8


func setup(tier: int, options: Array, perk_texts: Dictionary) -> void:
	_options = options
	_guard_left = INPUT_GUARD
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.03, 0.06, 0.12, 0.72)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 22)
	root.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(root)
	_panel = root

	var title := UiStyle.label("모닥불 %d단계 달성!  캠프 특전 선택" % tier, 40, UiStyle.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)

	var sub := UiStyle.label(
		"카드를 터치해 1가지를 고르자" if UiStyle.is_touch() else "클릭 또는 1 · 2 · 3 키로 1가지를 고르자",
		22, Color(0.84, 0.9, 1.0))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(sub)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(row)

	for i in options.size():
		var spec: Dictionary = options[i]
		var id: String = str(spec.id)
		var info: Dictionary = perk_texts.get(id, {"name": id, "tag": "특전", "desc": ""})
		row.add_child(_build_card(i, id, info))

	root.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(root, "modulate:a", 1.0, 0.22)


func _process(delta: float) -> void:
	if _guard_left > 0.0:
		_guard_left = maxf(_guard_left - delta, 0.0)


func _unhandled_key_input(event: InputEvent) -> void:
	if _guard_left > 0.0 or not (event is InputEventKey) or not event.pressed:
		return
	var map := {KEY_1: 0, KEY_2: 1, KEY_3: 2}
	if map.has(event.keycode):
		var idx: int = map[event.keycode]
		if idx < _options.size():
			get_viewport().set_input_as_handled()
			_choose(str(_options[idx].id))


func _build_card(index: int, id: String, info: Dictionary) -> PanelContainer:
	var tag: String = str(info.get("tag", "특전"))
	var look: Array = TAG_STYLE.get(tag, [UiStyle.ICE, "star"])
	var accent: Color = look[0]
	var icon_name: String = look[1]

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(300, 340)
	var style := UiStyle.panel(20, 22.0)
	style.border_color = accent
	style.set_border_width_all(3)
	card.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vbox)

	var tag_label := UiStyle.label(tag, 20, accent)
	tag_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(tag_label)

	var icon := TextureRect.new()
	icon.texture = load(ICON_DIR + icon_name + ".png")
	icon.custom_minimum_size = Vector2(56, 56)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.modulate = accent
	vbox.add_child(icon)

	var name_label := UiStyle.label(str(info.get("name", id)), 30, Color.WHITE)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(name_label)

	var desc := UiStyle.label(str(info.get("desc", "")), 22, Color(0.88, 0.94, 1.0))
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(248, 96)
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(desc)

	var btn := Button.new()
	btn.text = "선택" if UiStyle.is_touch() else "%d  선택" % (index + 1)
	btn.custom_minimum_size = Vector2(180, 52)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UiStyle.style_button(btn, 24)
	btn.pressed.connect(func() -> void:
		if _guard_left <= 0.0:
			_choose(id))
	vbox.add_child(btn)
	return card


func _choose(perk_id: String) -> void:
	picked.emit(perk_id)
	queue_free()
