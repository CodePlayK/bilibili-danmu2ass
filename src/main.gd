## B 站弹幕 → PotPlayer 弹幕字幕（ASS）转换工具
## 界面全部在 main.tscn 中静态布置，本脚本只负责逻辑与数据填充
extends Control

const SettingsPath := "user://danmu2ass_settings.json"
const Marker := "; 由 bilibili-danmu2ass 生成"

const BiliLink := preload("res://src/link_parser.gd")
const BiliApiS := preload("res://src/bili_api.gd")
const Danmaku2Ass := preload("res://src/ass_gen.gd")
const SubMerge := preload("res://src/subtitle_merge.gd")

# ---------- 配色（B站粉主题，用于主题与日志配色） ----------
const C_BG := Color("fbf5f8")
const C_CARD := Color("ffffff")
const C_BORDER := Color("f3d9e3")
const C_PRIMARY := Color("fb7299") # B站粉
const C_PRIMARY_DARK := Color("d4567d")
const C_TEXT := Color("111827")
const C_TEXT_SUB := Color("475569")
const C_OK := Color("16a34a")
const C_ERR := Color("dc2626")

# ---------- 场景节点引用 ----------
@onready var link_input: LineEdit = $Margin/Root/Left/LinkRow/LinkInput
@onready var parse_btn: Button = $Margin/Root/Left/LinkRow/ParseBtn
@onready var title_label: Label = $Margin/Root/Left/InfoCard/InfoV/TitleLabel
@onready var detail_label: Label = $Margin/Root/Left/InfoCard/InfoV/DetailLabel
@onready var video_input: LineEdit = $Margin/Root/Left/VideoRow/VideoInput
@onready var pp_input: LineEdit = $Margin/Root/Left/PPRow/PPInput
@onready var auto_launch: CheckBox = $Margin/Root/Left/LaunchRow/AutoLaunch
@onready var convert_btn: Button = $Margin/Root/Left/ConvertBtn
@onready var status_label: Label = $Margin/Root/Left/StatusLabel
@onready var log_text: RichTextLabel = $Margin/Root/Left/LogText
@onready var chk_scroll: CheckBox = $Margin/Root/RightPanel/RightV/ParamBox/TypeRow/ChkScroll
@onready var chk_top: CheckBox = $Margin/Root/RightPanel/RightV/ParamBox/TypeRow/ChkTop
@onready var chk_bottom: CheckBox = $Margin/Root/RightPanel/RightV/ParamBox/TypeRow/ChkBottom
@onready var spin_font: SpinBox = $Margin/Root/RightPanel/RightV/ParamBox/ParamGrid/SpinFont
@onready var slider_opacity: HSlider = $Margin/Root/RightPanel/RightV/ParamBox/ParamGrid/OpacityRow/OpacitySlider
@onready var lbl_opacity: Label = $Margin/Root/RightPanel/RightV/ParamBox/ParamGrid/OpacityRow/OpacityVal
@onready var slider_speed: OptionButton = $Margin/Root/RightPanel/RightV/ParamBox/ParamGrid/SpeedOption
@onready var slider_area: OptionButton = $Margin/Root/RightPanel/RightV/ParamBox/ParamGrid/AreaOption
@onready var spin_fix: SpinBox = $Margin/Root/RightPanel/RightV/ParamBox/ParamGrid/SpinFix
@onready var font_option: OptionButton = $Margin/Root/RightPanel/RightV/ParamBox/ParamGrid/FontOption
@onready var input_cookie: LineEdit = $Margin/Root/RightPanel/RightV/ParamBox/ParamGrid/CookieInput
@onready var dlg_video: FileDialog = $VideoDialog
@onready var dlg_pp: FileDialog = $PPDialog
@onready var help_about_dialog: Window = $HelpAboutDialog
@onready var help_block: Control = $HelpBlock
@onready var link_history_btn: MenuButton = $Margin/Root/Left/LinkRow/LinkHistory
@onready var video_history_btn: MenuButton = $Margin/Root/Left/VideoRow/VideoHistory
@onready var sub_option: OptionButton = $Margin/Root/Left/SubRow/SubOption
@onready var sub_dialog: FileDialog = $SubDialog
@onready var substyle_mode: OptionButton = $Margin/Root/RightPanel/RightV/SubStyleGrid/SubStyleMode
@onready var sub_font_option: OptionButton = $Margin/Root/RightPanel/RightV/SubStyleGrid/SubFontOption
@onready var sub_size_spin: SpinBox = $Margin/Root/RightPanel/RightV/SubStyleGrid/SubSizeSpin
@onready var sub_color_option: OptionButton = $Margin/Root/RightPanel/RightV/SubStyleGrid/SubColorOption
@onready var update_style_btn: Button = $Margin/Root/RightPanel/RightV/ActionsGrid/BtnUpdateStyle

# B 站弹幕设置档位：显示区域 5 档 / 滚动速度 5 档
const AREA_STEPS := [0.10, 0.25, 0.50, 0.75, 1.0]
const SPEED_STEPS := [0.5, 0.75, 1.0, 1.25, 1.5]
const DEFAULT_AREA_IDX := 3  # 75%，B 站默认
const DEFAULT_SPEED_IDX := 2  # 正常×1，B 站默认

var api: Node # BiliApiS 实例
var resolved: Dictionary = {}
# 最近一次转换成功的现场，供「更新弹幕样式」免拉取重新渲染
var _last_danmaku: Array = []
var _last_out_path := ""
var _last_used_sub := false
var _last_sub_path := ""
var link_history: Array = [] # [{"link": String, "title": String}]
var video_history: PackedStringArray = []
var _help_tween: Tween = null
const HISTORY_MAX := 10

