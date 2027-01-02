## ===== 开始界面 / 设置 / 结算档案共用的面板与按钮样式 =====
## 深色硬边面板 + 金色焦点下划线，与像素字体 IPix 搭配；不新增主题资源文件。
## 作战简报风格：窗口用旧纸面（paper_*），剧情对话用黑金通讯条（comm_*）。
extends RefCounted
class_name MenuStyle

const Motion = preload("res://scene/ui/menu_motion.gd")
const FONT_PATH: String = "res://resources/font/IPix.ttf"
const GOLD: Color = Color("f2cc65")
const INK: Color = Color("e8e4d8")
const DIM: Color = Color("7d8290")
const PANEL_BG: Color = Color(0.055, 0.063, 0.086, 0.96)
const PANEL_EDGE: Color = Color("3a4252")
## ===== 作战简报（旧纸）与通讯条样式 =====
const PAPER_TEXTURE_PATH: String = "res://resources/ui/paper_panel.png" ## 由 _tools/assets/pack_paper_panel.py 生成
const PAPER_INK: Color = Color("2a2418") ## 纸面正文墨色
const PAPER_INK_DIM: Color = Color("6b5a38") ## 纸面次要文字
const PAPER_FACE: Color = Color("e8dcb8") ## 纸面按钮底色
const PAPER_ALERT: Color = Color("8a2a1e") ## 纸面上的警示/失败提示（褪色红墨）
const COMM_BG: Color = Color(0.07, 0.07, 0.08, 0.95) ## 通讯条底色
const COMM_PORTRAIT_BG: Color = Color(0.043, 0.043, 0.047, 1.0) ## 通讯条头像槽底色


## 深色面板：2px 边框、无圆角，保持像素风。
static func panel_box(background: Color = PANEL_BG, edge: Color = PANEL_EDGE) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = background
	box.border_color = edge
	box.set_border_width_all(2)
	box.set_content_margin_all(16.0)
	return box


## 菜单按钮：常态透明，悬停/焦点显示金色文字与底边。
static func menu_button(text: String, font_size: int = 22) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	var font: Font = load(FONT_PATH) as Font
	if font != null:
		button.add_theme_font_override("font", font)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", GOLD)
	button.add_theme_color_override("font_focus_color", GOLD)
	button.add_theme_color_override("font_pressed_color", GOLD.darkened(0.2))
	button.add_theme_color_override("font_disabled_color", DIM.darkened(0.3))
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = Color(0, 0, 0, 0)
	normal.set_content_margin_all(6.0)
	normal.content_margin_left = 14.0
	normal.content_margin_right = 14.0
	var active: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	active.bg_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.10)
	active.border_color = GOLD
	active.border_width_bottom = 2
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("disabled", normal)
	button.add_theme_stylebox_override("hover", active)
	button.add_theme_stylebox_override("focus", active)
	button.add_theme_stylebox_override("pressed", active)
	Motion.watch(button)
	return button


## 作战简报纸面：旧纸九宫格（含边缘缺口与右下投影，投影画在内容区外）。
static func paper_panel() -> StyleBox:
	var texture: Texture2D = load(PAPER_TEXTURE_PATH) as Texture2D
	if texture == null:
		return panel_box(PAPER_FACE, PAPER_INK)
	var box: StyleBoxTexture = StyleBoxTexture.new()
	box.texture = texture
	## 九宫格边距需罩住撕边、缺角与左下焚毁区，内容边距避开焦边。
	box.texture_margin_left = 72.0
	box.texture_margin_top = 48.0
	box.texture_margin_right = 72.0
	box.texture_margin_bottom = 80.0
	box.expand_margin_left = 12.0
	box.expand_margin_top = 8.0
	box.expand_margin_right = 12.0
	box.expand_margin_bottom = 12.0
	box.content_margin_left = 60.0
	box.content_margin_right = 48.0
	box.content_margin_top = 32.0
	box.content_margin_bottom = 84.0
	return box


