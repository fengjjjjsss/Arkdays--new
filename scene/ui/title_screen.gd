## ===== 开始界面：ARKDAYS! 标题、三人立绘与主菜单 =====
## W 居中正脸、弑君者在左侧侧脸、碎骨在右侧正面空手站立；全部复用现行角色像素帧放大绘制。
## 当前存档达成过结局“不可原谅”时换成黄昏荒原，切换存档时背景与音乐随之切换：W 侧坐在残骸上、米莎蹲在倒地的小兵身旁、弑君者带三名小兵站在远处，背景是源石结晶；
## W 的坐姿由 _tools/assets/pack_title_dusk.py 从现行帧重摆，发梢衣摆由风力着色器驱动。
## 菜单：新游戏 / 继续游戏 / 管理存档 / 设置 / 退出游戏；五份独立进度档案。
## 键盘、手柄与鼠标都可操作。
extends Control

const W_FRAMES: SpriteFrames = preload("res://resources/animation/squad/w_frames.tres")
const KINGSLAYER_FRAMES: SpriteFrames = preload("res://resources/animation/squad/kingslayer_frames.tres")
const MISHA_FRAMES: SpriteFrames = preload("res://resources/animation/squad/misha_frames.tres")
const SOLDIER_FRAMES: SpriteFrames = preload("res://resources/animation/reunion/reunion_soldier_frames.tres")
const SKULL_FRAMES: SpriteFrames = preload("res://resources/animation/reunion/reunion_skullshatterer_frames.tres")
const SKULL_VISUAL: Script = preload("res://scene/ui/title_skull_visual.gd")
const SETTINGS_MENU: Script = preload("res://scene/ui/settings_menu.gd")
const SCREEN: Vector2 = Vector2(1152.0, 648.0)
const GROUND_Y: float = 474.0 ## 三人脚底所在的地平线。
const MOTE_COUNT: int = 46
const DUSK_SKY: Array[String] = ["e8863c", "ee9440", "f2a148", "f6b052", "f9bf5f", "fccc6e", "fdd87f", "fee295"] ## 黄昏天空，自上而下。
const DUSK_SUN: Vector2 = Vector2(800.0, 262.0) ## 黄昏太阳中心。
const DUSK_TINT: Color = Color(1.0, 0.9, 0.8) ## 夕照下的角色色调。
const DUSK_DISTANT_TINT: Color = Color(1.0, 0.8, 0.62) ## 远处人物，略融进暮色。
const DUSK_PATIENT: Vector2 = Vector2(764.0, 474.0) ## 米莎面前倒地小兵的落地点。
const DUSK_NEAR_TINT: Color = Color(0.92, 0.72, 0.58) ## 前景残骸与结晶。
const DUSK_FAR_TINT: Color = Color(0.98, 0.62, 0.36, 0.9) ## 远处结晶，融进暮色。
const DUSK_ROOF_Y: float = 372.0 ## W 坐着的残骸顶面。
const DUSK_PROPS: String = "res://resources/texture/floor5/props/%s.png" ## 第五层现成残骸与结晶。
const DUSK_GROUND: Texture2D = preload("res://resources/texture/floor5/wasteland_static.png")
const DUSK_W: Texture2D = preload("res://resources/texture/title/dusk_w.png")
const DUSK_W_WIND: Texture2D = preload("res://resources/texture/title/dusk_w_wind.png")
const WIND_SHADER: Shader = preload("res://scene/ui/title_wind.gdshader")

var _menu_buttons: Array[Button] = []
var _continue_button: Button = null
var _active_label: Label = null
var _dim: ColorRect = null ## 子面板打开时压暗背景。
var _slot_panel: PanelContainer = null
var _slot_list: VBoxContainer = null
var _slot_title: Label = null
var _confirm_panel: PanelContainer = null
var _confirm_text: Label = null
var _confirm_action: Callable = Callable()
var _settings_panel: PanelContainer = null
var _crisis_panel: PanelContainer = null ## 新游戏危机等级选择：右侧滚轮、左侧逐档描述。
var _crisis_level: int = 0 ## 滚轮当前选中的等级，只能停在已解锁范围内。
var _crisis_lines: VBoxContainer = null ## 左侧逐档描述。
var _crisis_hint: Label = null ## 1级起的奖励提示。
var _crisis_prev: Button = null ## 滚轮上方：上一级。
var _crisis_current: Label = null ## 滚轮中间：当前选中等级。
var _crisis_next: Button = null ## 滚轮下方：下一级（未解锁时只显示不可选）。
var _actors: Array[Node2D] = [] ## 立绘根节点（呼吸起伏用）。
var _actor_base_scale: Array[Vector2] = []
var _quiet_breath_actors: Array[Node2D] = [] ## 黄昏远景小队仅保留轻微呼吸。
var _clock: float = 0.0
var _motes: Array[Vector3] = [] ## x, y, 速度。
var _fade: ColorRect = null
var _return_focus: Control = null
var _dusk: bool = false ## 当前存档达成过结局“不可原谅”时显示黄昏画面。
var _cast: Node2D = null ## 人物与布景的容器，排在标题菜单之下，切换存档时整体重建。
var _ground_actors: Array[Node2D] = [] ## 黄昏画面中站在地面、需要落影的角色。


