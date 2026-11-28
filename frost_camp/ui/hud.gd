extends CanvasLayer
## 화면 위 정보: 왼쪽 위에 둥근 칩(돈, 등짐, 체력 막대, 온기 막대), 가운데 위에 습격 배너, 가운데에 고급 자원 알림.
## 보스 레이드 중에는 습격 배너 대신 곰왕 체력 막대와 남은 용병, 아래쪽에 무기 버튼 3개(1, 2, 3 키)를 띄운다.

const UiStyle := preload("res://frost_camp/ui/ui_style.gd")
const HudIcon := preload("res://frost_camp/ui/hud_icon.gd")
const BasketIcon := preload("res://frost_camp/assets/icons/shoppingBasket.png")
const WarningIcon := preload("res://frost_camp/assets/icons/warning.png")
const TargetIcon := preload("res://frost_camp/assets/icons/target.png")
const StarIcon := preload("res://frost_camp/assets/icons/star.png")
const Records := preload("res://frost_camp/ui/records.gd")
const EMPTY_STAR := Color(0.3, 0.34, 0.45)
const WARNING_COLOR := Color(1.0, 0.45, 0.35)
const CALM_COLOR := Color(0.85, 0.9, 1.0)
const STORM_COLOR := Color(0.75, 0.92, 1.0)
const CLEAR_COLOR := Color(0.5, 1.0, 0.55)
const HP_COLOR := Color(1.0, 0.36, 0.38)
const WARMTH_COLOR := Color(0.45, 0.8, 1.0)
const FROZEN_COLOR := Color(0.6, 0.65, 0.75)
## 방어 성공 문구를 띄워 두는 시간(초)
const CLEAR_SHOW_TIME := 2.5
## 고급 자원 알림 문구
const PREMIUM_TEXT := {"gold_salmon": "황금 연어! +$60", "gem": "보석! +$120"}

var sim: FrostSim
var _money_label: Label
var _stack_label: Label
var _hp_bar: ProgressBar
var _hp_text: Label
var _warmth_bar: ProgressBar
var _warmth_text: Label
var _fire_label: Label
var _storm_label: Label
var _storm_chip: PanelContainer
var _raid_panel: PanelContainer
var _raid_icon: TextureRect
var _raid_label: Label
var _toast: Label
var _clear_left := 0.0
var _raid_ui: Control
var _goal_chip: PanelContainer
var _goal_label: Label
var _core_chip: PanelContainer
var _core_label: Label
var _perk_chip: PanelContainer
var _perk_label: Label
var _perk_texts := {}
## 구매 존 id → 화면 이름(text.json)
var _zone_names := {}
var _boss_title: Label
var _boss_bar: ProgressBar
var _boss_shield_bar: ProgressBar
var _boss_hint: Label
var _merc_label: Label
var _weapon_buttons := {}
var _timer_label: Label
var _timer_stars: Array[TextureRect] = []
const WEAPON_NAMES := {"harpoon": "1  작살총", "spread": "2  산탄 작살", "cannon": "3  얼음 대포"}

@onready var joystick: Control = $Joystick


func setup(frost_sim: FrostSim) -> void:
	sim = frost_sim
	var text_data: Dictionary = GameData.load_json(GameData.path("text"))
	_zone_names = text_data.zones
	_perk_texts = text_data.get("perks", {})
	_build_chips()
	_build_timer()
	_build_raid_banner()
	_build_toast()
	_build_raid_ui()
	sim.cash_collected.connect(func(_stall: int, _amount: int, _agent: SimAgent) -> void: _punch(_money_label))
	sim.raid_warning.connect(func(_wave: int, _pos: Vector2) -> void:
		_punch(_raid_panel)
		if sim.boss_raid.active:
			_show_toast("기지에 북극곰이 몰려온다!"))
	sim.raid_cleared.connect(func(_wave: int) -> void:
		_clear_left = CLEAR_SHOW_TIME
		_punch(_raid_panel))
	sim.blizzard_warning.connect(func() -> void: _show_toast("눈보라가 몰려온다! 모닥불 곁으로"))
	sim.blizzard_ended.connect(func() -> void: _show_toast("눈보라가 그쳤다"))
	sim.premium_found.connect(func(item: String, _pos: Vector2) -> void:
		var label := "황금 연어!" if item == "gold_salmon" else ("보석!" if item == "gem" else item)
		var price := int(sim.balance.items.get(item, {}).get("price", 0))
		_show_toast("%s +$%d" % [label, price] if price > 0 else label))