## 残损字迹：轻微晕开 + 噪声侵蚀笔画 + 墨色深浅不匀；纯白顶点色（图标、头像）原样绘制，不改图片。
const WORN_INK_SHADER: String = """
shader_type canvas_item;
uniform float erosion : hint_range(0.0, 1.0) = 0.18;
uniform float blur_texels = 0.55;
varying vec4 vcol;
varying vec2 world;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() {
	vcol = COLOR;
	world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}
void fragment() {
	if (all(greaterThan(vcol.rgb, vec3(0.99)))) {
		COLOR = texture(TEXTURE, UV) * vcol;
	} else {
		vec2 o = TEXTURE_PIXEL_SIZE * blur_texels;
		vec4 t = texture(TEXTURE, UV) * 0.4 + (texture(TEXTURE, UV + vec2(o.x, 0.0)) + texture(TEXTURE, UV - vec2(o.x, 0.0)) + texture(TEXTURE, UV + vec2(0.0, o.y)) + texture(TEXTURE, UV - vec2(0.0, o.y))) * 0.15;
		vec4 c = t * vcol;
		float n = vnoise(world / 2.0) * 0.55 + vnoise(world / 7.0) * 0.45;
		float cut = TEXTURE_PIXEL_SIZE.x > 0.5 ? erosion * 0.35 : erosion;
		c.a *= smoothstep(cut - 0.06, cut + 0.06, n);
		c.a *= mix(TEXTURE_PIXEL_SIZE.x > 0.5 ? 0.9 : 0.72, 1.0, vnoise(world / 23.0));
		COLOR = c;
	}
}
"""
static var _worn_ink: ShaderMaterial = null ## 所有纸面窗口共用一份残损字迹材质
static var _paper_theme: Theme = null ## 纸面窗口共用主题（标签/按钮/页签/滑条/下拉/滚动条）