func _ready() -> void:
	add_to_group(&"menu_scene")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_tree().paused = false
	var state: Node = get_node_or_null("/root/GameState")
	if state != null:
		state.set("run_timer_active", false)
	var saves: Node = get_node_or_null("/root/SaveManager")
	if saves != null:
		saves.call("ensure_active_slot")
	_dusk = _dusk_unlocked()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261016
	for index: int in range(MOTE_COUNT):
		_motes.append(Vector3(rng.randf_range(0.0, SCREEN.x), rng.randf_range(0.0, SCREEN.y), rng.randf_range(6.0, 22.0)))
	_cast = Node2D.new()
	_cast.name = "Cast"
	add_child(_cast)
	_build_cast()
	_build_title()
	_build_menu()
	_build_overlays()
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_campaign_bgm", self)
	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_fade)
	var tween: Tween = create_tween()
	tween.tween_property(_fade, "color:a", 0.0, 0.8)
	tween.tween_callback(_fade.hide)
	MenuStyle.focus_later(_menu_buttons[0])


## 按当前存档摆放人物与布景。
func _build_cast() -> void:
	if _dusk:
		_build_dusk_cast()
	else:
		_build_trio()


## 存档切换后对齐背景与音乐；同一画面不重建，同一首曲子不重播。
func _refresh_theme() -> void:
	var dusk: bool = _dusk_unlocked()
	if dusk != _dusk:
		_dusk = dusk
		for child: Node in _cast.get_children():
			_cast.remove_child(child)
			child.queue_free()
		_actors.clear()
		_actor_base_scale.clear()
		_ground_actors.clear()
		_quiet_breath_actors.clear()
		_build_cast()
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("play_campaign_bgm", self)


## 与开始界面音乐共用同一判定。
func _dusk_unlocked() -> bool:
	var saves: Node = get_node_or_null("/root/SaveManager")
	return saves != null and bool(saves.call("title_theme_unlocked"))


## ===== 背景 =====

func _process(delta: float) -> void:
	_clock += delta
	for index: int in range(_motes.size()):
		var mote: Vector3 = _motes[index]
		mote.y -= mote.z * delta
		mote.x += sin(_clock * 0.6 + float(index)) * 4.0 * delta
		if mote.y < -4.0:
			mote.y = SCREEN.y + 4.0
		_motes[index] = mote
	## 三人各自错相轻微呼吸，脚底锚点不动。
	for index: int in range(_actors.size()):
		var amplitude: float = 0.003 if _actors[index] in _quiet_breath_actors else 0.012
		var breath: float = 1.0 + sin(_clock * TAU / 2.4 + float(index) * 1.7) * amplitude
		_actors[index].scale = Vector2(_actor_base_scale[index].x, _actor_base_scale[index].y * breath)
	queue_redraw()


## 背景、浮尘与扫描线；全部硬边色块，保持像素风。
func _draw() -> void:
	if _dusk:
		_draw_dusk()
	else:
		_draw_night()
	for mote: Vector3 in _motes:
		var flicker: float = 0.35 + 0.25 * sin(_clock * 2.0 + mote.x)
		draw_rect(Rect2(Vector2(roundf(mote.x), roundf(mote.y)), Vector2(2.0, 2.0)), Color(0.95, 0.75, 0.4, flicker))
	for line: int in range(0, int(SCREEN.y), 4):
		draw_rect(Rect2(0.0, float(line), SCREEN.x, 1.0), Color(0, 0, 0, 0.08))