func _process(delta: float) -> void:
	var player := sim.player
	_money_label.text = "$ %d" % sim.money
	_stack_label.text = "%d / %d" % [player.stack.items.size(), player.stack.capacity]
	_hp_bar.value = player.hp / player.max_hp * 100.0
	_hp_text.text = "기절 %.1f" % player.dazed_left if player.dazed_left > 0.0 else "%d" % ceili(player.hp)
	_warmth_bar.value = player.warmth / player.max_warmth * 100.0
	_set_bar_color(_warmth_bar, WARMTH_COLOR if player.warmth > 0.0 else FROZEN_COLOR)
	_warmth_text.text = "얼었다" if player.warmth <= 0.0 else "%d%%" % ceili(_warmth_bar.value)
	# 모닥불이 저절로 채워지지 않을 때 연료가 떨어져 가면 알린다.
	var fire: Dictionary = sim.heat_sources[0]
	var low: bool = fire.fuel_max > 0.0 and not sim.is_fire_auto(fire) and fire.fuel < fire.fuel_max * 0.3
	_fire_label.visible = low
	if low:
		_fire_label.text = "모닥불이 꺼졌다! 원목을 넣자" if fire.fuel <= 0.0 else "모닥불이 꺼져 간다"
	var storm := sim.blizzard
	_storm_chip.visible = not sim.boss_raid.active and (storm.state == Blizzard.State.WARNING or storm.state == Blizzard.State.ACTIVE)
	if _storm_chip.visible:
		_storm_label.text = ("눈보라 %d초 뒤" if storm.state == Blizzard.State.WARNING else "눈보라! 추위가 빨리 온다 %d") % ceili(storm.time_left)
	_update_timer()
	_update_raid(delta)
	_update_boss_raid()
	_update_goal()


## 왼쪽 위 칩 네 개: 돈, 등짐, 체력, 온기. 그 아래 모닥불 알림 한 줄.
func _build_chips() -> void:
	var column := VBoxContainer.new()
	column.position = Vector2(14, 14)
	column.add_theme_constant_override("separation", 5)
	add_child(column)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	column.add_child(row)
	_money_label = UiStyle.label("$ 0", 30, UiStyle.GOLD)
	_money_label.custom_minimum_size.x = 128
	row.add_child(_chip(HudIcon.new("coin"), [_money_label]))
	var basket := TextureRect.new()
	basket.texture = BasketIcon
	basket.custom_minimum_size = Vector2(34, 34)
	basket.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	basket.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_stack_label = UiStyle.label("0 / 10", 26)
	row.add_child(_chip(basket, [_stack_label]))
	_hp_bar = _bar(HP_COLOR)
	_hp_text = UiStyle.label("10", 22)
	row.add_child(_chip(HudIcon.new("heart"), [_hp_bar, _hp_text]))
	_warmth_bar = _bar(WARMTH_COLOR)
	_warmth_text = UiStyle.label("100%", 22)
	row.add_child(_chip(HudIcon.new("snow"), [_warmth_bar, _warmth_text]))
	var target := TextureRect.new()
	target.texture = TargetIcon
	target.custom_minimum_size = Vector2(26, 26)
	target.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	target.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	target.modulate = UiStyle.GOLD
	_goal_label = UiStyle.label("", 22)
	_goal_chip = _chip(target, [_goal_label])
	_goal_chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_child(_goal_chip)
	_core_label = UiStyle.label("빙하 코어 보유 중", 20, Color(0.55, 0.94, 1.0))
	_core_chip = _chip(HudIcon.new("snow"), [_core_label])
	_core_chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_core_chip.visible = false
	column.add_child(_core_chip)
	var perk_star := TextureRect.new()
	perk_star.texture = StarIcon
	perk_star.custom_minimum_size = Vector2(22, 22)
	perk_star.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	perk_star.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	perk_star.modulate = UiStyle.GOLD
	_perk_label = UiStyle.label("", 19, Color(0.92, 0.95, 1.0))
	_perk_chip = _chip(perk_star, [_perk_label])
	_perk_chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_perk_chip.visible = false
	column.add_child(_perk_chip)
	_fire_label = UiStyle.label("", 24, Color(1.0, 0.6, 0.3))
	_fire_label.visible = false
	column.add_child(_fire_label)
	_storm_label = UiStyle.label("", 22, STORM_COLOR)
	_storm_chip = _chip(HudIcon.new("snow"), [_storm_label])
	_storm_chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_storm_chip.visible = false
	column.add_child(_storm_chip)