# ---------- 字幕合并状态 ----------
# sub_kind: "none" 仅弹幕 / "external" 外部字幕（内嵌字幕轨已改为引导用 PotPlayer 次字幕）
var sub_kind := "none"
var sub_external_path := ""
const SUB_IDX_NONE := 0
const SUB_IDX_EXTERNAL := 1
# 字幕颜色预设（#RRGGBB）
const SUB_COLORS := ["#FFFFFF", "#FFFF00", "#87CEEB", "#90EE90"]

# ================= 生命周期 =================

func _ready() -> void:
	api = BiliApiS.new()
	api.progress.connect(_on_api_progress)
	add_child(api)
	var _t0 := Time.get_ticks_msec()
	_apply_theme()
	print("[boot] theme %d ms" % (Time.get_ticks_msec() - _t0))
	_load_settings()
	_refresh_slider_labels()
	_setup_history_menus()
	help_block.gui_input.connect(_on_help_block_gui_input)
	_refresh_sub_options()
	# 字体注册表查询耗时，延后一帧执行让窗口先显示
	_populate_font_options.call_deferred()
	_apply_screen_scale()
	print("[boot] scene-ready %d ms (ticks since engine start: %d)" % [Time.get_ticks_msec() - _t0, Time.get_ticks_msec()])

## 屏幕分辨率自适应缩放：1080P=1倍、4K=2倍（等比，保证视觉密度一致）
## 编辑器运行调试时窗口由编辑器托管（Embedded Game View 无法移动窗口，
## 缩放会导致界面被裁切），因此仅独立运行/导出时生效
func _apply_screen_scale() -> void:
	if _is_editor_run():
		return
	var screen := DisplayServer.screen_get_usable_rect(DisplayServer.SCREEN_PRIMARY)
	var h := screen.size.y
	var scale := clampf(h / 1080.0, 1.0, 2.0)
	var win := get_window()
	# 基础设计尺寸（读取 project.godot，避免硬编码与设置不一致）
	var base := Vector2i(
		int(ProjectSettings.get_setting("display/window/size/viewport_width", 1024)),
		int(ProjectSettings.get_setting("display/window/size/viewport_height", 630))
	)
	var scaled := Vector2i(int(base.x * scale), int(base.y * scale))
	# 窗口实际尺寸跟随缩放（不超出屏幕可用区）
	var target := Vector2i(mini(scaled.x, screen.size.x), mini(scaled.y, screen.size.y))
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.min_size = scaled
	win.size = target
	# 居中到屏幕
	win.call_deferred("set_position", screen.position + (screen.size - target) / 2)
	_log("已按屏幕分辨率缩放界面：×%.2f（窗口 %d×%d）" % [scale, target.x, target.y], "dim")

func _is_editor_run() -> bool:
	# 用调试标记判断：编辑器调试运行时 debug 标记为真
	return OS.is_debug_build() and EngineDebugger.is_active()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_wait_font_thread()
		_save_settings()
		get_tree().quit()

# ================= 按钮/控件回调（信号在 tscn 中连接） =================

func _on_link_submitted(_text: String) -> void:
	_do_parse()

func _on_browse_video() -> void:
	dlg_video.popup_centered_ratio(0.6)

func _on_browse_pp() -> void:
	dlg_pp.popup_centered_ratio(0.6)

func _on_video_selected(path: String) -> void:
	video_input.text = path
	video_history = _push_history(video_history, path)
	_refresh_history_menus()

## 刷新字幕来源下拉框：不合并 / 外部字幕文件
func _refresh_sub_options() -> void:
	sub_option.clear()
	sub_option.add_item("不合并（仅弹幕）")
	if sub_external_path != "":
		sub_option.add_item("外部字幕：%s" % sub_external_path.get_file())
	else:
		sub_option.add_item("外部字幕文件…")
	match sub_kind:
		"none":
			sub_option.select(SUB_IDX_NONE)
		"external":
			sub_option.select(SUB_IDX_EXTERNAL)
		_:
			sub_kind = "none"
			sub_option.select(SUB_IDX_NONE)

func _on_sub_option(idx: int) -> void:
	if idx == SUB_IDX_EXTERNAL:
		sub_kind = "external"
		if sub_external_path == "" or not FileAccess.file_exists(sub_external_path):
			_on_browse_sub()
		return
	sub_kind = "none"

func _on_browse_sub() -> void:
	sub_dialog.popup_centered_ratio(0.6)

func _on_sub_selected(path: String) -> void:
	sub_external_path = path
	sub_kind = "external"
	_refresh_sub_options()
	_log("已选择外部字幕：%s" % path, "dim")

func _on_substyle_mode(idx: int) -> void:
	var custom := idx == 1
	sub_font_option.disabled = not custom
	sub_size_spin.editable = custom
	sub_color_option.disabled = not custom

func _on_pp_selected(path: String) -> void:
	pp_input.text = path

func _on_opacity_changed(value: float) -> void:
	lbl_opacity.text = "%d%%" % int(roundf(value * 100.0))

var _sub_font_pending := ""

func _selected_sub_font() -> String:
	var idx := sub_font_option.selected
	if idx >= 0 and idx < sub_font_option.item_count:
		return sub_font_option.get_item_text(idx)
	return "Microsoft YaHei"

func _on_speed_changed(_idx: int) -> void:
	pass # 选项值直接由 _speed_mult() 计算

func _on_area_changed(_idx: int) -> void:
	pass # 选项值直接由 _area_frac() 计算