## 分层夜色、身后圆月与地平线。
func _draw_night() -> void:
	var bands: Array[Color] = [Color("07080c"), Color("0a0c12"), Color("0d1018"), Color("10141e"), Color("141925"), Color("181e2b")]
	var band_height: float = GROUND_Y / float(bands.size())
	for index: int in range(bands.size()):
		draw_rect(Rect2(0.0, band_height * float(index), SCREEN.x, band_height + 1.0), bands[index])
	var moon_center: Vector2 = Vector2(SCREEN.x * 0.5, 300.0)
	draw_circle(moon_center, 232.0, Color("1d2230"))
	draw_circle(moon_center, 214.0, Color("232a3a"))
	draw_circle(moon_center, 196.0, Color("2a3245"))
	## 远处城市剪影：固定种子的矩形楼群。
	var skyline: RandomNumberGenerator = RandomNumberGenerator.new()
	skyline.seed = 7
	var x: float = 0.0
	while x < SCREEN.x:
		var width: float = float(skyline.randi_range(18, 54))
		var height: float = float(skyline.randi_range(30, 120))
		draw_rect(Rect2(x, GROUND_Y - height, width - 2.0, height), Color("0b0e15"))
		if skyline.randf() < 0.45:
			draw_rect(Rect2(x + 6.0, GROUND_Y - height + 10.0, 3.0, 3.0), Color("5d4a2a"))
		x += width
	draw_rect(Rect2(0.0, GROUND_Y, SCREEN.x, SCREEN.y - GROUND_Y), Color("08090d"))
	draw_rect(Rect2(0.0, GROUND_Y, SCREEN.x, 2.0), Color("2c3444"))
	for stripe: int in range(0, int(SCREEN.x), 48):
		draw_rect(Rect2(float(stripe) + fmod(_clock * 6.0, 48.0) - 48.0, GROUND_Y + 18.0, 24.0, 4.0), Color("12151d"))
	## 脚下椭圆阴影。
	for actor: Node2D in _actors:
		draw_set_transform(Vector2(actor.position.x, GROUND_Y + 4.0), 0.0, Vector2(1.0, 0.22))
		draw_circle(Vector2.ZERO, 70.0, Color(0, 0, 0, 0.55))
	draw_set_transform(Vector2.ZERO)


## 橘黄天空、落日、远丘与荒原地面。
func _draw_dusk() -> void:
	var band_height: float = GROUND_Y / float(DUSK_SKY.size())
	for index: int in range(DUSK_SKY.size()):
		draw_rect(Rect2(0.0, band_height * float(index), SCREEN.x, band_height + 1.0), Color(DUSK_SKY[index]))
	draw_circle(DUSK_SUN, 150.0, Color(1.0, 0.95, 0.7, 0.16))
	draw_circle(DUSK_SUN, 112.0, Color(1.0, 0.96, 0.75, 0.22))
	draw_circle(DUSK_SUN, 80.0, Color("fff0b8"))
	draw_circle(DUSK_SUN, 66.0, Color("fff8d8"))
	draw_colored_polygon(PackedVector2Array([Vector2(0, 474), Vector2(0, 404), Vector2(150, 372), Vector2(330, 410), Vector2(520, 388), Vector2(760, 420), Vector2(980, 380), Vector2(1152, 410), Vector2(1152, 474)]), Color("e9a052"))
	draw_colored_polygon(PackedVector2Array([Vector2(0, 474), Vector2(0, 440), Vector2(260, 426), Vector2(560, 446), Vector2(860, 424), Vector2(1152, 442), Vector2(1152, 474)]), Color("d98846"))
	var tile: float = 64.0
	var row: float = GROUND_Y
	while row < SCREEN.y:
		var column: float = 0.0
		while column < SCREEN.x:
			draw_texture_rect_region(DUSK_GROUND, Rect2(column, row, tile, tile), Rect2(0.0, 0.0, 16.0, 16.0), Color(0.86, 0.6, 0.42))
			column += tile
		row += tile
	draw_rect(Rect2(0.0, 520.0, SCREEN.x, SCREEN.y - 520.0), Color(0.2, 0.09, 0.06, 0.72))
	## 夕阳在右，影子拖向左侧。
	for actor: Node2D in _ground_actors:
		draw_set_transform(Vector2(actor.position.x - 34.0, GROUND_Y + 4.0), 0.0, Vector2(1.5, 0.14))
		draw_circle(Vector2.ZERO, 48.0, Color(0.25, 0.1, 0.05, 0.4))
	draw_set_transform(Vector2.ZERO)


## ===== 三人立绘 =====

func _build_trio() -> void:
	var kingslayer: Node2D = _sprite_actor(KINGSLAYER_FRAMES, &"idle_right", 196.0)
	kingslayer.position = Vector2(SCREEN.x * 0.5 - 178.0, GROUND_Y)
	var skull: Node2D = _skull_actor(204.0)
	skull.position = Vector2(SCREEN.x * 0.5 + 178.0, GROUND_Y)
	var w: Node2D = _sprite_actor(W_FRAMES, &"idle_down", 214.0)
	w.position = Vector2(SCREEN.x * 0.5, GROUND_Y + 6.0)
	for actor: Node2D in [kingslayer, skull, w]:
		_cast.add_child(actor)
		_actors.append(actor)
		_actor_base_scale.append(actor.scale)