## 오른쪽 위(일시정지 버튼 아래) 탈출 타이머: 지금 탈출하면 받을 별, 흐른 시간, 그 별을 지키는 마감 시각.
func _build_timer() -> void:
	var stars := HBoxContainer.new()
	stars.add_theme_constant_override("separation", 2)
	for i in 3:
		var star := TextureRect.new()
		star.texture = StarIcon
		star.custom_minimum_size = Vector2(26, 26)
		star.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		star.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		stars.add_child(star)
		_timer_stars.append(star)
	_timer_label = UiStyle.label("0:00", 26)
	var chip := _chip(stars, [_timer_label])
	chip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	chip.offset_top = 84.0
	chip.offset_right = -16.0
	chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(chip)


func _update_timer() -> void:
	var stars := sim.star_count()
	for i in _timer_stars.size():
		_timer_stars[i].modulate = UiStyle.GOLD if i < stars else EMPTY_STAR
	var deadline := sim.star_deadline()
	_timer_label.text = Records.format_time(sim.time)
	if deadline >= 0.0:
		_timer_label.text += " / " + Records.format_time(deadline)


func _chip(icon: Control, parts: Array) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", UiStyle.panel(22, 8.0))
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	chip.add_child(box)
	box.add_child(icon)
	for part in parts:
		part.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(part)
	return chip


func _bar(color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(100, 16)
	bar.show_percentage = false
	bar.value = 100.0
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.03, 0.05, 0.1, 0.9)
	back.set_corner_radius_all(8)
	bar.add_theme_stylebox_override("background", back)
	_set_bar_color(bar, color)
	return bar


func _set_bar_color(bar: ProgressBar, color: Color) -> void:
	var fill := bar.get_theme_stylebox("fill") as StyleBoxFlat
	if fill == null or fill.bg_color != color:
		fill = StyleBoxFlat.new()
		fill.bg_color = color
		fill.set_corner_radius_all(8)
		bar.add_theme_stylebox_override("fill", fill)


func _build_raid_banner() -> void:
	_raid_panel = PanelContainer.new()
	_raid_panel.add_theme_stylebox_override("panel", UiStyle.panel(18, 8.0))
	_raid_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_raid_panel.offset_top = 80.0
	_raid_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_raid_panel)
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_raid_panel.add_child(box)
	_raid_icon = TextureRect.new()
	_raid_icon.texture = WarningIcon
	_raid_icon.custom_minimum_size = Vector2(30, 30)
	_raid_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_raid_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.add_child(_raid_icon)
	_raid_label = UiStyle.label("", 26)
	box.add_child(_raid_label)


func _build_toast() -> void:
	_toast = UiStyle.label("", 44, Color(1.0, 0.82, 0.25))
	_toast.add_theme_color_override("font_outline_color", Color(0.25, 0.15, 0.0))
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_toast.offset_top = -140.0
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.modulate.a = 0.0
	add_child(_toast)


## 습격 경고와 남은 곰, 방어 성공, 다음 습격까지 남은 시간을 배너 한 줄로 보여 준다. 경고·습격 중에만 경고 아이콘을 띄운다.
func _update_raid(delta: float) -> void:
	var raid := sim.raid
	var away := sim.boss_raid.active
	_clear_left = maxf(_clear_left - delta, 0.0)
	# 레이드 중에는 곰왕 막대 아래에, 기지가 위험할 때만 보인다.
	_raid_panel.offset_top = 140.0 if away else 84.0
	_raid_panel.visible = not away or raid.state == Raid.State.WARNING or raid.state == Raid.State.ATTACKING
	_raid_icon.visible = raid.state == Raid.State.WARNING or raid.state == Raid.State.ATTACKING
	match raid.state:
		Raid.State.WARNING:
			var warn_text := "북극곰이 몰려온다!"
			match raid.wave_theme:
				"penguin":
					warn_text = "도둑 펭귄 떼가 몰려온다!"
				"frost":
					warn_text = "서리 곰 무리가 몰려온다!"
				"mixed":
					warn_text = "양쪽에서 습격이 몰려온다!"
			_raid_label.text = (("기지에 " + warn_text) if away else warn_text) + " %d" % ceili(raid.time_left)
			_raid_label.modulate = WARNING_COLOR
		Raid.State.ATTACKING:
			var unit := "펭귄" if raid.wave_theme == "penguin" else ("적" if raid.wave_theme == "mixed" else "곰")
			_raid_label.text = ("기지 습격 %d웨이브, 남은 %s %d" if away else "습격 %d웨이브, 남은 %s %d") % [raid.wave, unit, raid.alive_count()]
			_raid_label.modulate = WARNING_COLOR
		Raid.State.WAITING:
			if _clear_left > 0.0:
				_raid_label.text = "방어 성공!"
				_raid_label.modulate = CLEAR_COLOR
			else:
				_raid_label.text = "다음 습격 %d:%02d" % [int(raid.time_left) / 60, int(raid.time_left) % 60]
				_raid_label.modulate = CALM_COLOR
		_:
			_raid_panel.visible = false