func _speed_mult() -> float:
	var i := slider_speed.selected
	if i >= 0 and i < SPEED_STEPS.size():
		return SPEED_STEPS[i]
	return 1.0

func _area_frac() -> float:
	var i := slider_area.selected
	if i >= 0 and i < AREA_STEPS.size():
		return AREA_STEPS[i]
	return 0.75

func _on_clear_cookie() -> void:
	input_cookie.text = ""
	_log("Cookie 已清空", "ok")

func _on_show_help_about() -> void:
	if help_about_dialog.visible:
		return
	var card: Control = help_about_dialog.get_node("Margin/Panel")
	# 关键：窗口出现的第一帧就要是全透明，避免先闪出一帧实心卡片
	_kill_help_tween()
	card.modulate.a = 0.0
	help_block.show()
	help_about_dialog.popup_centered()
	await get_tree().process_frame
	# 布局完成后再设缩放/初始位移（此刻 alpha 还是 0，看不见跳变）
	card.pivot_offset = card.size / 2.0
	card.scale = Vector2(0.94, 0.94)
	var target_pos := help_about_dialog.position
	help_about_dialog.position = target_pos + Vector2i(0, 14)
	_kill_help_tween()
	_help_tween = create_tween().set_parallel(true)
	# 以透明度为主：透明 → 实体
	_help_tween.tween_property(card, "modulate:a", 1.0, 0.22) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_help_tween.tween_property(card, "scale", Vector2.ONE, 0.26) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_help_tween.tween_property(help_about_dialog, "position", target_pos, 0.26) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _on_help_about_close() -> void:
	_close_help_about()

func _close_help_about() -> void:
	if not help_about_dialog.visible:
		return
	var card: Control = help_about_dialog.get_node("Margin/Panel")
	_kill_help_tween()
	_help_tween = create_tween().set_parallel(true)
	# 对称地：实体 → 透明
	_help_tween.tween_property(card, "modulate:a", 0.0, 0.16) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_help_tween.tween_property(card, "scale", Vector2(0.97, 0.97), 0.16) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_help_tween.chain().tween_callback(func() -> void:
		help_about_dialog.hide()
		help_block.hide()
		card.scale = Vector2.ONE
		card.modulate.a = 1.0
	)

func _kill_help_tween() -> void:
	if _help_tween != null and _help_tween.is_valid():
		_help_tween.kill()
	_help_tween = null

func _unhandled_input(event: InputEvent) -> void:
	if help_about_dialog.visible and event is InputEventKey \
			and event.pressed and event.keycode == KEY_ESCAPE:
		_close_help_about()
		get_viewport().set_input_as_handled()

## 点击弹窗之外的任意位置：关闭帮助/关于界面
func _on_help_block_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_help_about()

func _on_quit() -> void:
	_wait_font_thread()
	_save_settings()
	get_tree().quit()

func _refresh_slider_labels() -> void:
	_on_opacity_changed(slider_opacity.value)

# ================= 历史记录 =================

func _setup_history_menus() -> void:
	link_history_btn.get_popup().index_pressed.connect(_on_link_history_picked)
	video_history_btn.get_popup().index_pressed.connect(_on_video_history_picked)
	_refresh_history_menus()

func _refresh_history_menus() -> void:
	var lp := link_history_btn.get_popup()
	lp.clear()
	for i in link_history.size():
		var entry: Dictionary = link_history[i]
		var title := str(entry.get("title", ""))
		if title == "":
			title = str(entry.get("link", ""))
		lp.add_item("%d. %s" % [i + 1, title])
	if link_history.is_empty():
		lp.add_item("（暂无记录，解析成功的链接会自动保存）", 0)
		lp.set_item_disabled(0, true)
	var vp := video_history_btn.get_popup()
	vp.clear()
	for i in video_history.size():
		vp.add_item("%d. %s" % [i + 1, video_history[i]])
	if video_history.is_empty():
		vp.add_item("（暂无记录，选过的视频会自动保存）", 0)
		vp.set_item_disabled(0, true)

func _on_link_history_picked(idx: int) -> void:
	if idx >= 0 and idx < link_history.size():
		var entry: Dictionary = link_history[idx]
		link_input.text = str(entry.get("link", ""))
		_do_parse()

func _on_video_history_picked(idx: int) -> void:
	if idx >= 0 and idx < video_history.size():
		video_input.text = video_history[idx]

## 插入一条链接历史（按链接去重置顶，限 HISTORY_MAX 条；记录标题）
func _push_link_history(link: String, title: String) -> void:
	var link_ := link.strip_edges()
	if link_.is_empty():
		return
	var out: Array = []
	out.append({"link": link_, "title": title.strip_edges()})
	for v in link_history:
		if str((v as Dictionary).get("link", "")) != link_ and out.size() < HISTORY_MAX:
			out.append(v)
	link_history = out
	_refresh_history_menus()

## 插入一条视频路径历史（置顶去重，限 HISTORY_MAX 条）
func _push_history(arr: PackedStringArray, value: String) -> PackedStringArray:
	var out := PackedStringArray()
	out.append(value)
	for v in arr:
		if v != value and out.size() < HISTORY_MAX:
			out.append(v)
	return out

# ================= 主题（统一深色文字，解决白底看不清） =================