## 黄昏画面：远处结晶与弑君者小队、现成残骸，W 用重摆立绘并随风摆动，米莎定格在救援动作的下蹲帧、面对倒地小兵。
func _build_dusk_cast() -> void:
	for far: Array in [["crystal_tall_2", 96.0, 420.0, 3.0], ["crystal_tall_0", 620.0, 428.0, 3.0], ["crystal_tall_1", 1064.0, 424.0, 3.0], ["crystal_tall_3", 868.0, 436.0, 2.0], ["crystal_low_1", 470.0, 440.0, 2.0]]:
		_dusk_prop(str(far[0]), Vector2(float(far[1]), float(far[2])), float(far[3]), DUSK_FAR_TINT)
	var kingslayer: Node2D = _sprite_actor(KINGSLAYER_FRAMES, &"idle_down", 84.0)
	_add_dusk_actor(kingslayer, Vector2(532.0, 450.0), DUSK_DISTANT_TINT)
	_quiet_breath_actors.append(kingslayer)
	var spots: Array[Vector2] = [Vector2(478.0, 454.0), Vector2(586.0, 452.0), Vector2(438.0, 444.0)]
	for index: int in range(spots.size()):
		var soldier: Node2D = _sprite_actor(SOLDIER_FRAMES, &"move", 56.0, 0)
		soldier.name = "Actor_soldier_%d" % index
		_add_dusk_actor(soldier, spots[index], DUSK_DISTANT_TINT)
		_quiet_breath_actors.append(soldier)
	_dusk_prop("crystal_tall_0", Vector2(1092.0, 486.0), 4.0, DUSK_NEAR_TINT)
	_dusk_prop("wreck_helicopter", Vector2(930.0, 490.0), 4.0, DUSK_NEAR_TINT)
	_dusk_prop("crystal_low_0", Vector2(70.0, 488.0), 4.0, DUSK_NEAR_TINT)
	_dusk_prop("wreck_transport", Vector2(280.0, 490.0), 4.0, DUSK_NEAR_TINT)
	var w: Sprite2D = _wind_actor("Actor_dusk_w", DUSK_W, DUSK_W_WIND, 2.25, 80.0, 0.0)
	w.position = Vector2(262.0, DUSK_ROOF_Y)
	var misha: Node2D = _sprite_actor(MISHA_FRAMES, &"rescue", 92.0, 1)
	_add_dusk_actor(misha, Vector2(668.0, GROUND_Y), DUSK_TINT)
	_ground_actors.append(misha)
	var patient: Node2D = _sprite_actor(SOLDIER_FRAMES, &"death", 56.0, 0)
	patient.name = "Actor_prone_soldier"
	patient.scale.x *= -1.0
	_add_dusk_actor(patient, DUSK_PATIENT, DUSK_TINT)


## 黄昏角色入场并加入呼吸起伏。
func _add_dusk_actor(actor: Node2D, spot: Vector2, tint: Color) -> void:
	actor.position = spot
	actor.modulate = tint
	_cast.add_child(actor)
	_actors.append(actor)
	_actor_base_scale.append(actor.scale)


## 现成残骸或结晶：底边中点落在 foot，整数倍放大保持像素。
func _dusk_prop(prop: String, foot: Vector2, factor: float, tint: Color) -> void:
	var sprite: Sprite2D = Sprite2D.new()
	sprite.name = "Prop_" + prop
	sprite.texture = load(DUSK_PROPS % prop) as Texture2D
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.centered = false
	sprite.offset = Vector2(-float(sprite.texture.get_width()) * 0.5, -float(sprite.texture.get_height()))
	sprite.position = foot
	sprite.scale = Vector2(factor, factor)
	sprite.modulate = tint
	_cast.add_child(sprite)


## 重摆立绘：节点原点落在 128 画布的 (64, anchor_y)，风力着色器不改变节点变换。
func _wind_actor(actor_name: String, texture: Texture2D, wind: Texture2D, factor: float, anchor_y: float, seed: float) -> Sprite2D:
	var sprite: Sprite2D = Sprite2D.new()
	sprite.name = actor_name
	sprite.texture = texture
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.centered = false
	sprite.offset = Vector2(-64.0, -anchor_y)
	sprite.scale = Vector2(factor, factor)
	sprite.modulate = DUSK_TINT
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = WIND_SHADER
	material.set_shader_parameter("wind_mask", wind)
	material.set_shader_parameter("seed", seed)
	sprite.material = material
	_cast.add_child(sprite)
	return sprite


## 普通角色：按所用帧实际像素高度放大到目标高度，脚底对齐节点原点；指定 pose 时定格在该帧，否则播放动画。
func _sprite_actor(frames: SpriteFrames, animation: StringName, height: float, pose: int = -1) -> Node2D:
	var holder: Node2D = Node2D.new()
	holder.name = "Actor_" + str(animation)
	var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
	sprite.sprite_frames = frames
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var used: Rect2i = frames.get_frame_texture(animation, maxi(pose, 0)).get_image().get_used_rect()
	var factor: float = height / float(maxi(used.size.y, 1))
	sprite.offset = Vector2(-(float(used.position.x) + float(used.size.x) * 0.5), -float(used.end.y))
	holder.scale = Vector2(factor, factor)
	holder.add_child(sprite)
	sprite.animation = animation
	sprite.frame = maxi(pose, 0)
	if pose < 0:
		sprite.play(animation)
	return holder


