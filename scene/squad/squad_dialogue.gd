extends CanvasLayer
class_name SquadDialogue

## ===== 自动逐句播放的队伍剧情区域 =====
signal finished
const SHARED_THEME: Theme = preload("res://resources/ui/floor2_shared_theme.tres")
const KINGSLAYER_FRAMES: SpriteFrames = preload("res://resources/animation/squad/kingslayer_frames.tres")
const PORTRAITS: Script = preload("res://scene/ui/squad_portraits.gd")
const CHARACTER_INTERVAL: float = 0.045
const SKIP_HINT: String = "长按 Enter 跳过本段" ## 允许整段跳过时显示在面板右上角。
const SKIP_HOLD_SECONDS: float = 0.6 ## 长按多久整段跳过；短按仍是加速当前句。
var hold_to_skip: bool = false ## 主线队伍的剧情面板开启：长按 Enter 整段跳过并按播完结算。
var _skip_held: float = 0.0 ## Enter 已连续按住的秒数。
var _panel: PanelContainer = null
var _portrait: TextureRect = null
var _portrait_slot: PanelContainer = null ## 头像外层的通讯画面槽（头像隐藏时整槽隐藏）
var _name_label: Label = null
var _link_label: Label = null ## 右上角通讯状态装饰字
var _text_label: Label = null
var _lines: Array[String] = []
var _speakers: Array[Dictionary] = [] ## 每句绑定说话人及其现有头像素材。
var _line_index: int = 0
var _elapsed: float = 0.0
var _playing: bool = false

## 创建共享像素主题面板；战斗暂停由调用方负责。
func _ready() -> void:
	layer = 8
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_panel = PanelContainer.new()
	_panel.name = "DialoguePanel"
	_panel.theme = SHARED_THEME
	_panel.add_theme_stylebox_override("panel", MenuStyle.comm_panel())
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_panel)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	_panel.add_child(row)
	## 头像槽：近黑底 + 金色扫描线，模拟通讯画面。
	_portrait_slot = PanelContainer.new()
	_portrait_slot.add_theme_stylebox_override("panel", MenuStyle.comm_portrait_box())
	_portrait_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_portrait_slot)
	_portrait = TextureRect.new()
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_slot.add_child(_portrait)
	var scanlines: TextureRect = TextureRect.new()
	scanlines.texture = MenuStyle.scanline_texture()
	scanlines.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scanlines.stretch_mode = TextureRect.STRETCH_TILE
	scanlines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_slot.add_child(scanlines)
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	row.add_child(column)
	var header: HBoxContainer = HBoxContainer.new()
	column.add_child(header)
	_name_label = Label.new()
	_name_label.add_theme_color_override("font_color", MenuStyle.GOLD)
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_name_label)
	_link_label = Label.new()
	_link_label.text = ""
	_link_label.add_theme_color_override("font_color", MenuStyle.DIM)
	header.add_child(_link_label)
	_text_label = Label.new()
	_text_label.add_theme_color_override("font_color", Color(1, 1, 1))
	_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	column.add_child(_text_label)
	_panel.hide()
	get_viewport().size_changed.connect(_update_layout)
	_update_layout()

## 面板宽为窗口五分之四，高为五分之二十四，面积恰为六分之一。
func _update_layout() -> void:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var panel_size: Vector2 = Vector2(viewport_size.x * 0.8, viewport_size.y * 5.0 / 24.0)
	_panel.position = Vector2(viewport_size.x * 0.1, viewport_size.y * 0.22 + MenuStyle.Motion.shift(_panel))
	_panel.size = panel_size
	_portrait_slot.custom_minimum_size = Vector2(panel_size.y * 0.67, 0.0)
	var font_size: int = clampi(int(viewport_size.y / 30.0), 14, 24)
	_text_label.add_theme_font_size_override("font_size", font_size)
	_name_label.add_theme_font_size_override("font_size", font_size)
	_link_label.add_theme_font_size_override("font_size", maxi(12, font_size - 8))

## W与弑君者使用专属头像；百夫长用 plant 动作第 2 帧（编号 1）的上半部分（用户指定）。
func _set_portrait(speaker: Node2D, override_frames: SpriteFrames = null) -> void:
	var role: String = str(speaker.get("role_id")) if is_instance_valid(speaker) else "kingslayer" if override_frames == null else ""
	if override_frames == PORTRAITS.SKULL_FRAMES:
		role = "skullshatterer"
	var portrait: Texture2D = PORTRAITS.for_role(role)
	if portrait != null:
		_portrait.texture = portrait
		return
	var frames: SpriteFrames = override_frames if override_frames != null else KINGSLAYER_FRAMES
	if is_instance_valid(speaker):
		var sprite: AnimatedSprite2D = speaker.get("body_sprite") as AnimatedSprite2D
		if sprite != null and sprite.sprite_frames != null:
			frames = sprite.sprite_frames
	var animation: StringName = &"normal_down"
	var frame_index: int = 0
	var crop_ratio: float = 0.65
	if frames.has_animation(&"plant"):
		## 百夫长的动作表没有正面头像帧：用 plant（插剑）第 2 帧，只取上半身。
		animation = &"plant"
		frame_index = mini(1, maxi(0, frames.get_frame_count(&"plant") - 1))
		crop_ratio = 0.5
	elif frames.has_animation(&"move_front"):
		# 陈与星熊采用自己的正面移动首帧上半身。
		animation = &"move_front"
		crop_ratio = 0.55
	elif frames.has_animation(&"idle_down") and not frames.has_animation(animation):
		# 米莎没有 normal 动作，取正面站姿。
		animation = &"idle_down"
	elif not frames.has_animation(animation):
		animation = &"move_down" if frames.has_animation(&"move_down") else &"move" if frames.has_animation(&"move") else frames.get_animation_names()[0]
	var texture: Texture2D = frames.get_frame_texture(animation, frame_index)
	var source: Image = texture.get_image()
	if source == null:
		_portrait.texture = texture
		return
	var bounds: Rect2i = source.get_used_rect()
	if bounds.size.x == 0 or bounds.size.y == 0:
		_portrait.texture = texture
		return
	bounds.size.y = maxi(1, int(ceil(float(bounds.size.y) * crop_ratio)))
	_portrait.texture = ImageTexture.create_from_image(source.get_region(bounds))