func _apply_theme() -> void:
	var t := Theme.new()
	t.default_font_size = 12
	# 全局字体：微软雅黑（SystemFont 运行时引用系统字体，无需打包字体文件）
	var ui_font := SystemFont.new()
	ui_font.font_names = PackedStringArray(["Microsoft YaHei", "微软雅黑", "Microsoft YaHei UI", "Segoe UI"])
	t.default_font = ui_font

	t.set_color("font_color", "Label", C_TEXT)

	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(state, "Button", C_TEXT)
	# 禁用态文字：保持可读的中灰（默认值过浅，白底上几乎不可见）
	t.set_color("font_disabled_color", "Button", Color("9ca3af"))
	t.set_stylebox("normal", "Button", _flat_btn(Color("fdf8fa"), C_BORDER))
	t.set_stylebox("hover", "Button", _flat_btn(Color("fdf0f4"), Color("f19db8")))
	t.set_stylebox("pressed", "Button", _flat_btn(Color("fbdce8"), Color("f19db8")))
	t.set_stylebox("disabled", "Button", _flat_btn(Color("f8f4f6"), C_BORDER))

	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(state, "CheckBox", C_TEXT)
	t.set_color("font_disabled_color", "CheckBox", Color("9ca3af"))
	# 悬停时底框不消失：normal/hover/pressed 均保留背景，仅颜色微高亮
	var cb_n := _flat_btn(Color("ffffff"), Color.TRANSPARENT)
	cb_n.content_margin_left = 6
	cb_n.content_margin_right = 6
	cb_n.content_margin_top = 4
	cb_n.content_margin_bottom = 4
	var cb_h := cb_n.duplicate()
	cb_h.bg_color = Color("fdf0f4")
	var cb_p := cb_n.duplicate()
	cb_p.bg_color = Color("fbdce8")
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		t.set_stylebox(st, "CheckBox", cb_n)
	t.set_stylebox("hover", "CheckBox", cb_h)
	t.set_stylebox("hover_pressed", "CheckBox", cb_h)
	t.set_stylebox("pressed", "CheckBox", cb_p)
	t.set_stylebox("hover_pressed", "CheckBox", cb_p)
	# MenuButton（历史按钮）与 Button 同样式
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		t.set_stylebox(st, "MenuButton", _flat_btn(Color("fdf8fa"), C_BORDER))
	t.set_stylebox("hover", "MenuButton", _flat_btn(Color("fdf0f4"), Color("f19db8")))
	t.set_stylebox("pressed", "MenuButton", _flat_btn(Color("fbdce8"), Color("f19db8")))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(state, "MenuButton", C_TEXT)
	t.set_color("font_disabled_color", "MenuButton", Color("9ca3af"))

	var le := _flat_btn(Color("ffffff"), C_BORDER)
	le.set_corner_radius_all(6)
	le.content_margin_left = 8
	le.content_margin_right = 8
	le.content_margin_top = 4
	le.content_margin_bottom = 4
	var le_focus: StyleBoxFlat = le.duplicate()
	le_focus.border_color = C_PRIMARY
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", le_focus)
	t.set_stylebox("read_only", "LineEdit", le)
	t.set_color("font_color", "LineEdit", C_TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color("94a3b8"))

	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(state, "OptionButton", C_TEXT)
	t.set_stylebox("normal", "OptionButton", le)
	t.set_stylebox("hover", "OptionButton", le_focus)
	t.set_stylebox("pressed", "OptionButton", le_focus)
	t.set_stylebox("focus", "OptionButton", le_focus)
	t.set_stylebox("disabled", "OptionButton", le)

	t.set_color("font_color", "PopupMenu", C_TEXT)
	t.set_color("font_hover_color", "PopupMenu", C_TEXT)
	t.set_color("font_pressed_color", "PopupMenu", C_TEXT)
	t.set_color("font_hover_pressed_color", "PopupMenu", C_TEXT)
	t.set_color("font_disabled_color", "PopupMenu", Color("9ca3af"))
	t.set_color("font_separator_color", "PopupMenu", C_BORDER)
	var pm := _flat_btn(Color("ffffff"), C_BORDER)
	pm.set_corner_radius_all(6)
	pm.content_margin_top = 4
	pm.content_margin_bottom = 4
	t.set_stylebox("panel", "PopupMenu", pm)
	t.set_stylebox("hover", "PopupMenu", _flat_btn(Color("fdf0f4"), Color.TRANSPARENT))

	t.set_color("default_color", "RichTextLabel", C_TEXT)
	t.set_color("title_color", "AcceptDialog", C_TEXT)

	# 悬停提示（tooltip）：浅色底 + 深色字，避免默认深色底看不清
	t.set_color("font_color", "TooltipLabel", C_TEXT)
	var tip := StyleBoxFlat.new()
	tip.bg_color = Color("fffef5")
	tip.border_color = Color("e2d39a")
	tip.set_border_width_all(1)
	tip.set_corner_radius_all(6)
	tip.content_margin_left = 8
	tip.content_margin_right = 8
	tip.content_margin_top = 5
	tip.content_margin_bottom = 5
	t.set_stylebox("panel", "TooltipPanel", tip)
	# 帮助/关于弹窗（独立 Window）：继承主题保证深色文字一致
	# 背景/边框置空，避免弹出的瞬间出现一圈深色边框或实心底色
	var empty_sb := StyleBoxEmpty.new()
	t.set_stylebox("panel", "Window", empty_sb)
	t.set_stylebox("embedded_border", "Window", empty_sb)
	help_about_dialog.add_theme_stylebox_override("panel", empty_sb)
	help_about_dialog.add_theme_stylebox_override("embedded_border", empty_sb)
	help_about_dialog.theme = t

	theme = t

