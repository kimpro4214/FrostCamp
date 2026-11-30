import fs from 'node:fs';
import path from 'node:path';
import { execFileSync, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const AIT_ROOT = path.resolve(__dirname, '..');
const REPO_ROOT = path.resolve(AIT_ROOT, '..');
const STAGE_DIR = path.join(AIT_ROOT, '.godot_stage');
const PUBLIC_GAME_DIR = path.join(AIT_ROOT, 'public', 'game');
const OVERLAY_DIR = path.join(AIT_ROOT, 'godot_overlay');

function findGodotBinary() {
  if (process.env.GODOT_BIN && fs.existsSync(process.env.GODOT_BIN)) {
    return process.env.GODOT_BIN;
  }
  const candidates = [
    'C:\\Users\\JUNGLE\\Godot\\Godot_v4.7.2-stable_win64_console.exe',
    'C:\\Users\\JUNGLE\\Godot\\Godot_v4.7.2-stable_win64.exe',
  ];
  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) {
      return candidate;
    }
  }
  return 'godot';
}

function copyFiltered(src, dest, shouldSkip) {
  const stat = fs.statSync(src);
  if (stat.isDirectory()) {
    fs.mkdirSync(dest, { recursive: true });
    for (const entry of fs.readdirSync(src)) {
      const srcChild = path.join(src, entry);
      const rel = path.relative(REPO_ROOT, srcChild).replace(/\\/g, '/');
      if (shouldSkip(rel, entry)) continue;
      copyFiltered(srcChild, path.join(dest, entry), shouldSkip);
    }
  } else {
    fs.mkdirSync(path.dirname(dest), { recursive: true });
    fs.copyFileSync(src, dest);
  }
}

function patchFile(filePath, replacements) {
  let content = fs.readFileSync(filePath, 'utf8').replace(/\r\n/g, '\n');
  for (const { label, find, replace } of replacements) {
    const normalizedFind = find.replace(/\r\n/g, '\n');
    if (!content.includes(normalizedFind)) {
      throw new Error(`[build_godot] Patch target not found (${label}) in ${filePath}`);
    }
    content = content.replace(normalizedFind, replace);
  }
  fs.writeFileSync(filePath, content, 'utf8');
}

function removeIfExists(p) {
  if (fs.existsSync(p)) {
    fs.rmSync(p, { recursive: true, force: true });
  }
}

function prepareStage() {
  console.log('[build_godot] Preparing clean staging directory (original project stays untouched)...');
  removeIfExists(STAGE_DIR);
  fs.mkdirSync(STAGE_DIR, { recursive: true });

  const rootFiles = [
    'project.godot',
    'default_bus_layout.tres',
    'export_presets.cfg',
    'icon.svg',
    'icon.svg.import',
  ];
  for (const file of rootFiles) {
    const src = path.join(REPO_ROOT, file);
    if (fs.existsSync(src)) {
      fs.copyFileSync(src, path.join(STAGE_DIR, file));
    }
  }

  copyFiltered(
    path.join(REPO_ROOT, 'frost_camp'),
    path.join(STAGE_DIR, 'frost_camp'),
    (rel, name) => {
      if (rel === 'frost_camp/tests' || rel === 'frost_camp/bot') return true;
      if (name === '.DS_Store' || name === 'Thumbs.db') return true;
      return false;
    },
  );
}