## 碎骨：用游戏内正面待机与榴弹炮，和队友脚底对齐。
func _skull_actor(height: float) -> Node2D:
	var holder: Node2D = Node2D.new()
	holder.name = "Actor_skull"
	var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
	sprite.sprite_frames = SKULL_FRAMES
	sprite.animation = &"idle_down"
	sprite.frame = 0
	sprite.position = Vector2(0.0, -12.0)
	holder.add_child(sprite)
	var visual: Node2D = SKULL_VISUAL.new() as Node2D
	visual.position = Vector2(0.0, -12.0)
	holder.add_child(visual)
	visual.call("configure", sprite)
	visual.call("set_locomotion", &"down", false)
	visual.call("set_action", "idle", 0.0, Vector2.DOWN)
	var factor: float = height / float(visual.call("body_world_height"))
	holder.scale = Vector2(factor, factor)
	return holder


## ===== 标题与菜单 =====

func _build_title() -> void:
	var shadow: Label = MenuStyle.label("ARKDAYS!", 92, Color("8e1f24"))
	var title: Label = MenuStyle.label("ARKDAYS!", 92, MenuStyle.GOLD, 14)
	for item: Label in [shadow, title]:
		item.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		item.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		item.offset_left = -360.0
		item.offset_right = 360.0
		item.offset_top = 34.0
		item.offset_bottom = 150.0
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shadow.offset_left += 6.0
	shadow.offset_right += 6.0
	shadow.offset_top += 6.0
	shadow.offset_bottom += 6.0
	shadow.name = "TitleShadow"
	title.name = "Title"
	add_child(shadow)
	add_child(title)
	var version: Label = MenuStyle.label("开发版", 12, MenuStyle.DIM)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version.offset_left = -90.0
	version.offset_top = -26.0
	version.offset_right = -12.0
	version.offset_bottom = -8.0
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(version)


## 构建五项主菜单；新游戏直接使用当前档案并替换中断的行动。
func _build_menu() -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "MainMenu"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	row.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	row.offset_left = -510.0
	row.offset_right = 510.0
	row.offset_top = -108.0
	row.offset_bottom = -60.0
	add_child(row)
	var entries: Array[Array] = [["新游戏", _start_new], ["继续游戏", _continue_game],
		["管理存档", _open_slots], ["设置", _open_settings], ["退出游戏", _quit]]
	for entry: Array in entries:
		var button: Button = MenuStyle.menu_button(str(entry[0]), 25)
		button.name = "Menu_" + str(entry[0])
		button.pressed.connect(entry[1] as Callable)
		row.add_child(button)
		_menu_buttons.append(button)
	_continue_button = _menu_buttons[1]
	_active_label = MenuStyle.label("", 14, MenuStyle.DIM)
	_active_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_active_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_active_label.offset_left = -500.0
	_active_label.offset_right = 500.0
	_active_label.offset_top = -47.0
	_active_label.offset_bottom = -23.0
	_active_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_active_label)
	_refresh_menu()


## 刷新当前档案与继续按钮，无档时引导玩家在管理页创建。
func _refresh_menu() -> void:
	var active: int = int(_saves().get("active_slot"))
	var has_active: bool = active >= 0 and bool(_saves().call("has_slot", active))
	_menu_buttons[0].disabled = not has_active
	_continue_button.disabled = not has_active or not bool(_saves().call("can_continue"))
	_active_label.text = "当前载入：存档 %d" % (active + 1) if has_active else "暂无存档 · 请在管理存档中新建"


## 获取正式存档管理器。
func _saves() -> Node:
	return get_node("/root/SaveManager")


## ===== 子面板 =====