## 纸面窗口主题：字体与暂停菜单统一（正文/按钮22px），控件改为墨线纸面；稀有度等语义色由宿主另行覆盖。
static func paper_theme() -> Theme:
	if _paper_theme != null:
		return _paper_theme
	var result: Theme = Theme.new()
	var font: Font = load(FONT_PATH) as Font
	if font != null:
		result.default_font = font
	result.default_font_size = 22
	result.set_color("font_color", "Label", PAPER_INK)
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = PAPER_FACE
	normal.border_color = PAPER_INK
	normal.set_border_width_all(2)
	normal.set_content_margin_all(5.0)
	normal.content_margin_left = 14.0
	normal.content_margin_right = 14.0
	var active: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	active.bg_color = PAPER_INK
	for type_name: String in ["Button", "OptionButton", "CheckButton", "CheckBox"]:
		result.set_color("font_color", type_name, PAPER_INK)
		result.set_color("font_hover_color", type_name, PAPER_FACE)
		result.set_color("font_focus_color", type_name, PAPER_FACE)
		result.set_color("font_pressed_color", type_name, PAPER_FACE)
		result.set_color("font_hover_pressed_color", type_name, PAPER_FACE)
		result.set_color("font_disabled_color", type_name, PAPER_INK_DIM)
		result.set_stylebox("normal", type_name, normal)
		result.set_stylebox("disabled", type_name, normal)
		result.set_stylebox("hover", type_name, active)
		result.set_stylebox("focus", type_name, active)
		result.set_stylebox("pressed", type_name, active)
		result.set_stylebox("hover_pressed", type_name, active)
	## 开关：底板常为墨色（白色拨钮在墨底上才看得清开/关），焦点时加纸色描边。
	var plate: StyleBoxFlat = active.duplicate() as StyleBoxFlat
	var plate_focus: StyleBoxFlat = active.duplicate() as StyleBoxFlat
	plate_focus.border_color = PAPER_FACE
	for toggle_type: String in ["CheckButton", "CheckBox"]:
		result.set_color("font_color", toggle_type, PAPER_FACE)
		for state: String in ["normal", "pressed", "disabled"]:
			result.set_stylebox(state, toggle_type, plate)
		for state: String in ["hover", "focus", "hover_pressed"]:
			result.set_stylebox(state, toggle_type, plate_focus)
	## 页签：选中墨底纸字，未选中浅纸墨线；内容区透明露出纸面。
	result.set_stylebox("tab_selected", "TabContainer", active)
	result.set_stylebox("tab_hovered", "TabContainer", active)
	result.set_stylebox("tab_unselected", "TabContainer", normal)
	result.set_stylebox("tab_focus", "TabContainer", StyleBoxEmpty.new())
	var tab_panel: StyleBoxFlat = StyleBoxFlat.new()
	tab_panel.bg_color = Color(0, 0, 0, 0)
	tab_panel.border_color = PAPER_INK
	tab_panel.border_width_top = 2
	result.set_stylebox("panel", "TabContainer", tab_panel)
	result.set_color("font_selected_color", "TabContainer", PAPER_FACE)
	result.set_color("font_hovered_color", "TabContainer", PAPER_FACE)
	result.set_color("font_unselected_color", "TabContainer", PAPER_INK)
	## 滑条：墨色细轨 + 已填充段。
	var track: StyleBoxFlat = StyleBoxFlat.new()
	track.bg_color = Color(PAPER_INK.r, PAPER_INK.g, PAPER_INK.b, 0.25)
	track.content_margin_top = 3.0
	track.content_margin_bottom = 3.0
	var fill: StyleBoxFlat = track.duplicate() as StyleBoxFlat
	fill.bg_color = PAPER_INK
	result.set_stylebox("slider", "HSlider", track)
	result.set_stylebox("grabber_area", "HSlider", fill)
	result.set_stylebox("grabber_area_highlight", "HSlider", fill)
	## 下拉菜单与滚动条。
	var popup: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	popup.set_content_margin_all(4.0)
	result.set_stylebox("panel", "PopupMenu", popup)
	result.set_stylebox("hover", "PopupMenu", active)
	result.set_color("font_color", "PopupMenu", PAPER_INK)
	result.set_color("font_hover_color", "PopupMenu", PAPER_FACE)
	var bar: StyleBoxFlat = StyleBoxFlat.new()
	bar.bg_color = Color(PAPER_INK.r, PAPER_INK.g, PAPER_INK.b, 0.12)
	bar.content_margin_left = 3.0
	bar.content_margin_right = 3.0
	var grabber: StyleBoxFlat = bar.duplicate() as StyleBoxFlat
	grabber.bg_color = PAPER_INK_DIM
	for scroll_type: String in ["VScrollBar", "HScrollBar"]:
		result.set_stylebox("scroll", scroll_type, bar)
		result.set_stylebox("grabber", scroll_type, grabber)
		result.set_stylebox("grabber_highlight", scroll_type, grabber)
		result.set_stylebox("grabber_pressed", scroll_type, grabber)
	_paper_theme = result
	return result


## 共享的残损字迹材质。
static func worn_ink_material() -> ShaderMaterial:
	if _worn_ink == null:
		var shader: Shader = Shader.new()
		shader.code = WORN_INK_SHADER
		_worn_ink = ShaderMaterial.new()
		_worn_ink.shader = shader
	return _worn_ink


## 给纸面窗口内的文字、按钮与分隔线套上残损字迹（列表重建后需再调用一次）。
static func wear_ink(root: Node) -> void:
	if root is Button:
		Motion.watch(root as Button)
	if root is Label or root is Button or root is ColorRect:
		(root as CanvasItem).material = worn_ink_material()
	for child: Node in root.get_children():
		wear_ink(child)


## 纸面按钮：常态浅纸底 + 墨色描边，悬停/焦点反色为墨底纸字。
static func paper_button(text: String, font_size: int = 22) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	apply_paper_button(button, font_size)
	return button