## 接收台词并从首句开始；重新播放会替换当前台词，不发出完成信号。
func play_lines(lines: Array[String], speaker: Node2D = null, speaker_name: String = "弑君者") -> void:
	var exchange: Array[Dictionary] = []
	for text: String in lines:
		exchange.append({"text": text, "speaker": speaker, "name": speaker_name})
	play_exchange(exchange)

## 多人对话逐句切换名字与头像；entry.hide_portrait=true可用于无头像说话人。
func play_exchange(lines: Array[Dictionary]) -> void:
	cancel()
	for entry: Dictionary in lines:
		_lines.append(str(entry["text"]))
		_speakers.append(entry)
	if _lines.is_empty():
		finished.emit()
		return
	_line_index = 0
	_playing = true
	_skip_held = 0.0
	if hold_to_skip:
		_link_label.text = SKIP_HINT
	MenuStyle.Motion.enter(_panel)
	_show_current_line()

## 单句播放完成后的停留时间可供验收与教学复用。
func line_hold_seconds(text: String) -> float:
	return 1.0 if text.length() <= 18 else 2.0

## 切换到下一句时只显示这一句台词。
func _show_current_line() -> void:
	_elapsed = 0.0
	var entry: Dictionary = _speakers[_line_index]
	_name_label.text = str(entry.get("name", "弑君者"))
	_portrait.visible = not bool(entry.get("hide_portrait", false))
	_portrait_slot.visible = _portrait.visible
	if _portrait.visible:
		_set_portrait(entry.get("speaker") as Node2D, entry.get("frames") as SpriteFrames)
	else:
		_portrait.texture = null
	_text_label.text = _lines[_line_index]
	_text_label.visible_characters = 0

## 打字播放结束后按文字长短停留一或两秒。
func _process(delta: float) -> void:
	if not _playing:
		return
	if hold_to_skip:
		_skip_held = _skip_held + delta if Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_KP_ENTER) else 0.0
		if _skip_held >= SKIP_HOLD_SECONDS:
			cancel()
			finished.emit()
			return
	_elapsed += delta
	var text: String = _lines[_line_index]
	_text_label.visible_characters = mini(text.length(), int(_elapsed / CHARACTER_INTERVAL))
	var left: float = float(text.length()) * CHARACTER_INTERVAL + line_hold_seconds(text) - _elapsed
	if left > 0.0:
		## 在最后一句的既有停留时间内淡出，跳过、取消、换房仍立即结束。
		if _line_index == _lines.size() - 1 and left <= 0.085:
			_panel.modulate.a = left / 0.085
		return
	_line_index += 1
	if _line_index >= _lines.size():
		cancel()
		finished.emit()
	else:
		if _speakers[_line_index].get("name") != _speakers[_line_index - 1].get("name"):
			MenuStyle.Motion.swap(_panel)
		_show_current_line()

## Enter 加速：打字中按下立即显示整句；整句已显示则立即结束这一句、进入下一句。
## 只认 Enter/小键盘 Enter，不占用 E 交互与空格登台。
func _input(event: InputEvent) -> void:
	if not _playing or not (event is InputEventKey) or not event.is_pressed() or event.is_echo():
		return
	var key: InputEventKey = event as InputEventKey
	if key.keycode != KEY_ENTER and key.keycode != KEY_KP_ENTER:
		return
	skip_line()
	get_viewport().set_input_as_handled()


## 加速当前句（供 Enter 与测试调用）。
func skip_line() -> void:
	if not _playing:
		return
	var typed: float = float(_lines[_line_index].length()) * CHARACTER_INTERVAL
	if _elapsed < typed:
		_elapsed = typed
		_text_label.visible_characters = -1
	else:
		_elapsed = typed + line_hold_seconds(_lines[_line_index])


## 改写右上角通讯状态字，用于显示本段的操作提示。
func set_link_text(text: String) -> void:
	_link_label.text = text

## 返回是否仍有台词正在播放。
func is_playing() -> bool:
	return _playing

## 取消播放不发送完成信号，避免退出或重试触发旧剧情回调。
func cancel() -> void:
	_playing = false
	_lines.clear()
	_speakers.clear()
	if _panel != null:
		_panel.hide()