## 构建管理、删除确认和设置面板。
func _build_overlays() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.62)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.hide()
	add_child(_dim)
	_slot_panel = PanelContainer.new()
	_slot_panel.name = "SlotPanel"
	_slot_panel.theme = MenuStyle.paper_theme()
	_slot_panel.add_theme_stylebox_override("panel", MenuStyle.paper_panel())
	_slot_panel.custom_minimum_size = Vector2(960.0, 0.0)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	_slot_panel.add_child(column)
	_slot_title = MenuStyle.label("管理存档", 34, MenuStyle.PAPER_INK)
	_slot_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_slot_title)
	var hint: Label = MenuStyle.label("选择存档只切换档案；继续游戏可恢复最近一次入房的检查点", 13, MenuStyle.PAPER_INK_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(hint)
	_slot_list = VBoxContainer.new()
	_slot_list.add_theme_constant_override("separation", 6)
	column.add_child(_slot_list)
	var back: Button = MenuStyle.paper_button("返回", 22)
	back.name = "SlotsBack"
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(_close_slots)
	column.add_child(back)
	_center(_slot_panel)
	_confirm_panel = PanelContainer.new()
	_confirm_panel.name = "ConfirmPanel"
	_confirm_panel.theme = MenuStyle.paper_theme()
	_confirm_panel.add_theme_stylebox_override("panel", MenuStyle.paper_panel())
	_confirm_panel.custom_minimum_size = Vector2(460.0, 0.0)
	var confirm_column: VBoxContainer = VBoxContainer.new()
	confirm_column.add_theme_constant_override("separation", 14)
	_confirm_panel.add_child(confirm_column)
	_confirm_text = MenuStyle.label("", 22, MenuStyle.PAPER_INK)
	_confirm_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	confirm_column.add_child(_confirm_text)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 30)
	confirm_column.add_child(buttons)
	var yes: Button = MenuStyle.paper_button("确认", 22)
	yes.name = "ConfirmYes"
	yes.pressed.connect(_confirm_yes)
	buttons.add_child(yes)
	var no: Button = MenuStyle.paper_button("取消", 22)
	no.name = "ConfirmNo"
	no.pressed.connect(_close_confirm)
	buttons.add_child(no)
	MenuStyle.wear_ink(_confirm_panel)
	_center(_confirm_panel)
	_settings_panel = SETTINGS_MENU.new() as PanelContainer
	_settings_panel.name = "SettingsPanel"
	_center(_settings_panel)
	_settings_panel.connect("closed", _on_settings_closed)
	_build_crisis_panel()


## 危机等级面板：左侧从1级逐档列出描述，右侧滚轮只露出当前档与上下各一级。
func _build_crisis_panel() -> void:
	_crisis_panel = PanelContainer.new()
	_crisis_panel.name = "CrisisPanel"
	_crisis_panel.theme = MenuStyle.paper_theme()
	_crisis_panel.add_theme_stylebox_override("panel", MenuStyle.paper_panel())
	_crisis_panel.custom_minimum_size = Vector2(760.0, 360.0)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_crisis_panel.add_child(column)
	var body: HBoxContainer = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 24)
	column.add_child(body)
	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 6)
	body.add_child(left)
	left.add_child(MenuStyle.label("危机等级", 30, MenuStyle.PAPER_INK))
	_crisis_lines = VBoxContainer.new()
	_crisis_lines.name = "CrisisLines"
	_crisis_lines.add_theme_constant_override("separation", 4)
	left.add_child(_crisis_lines)
	_crisis_hint = MenuStyle.label("", 15, MenuStyle.PAPER_INK_DIM)
	_crisis_hint.name = "CrisisRewardHint"
	left.add_child(_crisis_hint)
	var wheel: VBoxContainer = VBoxContainer.new()
	wheel.name = "CrisisWheel"
	wheel.custom_minimum_size = Vector2(220.0, 0.0)
	wheel.alignment = BoxContainer.ALIGNMENT_CENTER
	wheel.add_theme_constant_override("separation", 10)
	body.add_child(wheel)
	_crisis_prev = MenuStyle.paper_button("", 20)
	_crisis_prev.name = "CrisisPrev"
	_crisis_prev.focus_mode = Control.FOCUS_NONE
	_crisis_prev.pressed.connect(_step_crisis.bind(-1))
	wheel.add_child(_crisis_prev)
	_crisis_current = MenuStyle.label("", 40, MenuStyle.PAPER_INK)
	_crisis_current.name = "CrisisCurrent"
	_crisis_current.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wheel.add_child(_crisis_current)
	_crisis_next = MenuStyle.paper_button("", 20)
	_crisis_next.name = "CrisisNext"
	_crisis_next.focus_mode = Control.FOCUS_NONE
	_crisis_next.pressed.connect(_step_crisis.bind(1))
	wheel.add_child(_crisis_next)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 30)
	column.add_child(buttons)
	var start: Button = MenuStyle.paper_button("开始行动", 22)
	start.name = "CrisisStart"
	start.pressed.connect(_confirm_crisis)
	buttons.add_child(start)
	var back: Button = MenuStyle.paper_button("返回", 22)
	back.name = "CrisisBack"
	back.pressed.connect(_close_crisis)
	buttons.add_child(back)
	_center(_crisis_panel)


## 面板挂在全屏居中容器里，内容变化自动重新居中。
func _center(panel: Control) -> void:
	var holder: CenterContainer = CenterContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	holder.add_child(panel)
	panel.hide()


## 底层按钮失效时同时隔离键盘焦点与鼠标点击。
func _set_buttons_active(root: Node, active: bool) -> void:
	for child: Node in root.get_children():
		if child is Button:
			(child as Button).disabled = not active
		_set_buttons_active(child, active)