## 다음 목표(sim.next_goal) 한 줄: "다음 목표: 모닥불 2단계 $320".
## 빙하 코어를 들고 항구가 열려 있으면 배 장착을 먼저 안내한다.
func _update_goal() -> void:
	_core_chip.visible = sim.core_carried and not sim.boss_raid.active and not sim.won
	if _core_chip.visible:
		_core_label.text = "빙하 코어 보유 중 — 배에 장착하자" if sim.can_install_core() else "빙하 코어 보유 중 — 항구를 열자"
	_perk_chip.visible = not sim.perks.is_empty() and not sim.boss_raid.active and not sim.won
	if _perk_chip.visible:
		var names: PackedStringArray = []
		for pid in sim.perks:
			names.append(str(_perk_texts.get(pid, {}).get("name", pid)))
		_perk_label.text = " · ".join(names)
	if sim.can_install_core() and not sim.boss_raid.active and not sim.won:
		_goal_chip.visible = true
		_goal_label.text = "다음 목표: 배에 빙하 코어 장착"
		return
	var goal := sim.next_goal()
	var boss_part := sim.missing_boss_part() if goal == null and sim.needs_boss_kill() else ""
	_goal_chip.visible = (goal != null or boss_part != "") and not sim.boss_raid.active and not sim.won
	if not _goal_chip.visible:
		return
	if goal == null:
		_goal_label.text = "다음 목표: 빙하 곰왕 처치 (%s)" % _zone_names.get(boss_part, boss_part)
		return
	var name: String = _zone_names.get(goal.id, goal.id)
	if goal.costs.size() > 1:
		name = "%s %d단계" % [name, goal.level + 1]
	_goal_label.text = "다음 목표: %s  $%d" % [name, goal.remaining()]


## 레이드 화면: 위쪽 곰왕 체력 막대와 남은 용병, 아래쪽 무기 버튼
func _build_raid_ui() -> void:
	_raid_ui = Control.new()
	_raid_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_raid_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_raid_ui.visible = false
	add_child(_raid_ui)
	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", UiStyle.panel(20, 10.0))
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.offset_top = 82.0
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_raid_ui.add_child(top)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	top.add_child(col)
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	col.add_child(box)
	_boss_title = UiStyle.label("빙하 곰왕", 26, Color(0.7, 0.88, 1.0))
	_boss_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_boss_title)
	var bars := VBoxContainer.new()
	bars.add_theme_constant_override("separation", 4)
	bars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(bars)
	_boss_bar = _bar(Color(0.55, 0.75, 1.0))
	_boss_bar.custom_minimum_size = Vector2(320, 20)
	bars.add_child(_boss_bar)
	_boss_shield_bar = _bar(Color(0.45, 0.95, 1.0))
	_boss_shield_bar.custom_minimum_size = Vector2(320, 10)
	_boss_shield_bar.visible = false
	bars.add_child(_boss_shield_bar)
	_merc_label = UiStyle.label("", 20)
	_merc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_merc_label)
	var bottom := HBoxContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.offset_top = -96.0
	bottom.offset_bottom = -20.0
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.add_theme_constant_override("separation", 14)
	_raid_ui.add_child(bottom)
	for weapon in BossRaid.WEAPONS:
		var button := Button.new()
		button.text = WEAPON_NAMES[weapon]
		button.custom_minimum_size = Vector2(200, 64)
		button.focus_mode = Control.FOCUS_NONE
		UiStyle.style_button(button, 24)
		button.pressed.connect(func() -> void: sim.boss_raid.select_weapon(weapon))
		bottom.add_child(button)
		_weapon_buttons[weapon] = button
	_boss_hint = UiStyle.label("", 22, Color(0.85, 0.9, 1.0))
	_boss_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_boss_hint.offset_top = -132.0
	_boss_hint.offset_bottom = -102.0
	_boss_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_boss_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_raid_ui.add_child(_boss_hint)