## 给已有按钮套用纸面按钮外观（列表行等由宿主自行创建的按钮）。
static func apply_paper_button(button: Button, font_size: int = 22) -> void:
	var font: Font = load(FONT_PATH) as Font
	if font != null:
		button.add_theme_font_override("font", font)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", PAPER_INK)
	button.add_theme_color_override("font_hover_color", PAPER_FACE)
	button.add_theme_color_override("font_focus_color", PAPER_FACE)
	button.add_theme_color_override("font_pressed_color", PAPER_FACE)
	button.add_theme_color_override("font_disabled_color", PAPER_INK_DIM)
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = PAPER_FACE
	normal.border_color = PAPER_INK
	normal.set_border_width_all(2)
	normal.set_content_margin_all(5.0)
	normal.content_margin_left = 18.0
	normal.content_margin_right = 18.0
	var active: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	active.bg_color = PAPER_INK
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("disabled", normal)
	button.add_theme_stylebox_override("hover", active)
	button.add_theme_stylebox_override("focus", active)
	button.add_theme_stylebox_override("pressed", active)
	Motion.watch(button)


## 纸面列表行的稀有度标记：左侧色条 + 选中时文字取稀有度色（墨底上保持可读），颜色值本身不改。
static func mark_paper_rarity(button: Button, color: Color) -> void:
	for state: String in ["font_hover_color", "font_focus_color", "font_pressed_color"]:
		button.add_theme_color_override(state, color)
	for state: String in ["normal", "hover", "focus", "pressed", "disabled"]:
		var box: StyleBoxFlat = button.get_theme_stylebox(state) as StyleBoxFlat
		if box != null:
			box.content_margin_left = maxf(box.content_margin_left, 26.0)
	var mark: ColorRect = button.get_node_or_null("RarityMark") as ColorRect
	if mark == null:
		mark = ColorRect.new()
		mark.name = "RarityMark"
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(mark)
		mark.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		mark.offset_left = 2.0
		mark.offset_top = 2.0
		mark.offset_right = 12.0
		mark.offset_bottom = -2.0
	mark.color = color


## 通讯条：深色底 + 金色顶线，左缘斜切（剧情对话框用）。
static func comm_panel() -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = COMM_BG
	box.border_color = GOLD
	box.border_width_top = 3
	box.skew = Vector2(0.12, 0.0)
	box.content_margin_left = 22.0
	box.content_margin_right = 26.0
	box.content_margin_top = 12.0
	box.content_margin_bottom = 12.0
	return box


## 通讯条头像槽：近黑底，无边框。
static func comm_portrait_box() -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = COMM_PORTRAIT_BG
	return box


## 金色扫描线贴图（1×4 平铺），叠在通讯头像上。
static func scanline_texture() -> Texture2D:
	var image: Image = Image.create(1, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	image.set_pixel(0, 0, Color(GOLD.r, GOLD.g, GOLD.b, 0.10))
	image.set_pixel(0, 1, Color(GOLD.r, GOLD.g, GOLD.b, 0.10))
	return ImageTexture.create_from_image(image)


## 带描边的像素字标签。
static func label(text: String, font_size: int, color: Color = INK, outline: int = 0) -> Label:
	var result: Label = Label.new()
	result.text = text
	var font: Font = load(FONT_PATH) as Font
	if font != null:
		result.add_theme_font_override("font", font)
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", color)
	if outline > 0:
		result.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04))
		result.add_theme_constant_override("outline_size", outline)
	return result


## 下一帧把焦点交给控件；届时已隐藏或离树（暂停后立刻继续、换场景）则跳过，不报错。
static func focus_later(control: Control) -> void:
	var control_id: int = control.get_instance_id()
	var grab: Callable = func() -> void:
		var target: Control = instance_from_id(control_id) as Control
		if target != null and not target.is_queued_for_deletion() and target.is_visible_in_tree() and target.get_focus_mode_with_override() != Control.FOCUS_NONE:
			target.grab_focus()
	grab.call_deferred()


## 秒数显示为 时:分:秒。
static func format_duration(seconds: float) -> String:
	var total: int = maxi(0, int(seconds))
	var hours: int = floori(float(total) / 3600.0)
	var minutes: int = floori(float(total) / 60.0) % 60
	return "%02d:%02d:%02d" % [hours, minutes, total % 60]