## 子面板打开时阻止主菜单被键盘或鼠标触发。
func _set_main_active(active: bool) -> void:
	for button: Button in _menu_buttons:
		button.disabled = not active
	if active:
		_refresh_menu()


## 打开全部五个栏位；空槽可新建，有档可载入或删除。
func _open_slots() -> void:
	_return_focus = _menu_buttons[2]
	_set_main_active(false)
	_rebuild_slots()
	MenuStyle.Motion.enter(_dim)
	MenuStyle.Motion.enter(_slot_panel)


## 五个槽位在标准画布中完整显示，保留档案统计和中断位置。
func _rebuild_slots() -> void:
	for child: Node in _slot_list.get_children():
		_slot_list.remove_child(child)
		child.queue_free()
	var first_focus: Button = null
	for slot: int in range(int(_saves().call("slot_count"))):
		var info: Dictionary = _saves().call("slot_info", slot) as Dictionary
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_slot_list.add_child(row)
		var button: Button = MenuStyle.paper_button(_slot_text(slot, info), 22)
		button.name = "Slot%d" % slot
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0.0, 70.0)
		button.pressed.connect(_choose_slot.bind(slot))
		row.add_child(button)
		if first_focus == null or slot == int(_saves().get("active_slot")):
			first_focus = button
		if not info.is_empty():
			var delete: Button = MenuStyle.paper_button("删除", 22)
			delete.name = "Delete%d" % slot
			delete.pressed.connect(_ask_delete.bind(slot))
			row.add_child(delete)
	MenuStyle.wear_ink(_slot_panel)
	if first_focus != null:
		MenuStyle.focus_later(first_focus)


## 槽位显示当前载入、永久进度与可继续的房间名称。
func _slot_text(slot: int, info: Dictionary) -> String:
	if info.is_empty():
		return "存档 %d    —— 空 ——    点击新建" % (slot + 1)
	var marker: String = "【当前】" if slot == int(_saves().get("active_slot")) else "点击载入"
	var status: String = "继续：%s" % str(info.get("room_title", "入房检查点")) if bool(info.get("can_continue", false)) else "暂无中断的行动"
	var veteran: String = " · 已击败庞贝" if bool(info.get("veteran", false)) else ""
	return "存档 %d  %s  出击 %d · 通关 %d · 永久解锁 %d/%d\n游玩 %s%s · %s" % [slot + 1, marker,
		int(info.get("runs", 0)), int(info.get("clears", 0)), int(info.get("unlocked", 0)), int(info.get("total", 0)),
		MenuStyle.format_duration(float(info.get("play_seconds", 0.0))), veteran, status]


## 新建空槽或载入已有档案，不会开始或放弃该档的行动。
func _choose_slot(slot: int) -> void:
	var occupied: bool = bool(_saves().call("has_slot", slot))
	var method: String = "select_slot" if occupied else "create_slot"
	if not bool(_saves().call(method, slot)):
		_ask("存档 %d 无法读取或创建。" % (slot + 1), Callable())
		return
	_refresh_theme()
	_close_slots()


## 新游戏先选危机等级；滚轮从上次所选等级开始。
func _start_new() -> void:
	_crisis_level = int(_saves().call("crisis_last"))
	_return_focus = _menu_buttons[0]
	_set_main_active(false)
	_refresh_crisis()
	MenuStyle.Motion.enter(_dim)
	MenuStyle.Motion.enter(_crisis_panel)
	MenuStyle.focus_later(_crisis_panel.find_child("CrisisStart", true, false) as Button)


## 滚轮移动一级；越过已解锁上限或0级时不动。
func _step_crisis(step: int) -> void:
	var target: int = _crisis_level + step
	if target < 0 or target > int(_saves().call("crisis_unlocked")):
		return
	_crisis_level = target
	_refresh_crisis()


## 刷新滚轮三格与左侧描述；未解锁的下一级只显示不可选，没有上下级时留空占位。
func _refresh_crisis() -> void:
	var unlocked: int = int(_saves().call("crisis_unlocked"))
	_crisis_level = clampi(_crisis_level, 0, unlocked)
	_crisis_current.text = CrisisLevel.short_label(_crisis_level)
	var has_prev: bool = _crisis_level > 0
	_crisis_prev.text = CrisisLevel.short_label(_crisis_level - 1) if has_prev else ""
	_crisis_prev.disabled = not has_prev
	_crisis_prev.modulate.a = 1.0 if has_prev else 0.0
	var next_level: int = _crisis_level + 1
	var has_next: bool = next_level <= CrisisLevel.max_level()
	var next_text: String = CrisisLevel.short_label(next_level) if next_level <= unlocked else "%s（未解锁）" % CrisisLevel.short_label(next_level)
	_crisis_next.text = next_text if has_next else ""
	_crisis_next.disabled = not has_next or next_level > unlocked
	_crisis_next.modulate.a = 1.0 if has_next else 0.0
	for child: Node in _crisis_lines.get_children():
		_crisis_lines.remove_child(child)
		child.queue_free()
	for line: String in CrisisLevel.description_lines(_crisis_level):
		_crisis_lines.add_child(MenuStyle.label(line, 18, MenuStyle.PAPER_INK))
	_crisis_hint.text = CrisisLevel.reward_hint() if _crisis_level > 0 else ""
	MenuStyle.wear_ink(_crisis_panel)