func _update_boss_raid() -> void:
	var raid := sim.boss_raid
	_raid_ui.visible = raid.active
	if not raid.active:
		return
	var phase: int = raid.boss.get("phase", 1)
	_boss_title.text = "빙하 곰왕 2페이즈" if phase >= 2 else "빙하 곰왕"
	_boss_bar.value = float(raid.boss.hp) / raid.boss.max_hp * 100.0
	var shield: int = raid.boss.get("shield", 0)
	var max_shield: int = raid.boss.get("max_shield", 0)
	_boss_shield_bar.visible = shield > 0 and max_shield > 0
	if _boss_shield_bar.visible:
		_boss_shield_bar.value = float(shield) / max_shield * 100.0
	_merc_label.text = "용병 %d" % raid.mercs().size()
	var state: String = raid.boss.get("state", "chase")
	if state == "staggered":
		_boss_hint.text = "그로기! 지금 산탄·대포로 폭딜! (피해 2배)"
		_boss_hint.modulate = Color(1.0, 0.9, 0.35)
	elif state == "charge_warn" or state == "charge":
		_boss_hint.text = "돌진 예고! 얼음 기둥 뒤로 유인해 부딪히게 하자!"
		_boss_hint.modulate = WARNING_COLOR
	elif state == "shockwave_warn":
		_boss_hint.text = "빙결 충격파! 링 안쪽이나 바깥으로 피하자!"
		_boss_hint.modulate = Color(0.6, 0.92, 1.0)
	elif shield > 0:
		_boss_hint.text = "얼음 방어막! 얼음 대포(3)로 빠르게 깨뜨리자!"
		_boss_hint.modulate = Color(0.55, 0.95, 1.0)
	elif raid._alive_crystals() > 0:
		_boss_hint.text = "재생 수정이 보스를 회복시킨다! 먼저 부수자!"
		_boss_hint.modulate = Color(0.55, 1.0, 0.8)
	else:
		_boss_hint.text = "화면을 톡 치면 사격! 돌진을 기둥으로 유도하자" if UiStyle.is_touch() else "WASD 이동 · 클릭 사격 · 돌진을 얼음 기둥으로 유도하자"
		_boss_hint.modulate = Color(0.85, 0.9, 1.0)
	for weapon in _weapon_buttons:
		var button: Button = _weapon_buttons[weapon]
		var owned := raid.has_weapon(weapon)
		button.disabled = not owned
		button.text = WEAPON_NAMES[weapon] if owned else WEAPON_NAMES[weapon] + " (잠김)"
		var chosen: bool = raid.weapon == weapon
		var ready: bool = not chosen or raid.cooldown <= 0.0
		button.modulate = Color(1, 1, 1, 1) if chosen and ready else (Color(1, 1, 1, 0.65) if chosen else Color(0.65, 0.7, 0.8, 0.85))


func _unhandled_key_input(event: InputEvent) -> void:
	if not sim or not sim.boss_raid.active or not event.pressed:
		return
	var keys := {KEY_1: "harpoon", KEY_2: "spread", KEY_3: "cannon"}
	if event is InputEventKey and keys.has(event.keycode):
		sim.boss_raid.select_weapon(keys[event.keycode])


## 화면 가운데 위에 금빛 알림을 잠깐 띄운다.
func show_toast(text: String) -> void:
	_show_toast(text)


func _show_toast(text: String) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	_punch(_toast)
	var tween := _toast.create_tween()
	tween.tween_interval(1.6)
	tween.tween_property(_toast, "modulate:a", 0.0, 0.5)


## 숫자나 배너가 툭 커졌다가 돌아온다.
func _punch(control: Control) -> void:
	control.pivot_offset = control.size / 2.0
	control.scale = Vector2(1.25, 1.25)
	control.create_tween().tween_property(control, "scale", Vector2.ONE, 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