func _flat_btn(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb

# ================= 设置持久化 =================

func _collect_cfg() -> Dictionary:
	return {
		"show_scroll": chk_scroll.button_pressed,
		"show_top": chk_top.button_pressed,
		"show_bottom": chk_bottom.button_pressed,
		"font_size": spin_font.value,
		"opacity": slider_opacity.value,
		"speed_mult": _speed_mult(),
		"scroll_area": _area_frac(),
		"fix_duration": spin_fix.value,
		"font": _selected_font(),
		"cookie": input_cookie.text.strip_edges(),
		"potplayer": pp_input.text.strip_edges(),
		"auto_launch": auto_launch.button_pressed,
		"sub_kind": sub_kind,
		"sub_external": sub_external_path,
		"substyle_mode": substyle_mode.selected,
		"subfont": _selected_sub_font(),
		"subsize": sub_size_spin.value,
		"subcolor": sub_color_option.selected,
		"link_history": link_history,
		"video_history": video_history,
		"font_cache": _font_cache,
	}

func _load_settings() -> void:
	if not FileAccess.file_exists(SettingsPath):
		return
	var f := FileAccess.open(SettingsPath, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if data == null or not (data is Dictionary):
		return
	spin_font.value = float(data.get("font_size", 40))
	slider_opacity.value = float(data.get("opacity", 1.0))
	slider_speed.selected = _speed_idx_from(float(data.get("speed_mult", 1.0)))
	slider_area.selected = _area_idx_from(float(data.get("scroll_area", 0.75)))
	spin_fix.value = float(data.get("fix_duration", 5.0))
	chk_scroll.button_pressed = bool(data.get("show_scroll", true))
	chk_top.button_pressed = bool(data.get("show_top", true))
	chk_bottom.button_pressed = bool(data.get("show_bottom", true))
	input_cookie.text = str(data.get("cookie", ""))
	pp_input.text = str(data.get("potplayer", ""))
	auto_launch.button_pressed = bool(data.get("auto_launch", true))
	sub_external_path = str(data.get("sub_external", ""))
	sub_kind = str(data.get("sub_kind", "none"))
	if sub_kind == "external" and (sub_external_path == "" or not FileAccess.file_exists(sub_external_path)):
		sub_kind = "none"
	substyle_mode.selected = int(data.get("substyle_mode", 0))
	sub_size_spin.value = float(data.get("subsize", 55.0))
	sub_color_option.selected = clampi(int(data.get("subcolor", 0)), 0, SUB_COLORS.size() - 1)
	_on_substyle_mode(substyle_mode.selected)
	_sub_font_pending = str(data.get("subfont", "Microsoft YaHei"))
	var fc: Array = data.get("font_cache", [])
	_font_cache = PackedStringArray()
	for fname in fc:
		_font_cache.append(str(fname))
	link_history = _load_link_history(data.get("link_history", []))
	video_history = _arr_to_psa(data.get("video_history", []))
	_select_font(str(data.get("font", "Microsoft YaHei")))

func _save_settings() -> void:
	var f := FileAccess.open(SettingsPath, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(_collect_cfg(), "  "))
	f.close()

static func _arr_to_psa(arr) -> PackedStringArray:
	var out := PackedStringArray()
	if arr is Array:
		for v in arr:
			if v is String and not v.is_empty():
				out.append(v)
	return out

## 读取链接历史：兼容旧格式（纯字符串数组）与新格式（link/title 字典）
static func _load_link_history(arr) -> Array:
	var out: Array = []
	if arr is Array:
		for v in arr:
			if v is Dictionary:
				var link := str(v.get("link", ""))
				if not link.is_empty():
					out.append({"link": link, "title": str(v.get("title", ""))})
			elif v is String and not v.is_empty():
				out.append({"link": v, "title": ""}) # 旧格式：无标题
	return out

# ================= 主流程 =================

func _on_api_progress(msg: String) -> void:
	_log(msg, "dim")

func _log(msg: String, level: String = "info") -> void:
	var color := "#334155"
	match level:
		"ok": color = "#16a34a"
		"err": color = "#dc2626"
		"dim": color = "#64748b"
	log_text.append_text("[color=%s]%s[/color]\n" % [color, msg.replace("[", "［").replace("]", "］")])

func _set_busy(busy: bool) -> void:
	parse_btn.disabled = busy
	convert_btn.disabled = busy
	update_style_btn.disabled = busy or _last_danmaku.is_empty()

func _do_parse() -> void:
	var raw := link_input.text
	var parsed: Dictionary = BiliLink.parse(raw)
	if not parsed.ok:
		_log("链接解析失败：" + str(parsed.err), "err")
		return
	_set_busy(true)
	status_label.text = "解析中…"
	if parsed.kind == "short":
		_log("检测到 b23.tv 短链，解析跳转…", "dim")
		var r: Dictionary = await api.resolve_short(str(parsed.url))
		if not r.ok:
			_set_busy(false)
			status_label.text = ""
			_log("短链解析失败：" + str(r.err), "err")
			return
		parsed = BiliLink.parse(str(r.url))
		if not parsed.ok:
			_set_busy(false)
			status_label.text = ""
			_log("短链指向的内容无法识别：" + str(parsed.err), "err")
			return

	var result: Dictionary = {}
	if parsed.kind == "video":
		result = await api.resolve_video(str(parsed.get("bvid", "")), int(parsed.get("aid", 0)), int(parsed.get("p", 1)))
	else:
		result = await api.resolve_bangumi(int(parsed.get("ep", 0)), int(parsed.get("ss", 0)), int(parsed.get("ep_param", 0)))
	_set_busy(false)
	status_label.text = ""
	if not result.ok:
		_log("解析失败：" + str(result.err), "err")
		resolved = {}
		title_label.text = "未解析视频"
		detail_label.text = "贴上链接后点击「解析」"
		return

	resolved = result
	var title := str(result.get("title", result.get("season_title", "")))
	_push_link_history(link_input.text, title)
	if resolved.kind == "video":
		title_label.text = str(resolved.title)
		var part_info := "第 %d/%d P：%s" % [resolved.page, resolved.page_count, resolved.part]
		if resolved.page_count > 1:
			part_info += "（如需其他分P，链接里带 ?p=分P序号）"
		detail_label.text = "%s ｜ 时长 %s ｜ 弹幕cid %d" % [part_info, _fmt_time(resolved.duration), resolved.cid]
		_log("解析成功：%s（%s）" % [resolved.title, part_info], "ok")
	else:
		title_label.text = str(resolved.season_title)
		detail_label.text = "第 %s 集：%s ｜ 共 %d 集 ｜ 时长 %s" % [
			resolved.index, resolved.ep_title, resolved.ep_count, _fmt_time(resolved.duration)]
		if resolved.ep_count > 1:
			detail_label.text += "（如需其他集，链接里带 ep=集编号）"
		_log("解析成功：%s 第%s集（时长 %s）" % [resolved.season_title, resolved.index, _fmt_time(resolved.duration)], "ok")

func _do_convert() -> void:
	if resolved.is_empty():
		_log("请先解析链接", "err")
		return
	var video := video_input.text.strip_edges()
	if video.is_empty() or not FileAccess.file_exists(video):
		_log("请先选择存在的本地视频文件", "err")
		return
	if sub_kind == "external" and (sub_external_path == "" or not FileAccess.file_exists(sub_external_path)):
		_log("所选外部字幕文件不存在，请重新选择", "err")
		return
	# —— 加载字幕（可选合并）——
	var sub_data := {}
	if sub_kind == "external":
		status_label.text = "读取字幕中…"
		_log("读取外部字幕：%s" % sub_external_path, "dim")
		sub_data = SubMerge.parse_file(sub_external_path)
		if not sub_data.get("ok", false):
			_log("字幕解析失败：" + str(sub_data.get("err", "")), "err")
			status_label.text = ""
			return
		_log("字幕解析完成：%d 条字幕事件" % int(sub_data.get("count", sub_data.get("events", []).size())), "dim")
	_set_busy(true)
	_save_settings()
	api.cookie = input_cookie.text.strip_edges()
	status_label.text = "拉取弹幕中…"
	_log("开始拉取弹幕（cid=%d，时长 %s）…" % [resolved.cid, _fmt_time(resolved.duration)], "dim")
	var r: Dictionary = await api.fetch_danmaku(resolved.cid, float(resolved.duration))
	if not r.ok:
		_set_busy(false)
		status_label.text = ""
		_log("弹幕拉取失败：" + str(r.err), "err")
		return
	var danmaku: Array = r.danmaku
	if danmaku.is_empty():
		_set_busy(false)
		status_label.text = ""
		_log("该视频没有拉到任何弹幕", "err")
		return
	_log("共拉到 %d 条弹幕，正在生成 ASS 字幕…" % danmaku.size(), "dim")

	var out_path := _target_ass_path(video)
	# 防覆盖：合并的外部字幕恰为输出同名 .ass 时改存 .danmu.ass
	if sub_kind == "external" and out_path == sub_external_path:
		out_path = video.get_basename() + ".danmu.ass"
		_log("输出路径与所选字幕相同，改存：%s" % out_path, "dim")
	var save_r := _render_and_save(danmaku, sub_data, out_path)
	if not save_r.ok:
		_set_busy(false)
		status_label.text = ""
		_log(str(save_r.err), "err")
		return

	# 记录本次转换现场，供「更新弹幕样式」免拉取重新渲染
	_last_danmaku = danmaku
	_last_out_path = out_path
	_last_used_sub = not sub_data.is_empty()
	if _last_used_sub:
		_last_sub_path = sub_external_path

	status_label.text = "转换完成"
	_set_busy(false)
	_log("字幕已保存：%s" % out_path, "ok")
	_log_stats(save_r.gen.stats, save_r.sub_stats)
	_log("PotPlayer 打开视频即可显示弹幕（同名自动加载）；若未自动加载，请手动拖入该 ASS 文件。", "dim")

	if auto_launch.button_pressed:
		_launch_potplayer(video)

## 弹幕 → ASS（可选合并外部字幕）并写盘；返回 {ok, err, gen, sub_stats}
func _render_and_save(danmaku: Array, sub_data: Dictionary, out_path: String) -> Dictionary:
	# 字幕合并时：弹幕层置于字幕之上，且每条弹幕禁止自动换行（保护通道布局）
	var gen_cfg := _collect_cfg()
	if not sub_data.is_empty():
		var max_layer := 0
		for e in sub_data.get("events", []):
			if sub_data.get("format", "") == "ass":
				max_layer = maxi(max_layer, int(e.get("layer", 0)))
		gen_cfg["layer"] = max_layer + 1
		gen_cfg["q2"] = true
	var gen: Dictionary = Danmaku2Ass.generate(danmaku, gen_cfg)
	var final_ass := str(gen.ass)
	var sub_stats := {}
	if not sub_data.is_empty():
		var merged: Dictionary = SubMerge.merge(str(gen.ass), sub_data, _sub_style_cfg())
		final_ass = str(merged.ass)
		sub_stats = merged.get("stats", {})
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "err": "无法写入字幕文件：" + out_path}
	f.store_string(final_ass)
	f.close()
	return {"ok": true, "gen": gen, "sub_stats": sub_stats}

## 「更新弹幕样式」：不重新拉取弹幕，按当前参数重新渲染并写回最近生成的 ASS
func _on_update_style() -> void:
	if _last_danmaku.is_empty() or _last_out_path == "":
		_log("请先完成一次「转换」，之后才能把最新参数更新到 ASS 文件", "err")
		return
	if not FileAccess.file_exists(_last_out_path):
		_log("上次的 ASS 文件已不存在：%s" % _last_out_path, "err")
		return
	_set_busy(true)
	status_label.text = "更新弹幕样式…"
	# 上次合并过外部字幕：重新读取最新内容，读不到则仅更新弹幕样式
	var sub_data := {}
	if _last_used_sub:
		if _last_sub_path != "" and FileAccess.file_exists(_last_sub_path):
			sub_data = SubMerge.parse_file(_last_sub_path)
			if not sub_data.get("ok", false):
				_log("外部字幕重新读取失败，本次仅更新弹幕：" + str(sub_data.get("err", "")), "dim")
				sub_data = {}
		else:
			_log("上次的外部字幕文件已不存在，本次仅更新弹幕", "dim")
	var save_r := _render_and_save(_last_danmaku, sub_data, _last_out_path)
	if not save_r.ok:
		_set_busy(false)
		status_label.text = ""
		_log(str(save_r.err), "err")
		return
	status_label.text = "样式已更新"
	_set_busy(false)
	_log("已按当前弹幕参数更新：%s" % _last_out_path, "ok")
	_log_stats(save_r.gen.stats, save_r.sub_stats)

func _log_stats(stats: Dictionary, sub_stats: Dictionary) -> void:
	_log("统计：写入 %d 条弹幕（滚动/顶部/底部），彩色弹幕 %d 条；跳过高级弹幕 %d 条，密集时段延迟补发 %d 条，排队超时丢弃 %d 条"
		% [stats.used, stats.colorful, stats.advanced, stats.delayed, stats.dropped_scroll + stats.dropped_fix], "dim")
	if not sub_stats.is_empty():
		_log("已合并字幕：%d 条字幕事件，%d 个字幕样式" % [int(sub_stats.get("sub_events", 0)), int(sub_stats.get("sub_styles", 0))], "ok")

## 字幕样式配置（供 subtitle_merge 使用）
func _sub_style_cfg() -> Dictionary:
	var color := "#FFFFFF"
	var ci := sub_color_option.selected
	if ci >= 0 and ci < SUB_COLORS.size():
		color = SUB_COLORS[ci]
	return {
		"mode": "custom" if substyle_mode.selected == 1 else "original",
		"font": _selected_sub_font(),
		"font_size": sub_size_spin.value,
		"color": color,
	}

## 字幕输出路径：优先与视频同名（PotPlayer 自动加载）；
## 若同名 .ass 已存在且不是本工具生成的，则改存「视频名.danmu.ass」避免覆盖用户字幕
func _target_ass_path(video: String) -> String:
	var target := video.get_basename() + ".ass"
	if FileAccess.file_exists(target):
		var f := FileAccess.open(target, FileAccess.READ)
		if f != null:
			var head := f.get_as_text()
			f.close()
			if head.contains(Marker):
				return target # 本工具生成的旧文件，直接覆盖更新
		return video.get_basename() + ".danmu.ass"
	return target

func _launch_potplayer(video: String) -> void:
	var exe := pp_input.text.strip_edges()
	if exe.is_empty() or not FileAccess.file_exists(exe):
		exe = detect_potplayer()
		if exe != "":
			pp_input.text = exe
	if exe.is_empty():
		_log("未找到 PotPlayer，请手动指定路径（不影响字幕生成）", "err")
		return
	var pid := OS.create_process(exe, [video])
	if pid > 0:
		_log("已启动 PotPlayer 播放：%s" % video, "ok")
	else:
		_log("PotPlayer 启动失败，请手动打开视频", "err")

func _on_detect_potplayer() -> void:
	var exe := detect_potplayer()
	if exe.is_empty():
		_log("自动检测未找到 PotPlayer，请点「浏览…」手动指定", "err")
	else:
		pp_input.text = exe
		_log("已检测到 PotPlayer：" + exe, "ok")

## 检测 PotPlayer 安装位置（常见目录 + 注册表 App Paths）
func detect_potplayer() -> String:
	var candidates := [
		"C:/Program Files/PotPlayer/PotPlayerMini64.exe",
		"C:/Program Files (x86)/PotPlayer/PotPlayerMini64.exe",
		"C:/Program Files/DAUM/PotPlayer/PotPlayerMini64.exe",
		"C:/Program Files (x86)/DAUM/PotPlayer/PotPlayerMini64.exe",
	]
	for c in candidates:
		if FileAccess.file_exists(c):
			return c
	var out := []
	OS.execute("reg", ["query", "HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\App Paths\\PotPlayerMini64.exe", "/ve"], out, true, true)
	if out.size() > 0:
		var re := RegEx.new()
		if re.compile("[A-Za-z]:\\\\[^\\r\\n]+\\.exe") == OK:
			var m := re.search(str(out[0]))
			if m and FileAccess.file_exists(m.get_string()):
				return m.get_string()
	return ""

func _fmt_time(sec: float) -> String:
	var s := int(sec)
	return "%d:%02d:%02d" % [s / 3600, (s % 3600) / 60, s % 60]

# ================= 默认值与系统字体 =================

## 恢复默认参数（与 B 站网页端弹幕默认样式一致）
func _reset_danmaku_defaults() -> void:
	chk_scroll.button_pressed = true
	chk_top.button_pressed = true
	chk_bottom.button_pressed = true
	spin_font.value = 40.0
	slider_opacity.value = 1.0
	slider_speed.selected = DEFAULT_SPEED_IDX
	slider_area.selected = DEFAULT_AREA_IDX
	spin_fix.value = 5.0
	_select_font("Microsoft YaHei")
	_refresh_slider_labels()
	_log("已恢复默认弹幕参数（与 B 站网页端默认样式一致）", "ok")

func _speed_idx_from(v: float) -> int:
	var best := 0
	var dist := 99.0
	for i in SPEED_STEPS.size():
		var d := absf(SPEED_STEPS[i] - v)
		if d < dist:
			dist = d
			best = i
	return best

func _area_idx_from(v: float) -> int:
	var best := DEFAULT_AREA_IDX
	var dist := 99.0
	for i in AREA_STEPS.size():
		var d := absf(AREA_STEPS[i] - v)
		if d < dist:
			dist = d
			best = i
	return best

func _populate_font_options() -> void:
	if _font_cache.is_empty():
		var _tf := Time.get_ticks_msec()
		_font_cache = _list_system_fonts()
		print("[boot] font-enum sync %d ms (%d fonts)，已写入缓存" % [Time.get_ticks_msec() - _tf, _font_cache.size()])
		_fill_font_options(_font_cache, _sub_font_pending)
		_save_settings() # 缓存立即落盘，下次启动免枚举
	else:
		print("[boot] font-enum cached %d fonts (0 ms)" % _font_cache.size())
		_fill_font_options(_font_cache, _sub_font_pending)
		_refresh_font_cache_async()

## 填充两个字体下拉；prefer_sub 为启动时暂存的字幕字体设置
func _fill_font_options(fonts: PackedStringArray, prefer_sub := "") -> void:
	var keep_font := _selected_font()
	var keep_sub := _selected_sub_font()
	font_option.clear()
	sub_font_option.clear()
	for f in fonts:
		font_option.add_item(f)
		sub_font_option.add_item(f)
	_select_font(keep_font)
	var target := prefer_sub if prefer_sub != "" else keep_sub
	for i in sub_font_option.item_count:
		if sub_font_option.get_item_text(i) == target:
			sub_font_option.select(i)
			break
		elif i == sub_font_option.item_count - 1:
			sub_font_option.select(0)

# ---------- 字体列表缓存与后台刷新 ----------
var _font_cache: PackedStringArray = PackedStringArray()
var _font_thread: Thread = null

## 后台线程重新枚举系统字体，完成后在主线程校验缓存并静默更新
func _refresh_font_cache_async() -> void:
	if _font_thread != null and _font_thread.is_started():
		return
	_font_thread = Thread.new()
	_font_thread.start(func() -> PackedStringArray:
		var fonts := _list_system_fonts()
		_font_enum_done.call_deferred(fonts)
		return fonts)

func _font_enum_done(fonts: PackedStringArray) -> void:
	if _font_thread != null and _font_thread.is_started():
		_font_thread.wait_to_finish()
	_font_thread = null
	if fonts == _font_cache:
		return
	_font_cache = fonts
	_fill_font_options(fonts)
	_save_settings()

## 退出前确保字体枚举线程已结束
func _wait_font_thread() -> void:
	if _font_thread != null and _font_thread.is_started():
		_font_thread.wait_to_finish()
	_font_thread = null

func _select_font(font_name: String) -> void:
	for i in font_option.item_count:
		if font_option.get_item_text(i) == font_name:
			font_option.select(i)
			return
	if font_option.item_count > 0:
		font_option.select(0)

func _selected_font() -> String:
	var idx := font_option.selected
	if idx >= 0 and idx < font_option.item_count:
		return font_option.get_item_text(idx)
	return "Microsoft YaHei"

## 从注册表读取系统已安装字体（用户字体 + 全机字体），返回去重排序的字体族名列表
func _list_system_fonts() -> PackedStringArray:
	var families := {}
	var roots := [
		r"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts",
		r"HKEY_CURRENT_USER\Software\Microsoft\Windows NT\CurrentVersion\Fonts",
	]
	var out := []
	var re_suffix := RegEx.new()
	var re_variant := RegEx.new()
	re_suffix.compile("\\s*\\([^)]*\\)$") # 去掉 (TrueType) 等文件类型后缀
	re_variant.compile("\\s+(Bold|Italic|Bold Italic|Light|Medium|Black|Thin|ExtraBold|ExtraLight|SemiBold|Regular|Oblique)$") # 去掉字重变体
	for root in roots:
		out.clear()
		OS.execute("reg", ["query", root], out, true, true)
		if out.is_empty():
			continue
		for line in str(out[0]).split("\n"):
			if not line.contains("REG_SZ"):
				continue
			var family: String = line.split("REG_SZ")[0].strip_edges()
			family = re_suffix.sub(family, "", true)
			if family.contains(" & "):
				family = family.split(" & ")[0] # "Microsoft YaHei & Microsoft YaHei UI" 取第一族
			family = re_variant.sub(family, "", true)
			if family != "":
				families[family] = true
	if families.is_empty():
		# 注册表读取失败时的常见字体兜底列表
		for f in ["Microsoft YaHei", "Microsoft YaHei UI", "SimHei", "SimSun", "KaiTi",
				"FangSong", "DengXian", "Arial", "Segoe UI", "Consolas", "Tahoma"]:
			families[f] = true
	var arr: Array = families.keys()
	arr.sort()
	var result := PackedStringArray()
	for f in arr:
		result.append(str(f))
	return result