## 以选中的危机等级开始新行动，永久进度由存档管理器保留。
func _confirm_crisis() -> void:
	MenuStyle.Motion.leave(_crisis_panel)
	_saves().call("start_new_game", -1, _crisis_level)


## 取消选择，回到主菜单。
func _close_crisis() -> void:
	MenuStyle.Motion.leave(_crisis_panel)
	MenuStyle.Motion.leave(_dim)
	_set_main_active(true)
	MenuStyle.focus_later(_menu_buttons[0])


## 危机面板打开时，方向键上下与鼠标滚轮转动滚轮。
func _input(event: InputEvent) -> void:
	if _crisis_panel == null or not MenuStyle.Motion.active(_crisis_panel):
		return
	var step: int = 0
	if event.is_action_pressed("ui_up"):
		step = -1
	elif event.is_action_pressed("ui_down"):
		step = 1
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var button: MouseButton = (event as InputEventMouseButton).button_index
		step = -1 if button == MOUSE_BUTTON_WHEEL_UP else 1 if button == MOUSE_BUTTON_WHEEL_DOWN else 0
	if step == 0:
		return
	_step_crisis(step)
	get_viewport().set_input_as_handled()


## 继续现载入档案最近保存的入房检查点。
func _continue_game() -> void:
	if not bool(_saves().call("continue_game")):
		_refresh_menu()


## 删除进度档案及其中断行动前二次确认。
func _ask_delete(slot: int) -> void:
	_ask("删除存档 %d？永久进度和中断的行动都将删除。\n此操作无法撤销。" % (slot + 1), _delete_slot.bind(slot))


## 删除后仍保留管理页，允许全部删除后立即新建空槽。
func _delete_slot(slot: int) -> void:
	_saves().call("delete_slot", slot)
	_refresh_theme()
	_refresh_menu()
	_set_main_active(false)
	_rebuild_slots()


## 二次确认隔离底层槽位按钮；空 action 表示只显示提示。
func _ask(text: String, action: Callable) -> void:
	_confirm_text.text = text
	_confirm_action = action
	_set_buttons_active(_slot_panel, false)
	MenuStyle.Motion.enter(_confirm_panel)
	MenuStyle.focus_later((_confirm_panel.find_child("ConfirmNo", true, false) as Button))


## 确认后执行挂起的操作。
func _confirm_yes() -> void:
	var action: Callable = _confirm_action
	_close_confirm()
	if action.is_valid():
		action.call()


## 关闭确认框并恢复管理页的按钮焦点。
func _close_confirm() -> void:
	MenuStyle.Motion.leave(_confirm_panel)
	_confirm_action = Callable()
	_set_buttons_active(_slot_panel, true)
	if MenuStyle.Motion.active(_slot_panel):
		var first: Button = _slot_list.find_child("Slot*", true, false) as Button
		if first != null:
			MenuStyle.focus_later(first)


## 返回主菜单并刷新当前载入档案的继续状态。
func _close_slots() -> void:
	MenuStyle.Motion.leave(_slot_panel)
	MenuStyle.Motion.leave(_dim)
	_set_main_active(true)
	if _return_focus != null:
		MenuStyle.focus_later(_return_focus)


## 打开设置时同样锁定主菜单。
func _open_settings() -> void:
	_set_main_active(false)
	MenuStyle.Motion.enter(_dim)
	MenuStyle.Motion.enter(_settings_panel)
	_settings_panel.call("focus_first")


## 设置关闭后恢复主菜单。
func _on_settings_closed() -> void:
	MenuStyle.Motion.leave(_dim)
	_set_main_active(true)
	MenuStyle.focus_later(_menu_buttons[3])


## 退出游戏。
func _quit() -> void:
	get_tree().quit()


## Esc 逐层返回：确认框 → 槽位面板；设置面板自行处理。
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if MenuStyle.Motion.active(_confirm_panel):
		_close_confirm()
	elif MenuStyle.Motion.active(_slot_panel):
		_close_slots()
	elif MenuStyle.Motion.active(_crisis_panel):
		_close_crisis()
	else:
		return
	get_viewport().set_input_as_handled()