function optimizeAssets() {
  console.log('[build_godot] Optimizing 3D models, textures (Lossy WebP), and audio for mobile WebGL...');

  // 1. Deduplicate high-poly winter models by promoting -low.glb directly in staged theme.json
  const themePath = path.join(STAGE_DIR, 'frost_camp', 'data', 'stages', 'frost', 'theme.json');
  const theme = JSON.parse(fs.readFileSync(themePath, 'utf8'));
  const lowMap = theme.low || {};

  const remapPath = (p) => (typeof p === 'string' && lowMap[p] ? lowMap[p] : p);
  theme.player = theme.player.map(remapPath);
  for (const key of Object.keys(theme.workers)) {
    theme.workers[key] = remapPath(theme.workers[key]);
  }
  theme.customers = theme.customers.map(remapPath);
  theme.bear = remapPath(theme.bear);
  theme.towers = theme.towers.map((t) => ({
    ...t,
    base: remapPath(t.base),
    launcher: remapPath(t.launcher),
  }));
  theme.low = {};
  fs.writeFileSync(themePath, JSON.stringify(theme, null, '\t') + '\n', 'utf8');

  // Remap backpack-large.glb in staged player.gd
  patchFile(path.join(STAGE_DIR, 'frost_camp', 'scenes', 'player.gd'), [
    {
      label: 'backpack-large -> low (lv2)',
      find: '["res://frost_camp/assets/models/winter/backpack-large.glb", 0.24],',
      replace: '["res://frost_camp/assets/models/winter/backpack-large-low.glb", 0.24],',
    },
    {
      label: 'backpack-large -> low (lv3)',
      find: '["res://frost_camp/assets/models/winter/backpack-large.glb", 0.27],',
      replace: '["res://frost_camp/assets/models/winter/backpack-large-low.glb", 0.27],',
    },
  ]);

  // Remove the 17 unused high-poly .glb models and their companion textures inside .godot_stage only
  const winterDir = path.join(STAGE_DIR, 'frost_camp', 'assets', 'models', 'winter');
  let removedModels = 0;
  let removedTextures = 0;
  for (const highResPath of Object.keys(lowMap)) {
    const rel = highResPath.replace(/^res:\/\//, '');
    const fullGlb = path.join(STAGE_DIR, rel);
    const stem = path.basename(fullGlb, '.glb');
    if (fs.existsSync(fullGlb)) {
      fs.rmSync(fullGlb, { force: true });
      removeIfExists(`${fullGlb}.import`);
      removedModels++;
    }
    // Companion Meshy extracted textures: <stem>_texture_0.jpg or <stem>_Image_0.jpg
    for (const suffix of ['_texture_0.jpg', '_Image_0.jpg', '_texture_0.png', '_Image_0.png']) {
      const tex = path.join(winterDir, `${stem}${suffix}`);
      if (fs.existsSync(tex)) {
        fs.rmSync(tex, { force: true });
        removeIfExists(`${tex}.import`);
        removedTextures++;
      }
    }
  }
  console.log(`  - Removed ${removedModels} duplicate high-poly GLBs and ${removedTextures} companion textures in staging.`);

  // 2. Switch remaining winter model textures to Lossy WebP (compress/mode=1) + 512px max
  //    Produces ~30-60KB textures in .pck (vs 1-1.7MB VRAM duplicates) with universal WebGL 2.0 support
  let reconfiguredTextures = 0;
  for (const file of fs.readdirSync(winterDir)) {
    if (!file.endsWith('.jpg.import') && !file.endsWith('.png.import')) continue;
    const importPath = path.join(winterDir, file);
    const sourceFile = `res://frost_camp/assets/models/winter/${file.replace(/\.import$/, '')}`;
    const optimizedImport = `[remap]

importer="texture"
type="CompressedTexture2D"

[deps]

source_file="${sourceFile}"

[params]

compress/mode=1
compress/high_quality=false
compress/lossy_quality=0.75
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map=0
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=512
detect_3d/compress_to=0
`;
    fs.writeFileSync(importPath, optimizedImport, 'utf8');
    reconfiguredTextures++;
  }
  console.log(`  - Configured ${reconfiguredTextures} winter textures for Lossy WebP (512px max, q=0.75).`);

  // 3. Optimize BGM WAV import (mono + 22050Hz + IMA-ADPCM/QOA) for mobile loading speed
  const bgmImportPath = path.join(STAGE_DIR, 'frost_camp', 'assets', 'music', 'bgm.wav.import');
  if (fs.existsSync(bgmImportPath)) {
    const bgmOptimized = `[remap]

importer="wav"
type="AudioStreamWAV"

[deps]

source_file="res://frost_camp/assets/music/bgm.wav"

[params]

force/8_bit=false
force/mono=true
force/max_rate=true
force/max_rate_hz=22050
edit/trim=false
edit/normalize=false
edit/loop_mode=2
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
`;
    fs.writeFileSync(bgmImportPath, bgmOptimized, 'utf8');
    console.log('  - Configured bgm.wav import for mobile (mono 22.05kHz compressed loop).');
  }
}

function injectTossAdaptations() {
  console.log('[build_godot] Injecting Apps in Toss overlay & UI/SDK adaptations into staging...');

  // Copy overlay GDScript files
  const stageAitDir = path.join(STAGE_DIR, 'frost_camp', 'ait');
  fs.mkdirSync(stageAitDir, { recursive: true });
  for (const file of fs.readdirSync(OVERLAY_DIR)) {
    fs.copyFileSync(path.join(OVERLAY_DIR, file), path.join(stageAitDir, file));
  }

  // Register AitBridge autoload in staged project.godot
  const projPath = path.join(STAGE_DIR, 'project.godot');
  let proj = fs.readFileSync(projPath, 'utf8');
  if (!proj.includes('[autoload]')) {
    proj = proj.replace(
      '[display]',
      '[autoload]\n\nAitBridge="*res://frost_camp/ait/ait_bridge.gd"\n\n[display]',
    );
    fs.writeFileSync(projPath, proj, 'utf8');
  }

  // Configure export_presets.cfg for single-threaded Apps in Toss Web export
  const presetsPath = path.join(STAGE_DIR, 'export_presets.cfg');
  const exportOut = path.join(PUBLIC_GAME_DIR, 'index.html').replace(/\\/g, '/');
  const webPreset = `[preset.0]

name="Web"
platform="Web"
runnable=true
advanced_options=false
dedicated_server=false
custom_features="apps_in_toss"
export_filter="all_resources"
include_filter="frost_camp/data/stages/*/*.json"
exclude_filter="frost_camp/tests/*, frost_camp/bot/*"
export_path="${exportOut}"
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2

[preset.0.options]

custom_template/debug=""
custom_template/release=""
variant/extensions_support=false
variant/thread_support=false
vram_texture_compression/for_desktop=true
vram_texture_compression/for_mobile=true
html/export_icon=false
html/custom_html_shell=""
html/head_include=""
html/canvas_resize_policy=2
html/focus_canvas_on_start=true
html/experimental_virtual_keyboard=false
progressive_web_app/enabled=false
progressive_web_app/ensure_cross_origin_isolation_headers=false
`;
  fs.writeFileSync(presetsPath, webPreset, 'utf8');

  // Patch staged hud.gd for Safe Area support
  patchFile(path.join(STAGE_DIR, 'frost_camp', 'ui', 'hud.gd'), [
    {
      label: 'hud safe area vars',
      find: 'var _timer_stars: Array[TextureRect] = []',
      replace: `var _timer_stars: Array[TextureRect] = []
var _chips_col: VBoxContainer
var _timer_chip: PanelContainer
var _raid_top_panel: PanelContainer
var _raid_bottom_bar: HBoxContainer`,
    },
    {
      label: 'hud setup safe area connect',
      find: '\t_build_raid_ui()',
      replace: `\t_build_raid_ui()
\tAitBridge.safe_area_changed.connect(_apply_safe_area)
\t_apply_safe_area()`,
    },
    {
      label: 'hud store chips col',
      find: '\tvar column := VBoxContainer.new()\n\tcolumn.position = Vector2(14, 14)',
      replace: '\tvar column := VBoxContainer.new()\n\t_chips_col = column\n\tcolumn.position = Vector2(14, 14)',
    },
    {
      label: 'hud store timer chip',
      find: '\tvar chip := _chip(stars, [_timer_label])\n\tchip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)',
      replace: '\tvar chip := _chip(stars, [_timer_label])\n\t_timer_chip = chip\n\tchip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)',
    },
    {
      label: 'hud raid banner top safe offset',
      find: '\t_raid_panel.offset_top = 140.0 if away else 84.0',
      replace: '\t_raid_panel.offset_top = (140.0 if away else 84.0) + AitBridge.safe_top',
    },
    {
      label: 'hud store raid top & bottom',
      find: '\tvar top := PanelContainer.new()\n\ttop.add_theme_stylebox_override("panel", UiStyle.panel(20, 10.0))',
      replace: '\tvar top := PanelContainer.new()\n\t_raid_top_panel = top\n\ttop.add_theme_stylebox_override("panel", UiStyle.panel(20, 10.0))',
    },
    {
      label: 'hud store raid bottom bar',
      find: '\tvar bottom := HBoxContainer.new()\n\tbottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)',
      replace: '\tvar bottom := HBoxContainer.new()\n\t_raid_bottom_bar = bottom\n\tbottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)',
    },
    {
      label: 'hud add _apply_safe_area',
      find: '## 숫자나 배너가 툭 커졌다가 돌아온다.',
      replace: `func _exit_tree() -> void:
\tif AitBridge.safe_area_changed.is_connected(_apply_safe_area):
\t\tAitBridge.safe_area_changed.disconnect(_apply_safe_area)


func _apply_safe_area() -> void:
\tvar st := AitBridge.safe_top
\tvar sb := AitBridge.safe_bottom
\tvar sl := AitBridge.safe_left
\tvar sr := AitBridge.safe_right
\tif _chips_col:
\t\t_chips_col.position = Vector2(14.0 + sl, 14.0 + st)
\tif _timer_chip:
\t\t_timer_chip.offset_top = 84.0 + st
\t\t_timer_chip.offset_right = -16.0 - sr
\tif _raid_top_panel:
\t\t_raid_top_panel.offset_top = 82.0 + st
\tif _raid_bottom_bar:
\t\t_raid_bottom_bar.offset_top = -96.0 - sb
\t\t_raid_bottom_bar.offset_bottom = -20.0 - sb
\tif _boss_hint:
\t\t_boss_hint.offset_top = -132.0 - sb
\t\t_boss_hint.offset_bottom = -102.0 - sb


## 숫자나 배너가 툭 커졌다가 돌아온다.`,
    },
  ]);

  // Patch staged pause_menu.gd: Safe Area + Toss header clearance + Sound On/Off + Credits + Exit to Toss
  patchFile(path.join(STAGE_DIR, 'frost_camp', 'ui', 'pause_menu.gd'), [
    {
      label: 'pause credits const and vars',
      find: 'const PauseIcon := preload("res://frost_camp/assets/icons/pause.png")',
      replace: `const PauseIcon := preload("res://frost_camp/assets/icons/pause.png")
const AitCredits := preload("res://frost_camp/ait/ait_credits.gd")`,
    },
    {
      label: 'pause sound button var',
      find: 'var _speed_button: Button',
      replace: `var _speed_button: Button
var _sound_button: Button`,
    },
    {
      label: 'pause safe area ready',
      find: '\t_build_overlay()',
      replace: `\t_build_overlay()
\tAitBridge.safe_area_changed.connect(_apply_safe_area)
\tAitBridge.mute_changed.connect(_update_sound_button)
\t_apply_safe_area()`,
    },
    {
      label: 'pause overlay sound, credits, exit',
      find: '\tbox.add_child(_menu_button("계속하기", "Resume", close))',
      replace: `\tbox.add_child(_menu_button("계속하기", "Resume", close))
\t_sound_button = _menu_button("", "Sound", func() -> void: AitBridge.toggle_muted())
\t_update_sound_button(AitBridge.muted)
\tbox.add_child(_sound_button)`,
    },
    {
      label: 'pause add credits & exit to toss',
      find: '\tif not OS.has_feature("web"):\n\t\tbox.add_child(_menu_button("종료", "Quit", func() -> void: get_tree().quit()))',
      replace: `\tbox.add_child(_menu_button("게임 정보 / 라이선스", "Credits", _open_credits))
\tif AitBridge.is_toss():
\t\tbox.add_child(_menu_button("게임 나가기", "ExitToss", func() -> void:
\t\t\topened.emit()
\t\t\tAitBridge.close_app()))
\telif not OS.has_feature("web"):
\t\tbox.add_child(_menu_button("종료", "Quit", func() -> void: get_tree().quit()))`,
    },
    {
      label: 'pause helper methods',
      find: '## 그래픽 품질 버튼을 잇는다(누를 때마다 상 → 중 → 하 → 상).',
      replace: `func _exit_tree() -> void:
\tif AitBridge.safe_area_changed.is_connected(_apply_safe_area):
\t\tAitBridge.safe_area_changed.disconnect(_apply_safe_area)
\tif AitBridge.mute_changed.is_connected(_update_sound_button):
\t\tAitBridge.mute_changed.disconnect(_update_sound_button)


func is_open() -> bool:
\treturn _overlay != null and _overlay.visible


func _apply_safe_area() -> void:
\tif _button == null:
\t\treturn
\tvar right_pad := 16.0 + AitBridge.safe_right + AitBridge.top_right_clearance()
\tvar top_pad := 16.0 + AitBridge.safe_top
\t_button.offset_left = -right_pad - 56.0
\t_button.offset_right = -right_pad
\t_button.offset_top = top_pad
\t_button.offset_bottom = top_pad + 56.0


func _update_sound_button(is_muted: bool) -> void:
\tif _sound_button:
\t\t_sound_button.text = "사운드: 꺼짐" if is_muted else "사운드: 켜짐"


func _open_credits() -> void:
\tvar credits := AitCredits.new()
\tadd_child(credits)


## 그래픽 품질 버튼을 잇는다(누를 때마다 상 → 중 → 하 → 상).`,
    },
  ]);

  // Patch staged title.gd: Age rating badge + Sound toggle + Credits + Leaderboard + Safe Area + Back exit confirm
  patchFile(path.join(STAGE_DIR, 'frost_camp', 'ui', 'title.gd'), [
    {
      label: 'title imports',
      find: 'const Records := preload("res://frost_camp/ui/records.gd")',
      replace: `const Records := preload("res://frost_camp/ui/records.gd")
const AitCredits := preload("res://frost_camp/ait/ait_credits.gd")`,
    },
    {
      label: 'title extra vars',
      find: 'var _graphics_desc: Label',
      replace: `var _graphics_desc: Label
var _rating_badge: PanelContainer
var _gfx_bar: HBoxContainer
var _utility_bar: HBoxContainer
var _sound_btn: Button
var _exit_dialog: Control`,
    },
    {
      label: 'title add utility bar & rating badge',
      find: '\t# 오른쪽 아래 작은 버전 표시(project.godot의 application/config/version)\n\tvar version := UiStyle.label("v" + str(ProjectSettings.get_setting("application/config/version", "")), 20, Color(0.8, 0.86, 0.95, 0.8))\n\tversion.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)\n\tversion.offset_left = -120.0\n\tversion.offset_top = -40.0\n\tversion.offset_right = -16.0\n\tversion.offset_bottom = -12.0\n\tversion.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT\n\t_root.add_child(version)\n\tvar gfx_bar := HBoxContainer.new()',
      replace: `\t# 왼쪽 위 연령 등급 배지 (게임산업법·앱인토스 검수 기준)
\t_rating_badge = PanelContainer.new()
\t_rating_badge.add_theme_stylebox_override("panel", UiStyle.panel(12, 8.0, Color(0.08, 0.28, 0.16, 0.9)))
\tvar rating_text := AitBridge.age_rating()
\tif not AitBridge.age_rating_code().is_empty():
\t\trating_text += " / " + AitBridge.age_rating_code()
\tvar rating_lbl := UiStyle.label(rating_text, 18, Color(0.78, 1.0, 0.84))
\t_rating_badge.add_child(rating_lbl)
\t_root.add_child(_rating_badge)

\t# 오른쪽 아래: 사운드 On/Off · 리더보드(토스) · 정보/라이선스 · 버전
\t_utility_bar = HBoxContainer.new()
\t_utility_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
\t_utility_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
\t_utility_bar.add_theme_constant_override("separation", 10)
\t_root.add_child(_utility_bar)

\t_sound_btn = _small_btn("", func() -> void: AitBridge.toggle_muted())
\t_update_sound_btn(AitBridge.muted)
\t_utility_bar.add_child(_sound_btn)

\tif AitBridge.has_leaderboard():
\t\t_utility_bar.add_child(_small_btn("리더보드", func() -> void: AitBridge.open_leaderboard()))

\t_utility_bar.add_child(_small_btn("정보", func() -> void: add_child(AitCredits.new())))

\tvar version := UiStyle.label("v" + str(ProjectSettings.get_setting("application/config/version", "")), 20, Color(0.8, 0.86, 0.95, 0.8))
\tversion.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
\t_utility_bar.add_child(version)

\tvar gfx_bar := HBoxContainer.new()
\t_gfx_bar = gfx_bar`,
    },
    {
      label: 'title connect safe area and back',
      find: '\t(resume if resume else start).grab_focus.call_deferred()',
      replace: `\tAitBridge.safe_area_changed.connect(_apply_safe_area)
\tAitBridge.mute_changed.connect(_update_sound_btn)
\tAitBridge.back_pressed.connect(_on_back_pressed)
\t_apply_safe_area()
\t(resume if resume else start).grab_focus.call_deferred()`,
    },
    {
      label: 'title append helper methods',
      find: 'func _continue() -> void:\n\tif not visible:\n\t\treturn\n\tvisible = false\n\tcontinued.emit()',
      replace: `func _continue() -> void:
\tif not visible:
\t\treturn
\tvisible = false
\tcontinued.emit()


func _exit_tree() -> void:
\tif AitBridge.safe_area_changed.is_connected(_apply_safe_area):
\t\tAitBridge.safe_area_changed.disconnect(_apply_safe_area)
\tif AitBridge.mute_changed.is_connected(_update_sound_btn):
\t\tAitBridge.mute_changed.disconnect(_update_sound_btn)
\tif AitBridge.back_pressed.is_connected(_on_back_pressed):
\t\tAitBridge.back_pressed.disconnect(_on_back_pressed)


func _small_btn(label_text: String, action: Callable) -> Button:
\tvar btn := Button.new()
\tbtn.text = label_text
\tbtn.custom_minimum_size = Vector2(96, 44)
\tbtn.focus_mode = Control.FOCUS_NONE
\tUiStyle.style_button(btn, 20)
\tbtn.pressed.connect(action)
\treturn btn


func _update_sound_btn(is_muted: bool) -> void:
\tif _sound_btn:
\t\t_sound_btn.text = "소리 꺼짐" if is_muted else "소리 켜짐"


func _apply_safe_area() -> void:
\tvar st := AitBridge.safe_top
\tvar sb := AitBridge.safe_bottom
\tvar sl := AitBridge.safe_left
\tvar sr := AitBridge.safe_right
\tif _rating_badge:
\t\t_rating_badge.position = Vector2(16.0 + sl, 16.0 + st)
\tif _gfx_bar:
\t\t_gfx_bar.offset_left = 16.0 + sl
\t\t_gfx_bar.offset_bottom = -12.0 - sb
\t\t_gfx_bar.offset_top = -60.0 - sb
\tif _utility_bar:
\t\t_utility_bar.offset_right = -16.0 - sr
\t\t_utility_bar.offset_bottom = -12.0 - sb
\t\t_utility_bar.offset_top = -60.0 - sb


func _on_back_pressed() -> void:
\tif not visible:
\t\treturn
\tif _exit_dialog != null:
\t\t_exit_dialog.queue_free()
\t\t_exit_dialog = null
\t\treturn
\t_exit_dialog = Control.new()
\t_exit_dialog.set_anchors_preset(Control.PRESET_FULL_RECT)
\tadd_child(_exit_dialog)
\tvar dim := ColorRect.new()
\tdim.set_anchors_preset(Control.PRESET_FULL_RECT)
\tdim.color = Color(0.02, 0.05, 0.1, 0.65)
\t_exit_dialog.add_child(dim)
\tvar center := CenterContainer.new()
\tcenter.set_anchors_preset(Control.PRESET_FULL_RECT)
\t_exit_dialog.add_child(center)
\tvar panel := PanelContainer.new()
\tpanel.add_theme_stylebox_override("panel", UiStyle.panel(22, 32.0))
\tcenter.add_child(panel)
\tvar vbox := VBoxContainer.new()
\tvbox.add_theme_constant_override("separation", 18)
\tpanel.add_child(vbox)
\tvar msg := UiStyle.label("게임을 종료하고 나갈까요?", 30, UiStyle.ICE)
\tmsg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
\tvbox.add_child(msg)
\tvar btns := HBoxContainer.new()
\tbtns.alignment = BoxContainer.ALIGNMENT_CENTER
\tbtns.add_theme_constant_override("separation", 16)
\tvbox.add_child(btns)
\tvar cancel := _small_btn("계속하기", func() -> void:
\t\tif _exit_dialog:
\t\t\t_exit_dialog.queue_free()
\t\t\t_exit_dialog = null)
\tcancel.custom_minimum_size = Vector2(160, 56)
\tvar leave := _small_btn("나가기", func() -> void: AitBridge.close_app())
\tleave.custom_minimum_size = Vector2(160, 56)
\tbtns.add_child(cancel)
\tbtns.add_child(leave)`,
    },
  ]);

  // Patch staged result.gd: submit score to Toss Game Center + sync records + Leaderboard button
  patchFile(path.join(STAGE_DIR, 'frost_camp', 'ui', 'result.gd'), [
    {
      label: 'result add leaderboard button',
      find: '\tvar again: Button = $Center/Panel/Box/Again\n\tUiStyle.style_button(again, 30)\n\tagain.pressed.connect(func() -> void: get_tree().reload_current_scene())',
      replace: `\tvar again: Button = $Center/Panel/Box/Again
\tUiStyle.style_button(again, 30)
\tagain.pressed.connect(func() -> void: get_tree().reload_current_scene())
\tif AitBridge.has_leaderboard():
\t\tvar lb := Button.new()
\t\tlb.text = "리더보드 보기"
\t\tlb.custom_minimum_size = Vector2(240, 56)
\t\tlb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
\t\tUiStyle.style_button(lb, 26)
\t\tlb.pressed.connect(func() -> void: AitBridge.open_leaderboard())
\t\t_box.add_child(lb)`,
    },
    {
      label: 'result sync records and submit leaderboard score',
      find: '\tvar is_new := Records.add_clear(sim.time)',
      replace: `\tvar is_new := Records.add_clear(sim.time)
\tAitBridge.sync_records_file("user://%s_records.json" % GameData.stage)
\tAitBridge.submit_clear_time(sim.time)`,
    },
  ]);

  // Patch staged main.gd: haptics, background auto-save/pause, Toss Storage sync, back button handling
  patchFile(path.join(STAGE_DIR, 'frost_camp', 'scenes', 'main.gd'), [
    {
      label: 'main connect ait lifecycle',
      find: '\t_pause.opened.connect(_save)\n\t_show_title()',
      replace: `\t_pause.opened.connect(_save)
\tAitBridge.backgrounded.connect(_on_ait_backgrounded)
\tAitBridge.back_pressed.connect(_on_ait_back_pressed)
\t_show_title()`,
    },
    {
      label: 'main haptics on events',
      find: '\tsim.zone_purchased.connect(func(_id: String, _level: int) -> void: _sfx.play("purchase"))',
      replace: `\tsim.zone_purchased.connect(func(_id: String, _level: int) -> void:
\t\t_sfx.play("purchase")
\t\tAitBridge.haptic("tap"))`,
    },
    {
      label: 'main haptics on hire',
      find: '\tsim.worker_hired.connect(func(_i: int) -> void: _sfx.play("hire"))',
      replace: `\tsim.worker_hired.connect(func(_i: int) -> void:
\t\t_sfx.play("hire")
\t\tAitBridge.haptic("success"))`,
    },
    {
      label: 'main haptics on raid warning',
      find: '\tsim.raid_warning.connect(func(_wave: int, _pos: Vector2) -> void: _sfx.play("raid"))',
      replace: `\tsim.raid_warning.connect(func(_wave: int, _pos: Vector2) -> void:
\t\t_sfx.play("raid")
\t\tAitBridge.haptic("wiggle"))`,
    },
    {
      label: 'main haptics on tree fell',
      find: 'func _on_tree_felled(_index: int, agent: SimAgent) -> void:\n\tif agent == sim.player:\n\t\t_camera.add_trauma(0.45)\n\t\t_hit_stop(0.07)',
      replace: `func _on_tree_felled(_index: int, agent: SimAgent) -> void:
\tif agent == sim.player:
\t\t_camera.add_trauma(0.45)
\t\t_hit_stop(0.07)
\t\tAitBridge.haptic("tickMedium")`,
    },
    {
      label: 'main haptics on bear kill',
      find: 'func _on_bear_killed(_index: int, agent: SimAgent) -> void:\n\tif agent == sim.player:\n\t\t_camera.add_trauma(0.7)\n\t\t_hit_stop(0.12)',
      replace: `func _on_bear_killed(_index: int, agent: SimAgent) -> void:
\tif agent == sim.player:
\t\t_camera.add_trauma(0.7)
\t\t_hit_stop(0.12)
\t\tAitBridge.haptic("basicMedium")`,
    },
    {
      label: 'main sync delete save on win',
      find: 'func _on_game_won() -> void:\n\tSaveGame.delete()',
      replace: `func _on_game_won() -> void:
\tSaveGame.delete()
\tAitBridge.delete_save_file()
\tAitBridge.haptic("confetti")`,
    },
    {
      label: 'main sync delete save on new game',
      find: '\ttitle.started.connect(func() -> void:\n\t\tSaveGame.delete()\n\t\t_show_tutorial())',
      replace: `\ttitle.started.connect(func() -> void:
\t\tSaveGame.delete()
\t\tAitBridge.delete_save_file()
\t\t_show_tutorial())`,
    },
    {
      label: 'main sync save & ait lifecycle handlers',
      find: 'func _save() -> void:\n\t_save_timer = 0.0\n\tif started:\n\t\tSaveGame.write(sim)',
      replace: `func _save() -> void:
\t_save_timer = 0.0
\tif started and SaveGame.write(sim):
\t\tAitBridge.sync_save_file("user://%s_save.dat" % GameData.stage)


func _on_ait_backgrounded() -> void:
\t_save()
\tif started and not sim.won and _pause != null and not _pause.is_open():
\t\t_pause.open()


func _on_ait_back_pressed() -> void:
\tif not started or sim.won or _pause == null:
\t\treturn
\tif _pause.is_open():
\t\t_pause.close()
\telse:
\t\t_pause.open()`,
    },
  ]);

  // Note: clean up AitBridge signal connections when main reloads scene
  patchFile(path.join(STAGE_DIR, 'frost_camp', 'scenes', 'main.gd'), [
    {
      label: 'main exit_tree disconnect',
      find: 'func _notification(what: int) -> void:',
      replace: `func _exit_tree() -> void:
\tif AitBridge.backgrounded.is_connected(_on_ait_backgrounded):
\t\tAitBridge.backgrounded.disconnect(_on_ait_backgrounded)
\tif AitBridge.back_pressed.is_connected(_on_ait_back_pressed):
\t\tAitBridge.back_pressed.disconnect(_on_ait_back_pressed)


func _notification(what: int) -> void:`,
    },
  ]);
}

function exportGodotWeb() {
  const godot = findGodotBinary();
  console.log(`[build_godot] Using Godot binary: ${godot}`);
  removeIfExists(PUBLIC_GAME_DIR);
  fs.mkdirSync(PUBLIC_GAME_DIR, { recursive: true });

  console.log('[build_godot] Step 1/2: Importing optimized assets in staging...');
  const importRes = spawnSync(godot, ['--headless', '--path', STAGE_DIR, '--import'], {
    stdio: 'inherit',
  });
  const importedDir = path.join(STAGE_DIR, '.godot', 'imported');
  if (!fs.existsSync(importedDir) || fs.readdirSync(importedDir).length === 0) {
    throw new Error(`[build_godot] Godot --import failed (status=${importRes.status}) and produced no imported assets.`);
  }
  if (importRes.status !== 0) {
    console.warn(`[build_godot] Note: Godot --import finished importing (${fs.readdirSync(importedDir).length} files) with teardown exit code ${importRes.status}; proceeding to export.`);
  }

  console.log('[build_godot] Step 2/2: Exporting Release Web build...');
  const outHtml = path.join(PUBLIC_GAME_DIR, 'index.html');
  execFileSync(godot, ['--headless', '--path', STAGE_DIR, '--export-release', 'Web', outHtml], {
    stdio: 'inherit',
  });

  // Remove unused shell/icon files generated by Godot (our Vite/Toss shell replaces them)
  for (const unused of ['index.html', 'index.png', 'index.icon.png', 'index.apple-touch-icon.png']) {
    removeIfExists(path.join(PUBLIC_GAME_DIR, unused));
  }

  const pckPath = path.join(PUBLIC_GAME_DIR, 'index.pck');
  const wasmPath = path.join(PUBLIC_GAME_DIR, 'index.wasm');
  if (!fs.existsSync(pckPath) || !fs.existsSync(wasmPath)) {
    throw new Error('[build_godot] Export failed: index.pck or index.wasm missing!');
  }

  const pckSize = fs.statSync(pckPath).size;
  const wasmSize = fs.statSync(wasmPath).size;
  const manifest = {
    executable: './game/index',
    fileSizes: {
      './game/index.pck': pckSize,
      './game/index.wasm': wasmSize,
    },
    threads: false,
    builtAt: new Date().toISOString(),
  };
  fs.writeFileSync(
    path.join(PUBLIC_GAME_DIR, 'godot-manifest.json'),
    JSON.stringify(manifest, null, 2) + '\n',
    'utf8',
  );

  const mb = (bytes) => (bytes / (1024 * 1024)).toFixed(2);
  console.log(`[build_godot] Done! index.pck=${mb(pckSize)}MB, index.wasm=${mb(wasmSize)}MB, total=${mb(pckSize + wasmSize)}MB`);
}

const args = new Set(process.argv.slice(2));
if (!args.has('--export-only')) {
  prepareStage();
  optimizeAssets();
  injectTossAdaptations();
}
if (!args.has('--stage-only')) {
  exportGodotWeb();
}
