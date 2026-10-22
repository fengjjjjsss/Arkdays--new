## =============================================================================
## pixel_fx_preview.gd — 程序化像素特效预览台（scene/pixel_fx_preview.tscn，F6）
## =============================================================================
## 龙门瓦片地面 + 两名第四章角色作尺寸参照，镜头倍率与第四章普通房一致（2.25）。
##   数字键 1~9   在鼠标处播放 resources/fx/pixel/ 下第 N 个预设
##   鼠标左键      在鼠标处播放当前选中的预设
##   Tab          切换选中预设
##   Space        开关自动轮播
##   Z            在 2.25 / 1.6 两种镜头倍率间切换（普通房 / Boss 房）
## 新增 .tres 后无需改本脚本，会自动出现在列表里。
## =============================================================================
extends Node2D

const TILES: Texture2D = preload("res://resources/texture/floor4/lungmen_static.png")
const ACTOR_FRAMES: SpriteFrames = preload("res://resources/animation/floor4/rhodes_reserve_caster_frames.tres")
const POLICE_FRAMES: SpriteFrames = preload("res://resources/animation/floor4/lungmen_police_melee_frames.tres")
const ROOM_SIZE: Vector2 = Vector2(512.0, 288.0) ## 与 1152×648 窗口在 2.25 倍下的可见范围一致。

var presets: Array[PixelFxPreset] = [] ## 自动收集的全部预设。
var selected: int = 0 ## 当前选中预设。
var auto_play: bool = true ## 自动轮播开关。
var camera: Camera2D = null
var _label: Label = null
var _auto_left: float = 0.4

## 搭建地面、参照角色、镜头与说明文字。
func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	presets = PixelFx.all_presets()
	camera = Camera2D.new()
	camera.zoom = Vector2.ONE * 2.25
	camera.position = ROOM_SIZE * 0.5
	add_child(camera)
	camera.make_current()
	for index: int in range(2):
		var actor: AnimatedSprite2D = AnimatedSprite2D.new()
		actor.sprite_frames = ACTOR_FRAMES if index == 0 else POLICE_FRAMES
		var animations: PackedStringArray = actor.sprite_frames.get_animation_names()
		actor.animation = StringName(animations[0])
		actor.play()
		actor.position = ROOM_SIZE * 0.5 + Vector2(-70.0 + 140.0 * float(index), 10.0)
		actor.scale = Vector2.ONE * (0.365625 if index == 0 else 0.9) ## 与 chapter4_*.tres 的 visual_scale 一致
		add_child(actor)
	var ui: CanvasLayer = CanvasLayer.new()
	add_child(ui)
	_label = Label.new()
	_label.position = Vector2(12.0, 8.0)
	ui.add_child(_label)
	_refresh_label()

## 用原生 16px 龙门瓦片铺地，便于对照像素尺度与配色。
func _draw() -> void:
	var cell: Vector2 = Vector2(16.0, 16.0)
	for y: int in range(int(ROOM_SIZE.y / 16.0) + 1):
		for x: int in range(int(ROOM_SIZE.x / 16.0) + 1):
			var source: Rect2 = Rect2(Vector2(0.0 if (x + y) % 7 != 0 else 16.0, 0.0), cell)
			draw_texture_rect_region(TILES, Rect2(Vector2(x, y) * 16.0, cell), source)

## 自动轮播：依次在场地几个点播放全部预设。
func _process(delta: float) -> void:
	if not auto_play or presets.is_empty():
		return
	_auto_left -= delta
	if _auto_left > 0.0:
		return
	_auto_left = 0.9
	play(selected, ROOM_SIZE * 0.5 + Vector2(0.0, -6.0))
	selected = (selected + 1) % presets.size()
	_refresh_label()

## 播放第 index 个预设；激光从左侧指向目标点。
func play(index: int, at: Vector2) -> PixelFxEffect:
	if index < 0 or index >= presets.size():
		return null
	var preset: PixelFxPreset = presets[index]
	for shape: PixelFxShape in preset.shapes:
		if shape != null and shape.mode == 4:
			return PixelFx.beam(self, at + Vector2(-120.0, -20.0), at)
	if preset == PixelFx.ORIGINIUM_BURST:
		return PixelFx.originium_burst(self, at, Vector2.RIGHT)
	return PixelFx.spawn(self, preset, at)

## 键鼠交互。
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: InputEventKey = event as InputEventKey
		if key.keycode >= KEY_1 and key.keycode <= KEY_9:
			selected = mini(int(key.keycode - KEY_1), presets.size() - 1)
			play(selected, get_global_mouse_position())
		elif key.keycode == KEY_TAB:
			selected = (selected + 1) % maxi(presets.size(), 1)
		elif key.keycode == KEY_SPACE:
			auto_play = not auto_play
		elif key.keycode == KEY_Z:
			camera.zoom = Vector2.ONE * (1.6 if camera.zoom.x > 2.0 else 2.25)
		_refresh_label()
	elif event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		play(selected, get_global_mouse_position())

## 顶部说明。
func _refresh_label() -> void:
	if _label == null or presets.is_empty():
		return
	var names: PackedStringArray = PackedStringArray()
	for index: int in range(presets.size()):
		var mark: String = "▶" if index == selected else " "
		names.append("%s%d %s" % [mark, index + 1, String(presets[index].id)])
	_label.text = "程序化像素特效预览  [1-9/左键 播放  Tab 切换  Space 轮播:%s  Z 镜头:%.2f]\n%s" % ["开" if auto_play else "关", camera.zoom.x if camera != null else 2.25, "  ".join(names)]
