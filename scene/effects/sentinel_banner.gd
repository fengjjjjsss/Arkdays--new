## ===== 不灭旗帜：插在地图中央的萨卡兹战旗 =====
## 纯表现节点，不参与碰撞与伤害；旗子从开场立到房间结束，持旗者阵亡也不倒。
## 有旗帜图集（含 wave 动作）时播放图集，否则用程序像素绘制旗杆与飘动的旗面。
extends Node2D

## ===== 参数 =====

const POLE_HEIGHT: float = 46.0 ## 旗杆高度（世界像素）。
const CLOTH_WIDTH: int = 22 ## 旗面宽度（世界像素，按2像素一列绘制）。
const CLOTH_HEIGHT: float = 15.0 ## 旗面高度。
const POLE_COLOR: Color = Color(0.13, 0.12, 0.14) ## 黑铁旗杆。
const CLOTH_COLOR: Color = Color(0.16, 0.55, 0.50) ## 青绿旗面。
const CLOTH_SHADE: Color = Color(0.10, 0.36, 0.34) ## 旗面暗部与破口边。
const FRAME_SECONDS: float = 0.14 ## 程序旗面的飘动帧间隔。
const SPRITE_SCALE: float = 0.8 ## 旗帜图集显示倍率，与持旗者图集一致。
const SPRITE_OFFSET: Vector2 = Vector2(-16.0, -20.0) ## 图集偏移（纹素）：旗杆对齐原点，杆底与持旗者脚底同高。
const FLASH_TINT: Color = Color(0.7, 1.4, 1.25, 1.0) ## 图集旗面强化亮闪。
@export var frames: SpriteFrames = null ## 旗帜图集；为空时用程序绘制。
var _phase: int = 0 ## 程序旗面当前飘动帧。
var _frame_left: float = 0.0 ## 距下一飘动帧的秒数。
var _pulse_left: float = 0.0 ## 强化闪光剩余秒数。
var _sprite: AnimatedSprite2D = null ## 图集旗面；程序旗时为空。

## ===== 生命周期 =====

## 有图集就交给 AnimatedSprite2D，旗杆底部对齐本节点原点下方的脚底基线。
func _ready() -> void:
	z_index = 1
	if frames != null and frames.has_animation(&"wave"):
		_sprite = AnimatedSprite2D.new()
		_sprite.name = "BannerSprite"
		_sprite.sprite_frames = frames
		_sprite.scale = Vector2.ONE * SPRITE_SCALE
		_sprite.offset = SPRITE_OFFSET
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_sprite.play(&"wave")
		add_child(_sprite)

## 程序旗面按固定帧间隔飘动，强化闪光逐渐褪去。
func _process(delta: float) -> void:
	_pulse_left = maxf(0.0, _pulse_left - delta)
	if _sprite != null:
		return
	_frame_left -= delta
	if _frame_left <= 0.0:
		_frame_left += FRAME_SECONDS
		_phase = (_phase + 1) % 4
		queue_redraw()

## 每次强化时旗面短暂发亮。
func flash() -> void:
	_pulse_left = 0.35
	if _sprite != null:
		var tween: Tween = create_tween()
		tween.tween_property(_sprite, "self_modulate", FLASH_TINT, 0.1)
		tween.tween_property(_sprite, "self_modulate", Color.WHITE, 0.25)
		return
	queue_redraw()

## 绘制旗杆与按列起伏的旗面；有图集时不画程序旗。
func _draw() -> void:
	if _sprite != null:
		return
	draw_rect(Rect2(-1.0, -POLE_HEIGHT, 2.0, POLE_HEIGHT), POLE_COLOR)
	draw_rect(Rect2(-2.0, -POLE_HEIGHT - 2.0, 4.0, 2.0), POLE_COLOR)
	var glow: float = clampf(_pulse_left / 0.35, 0.0, 1.0)
	var cloth: Color = CLOTH_COLOR.lerp(Color(0.55, 1.0, 0.9), glow * 0.6)
	var column: int = 0
	while column < CLOTH_WIDTH:
		var wave: float = roundf(sin(float(column) * 0.45 + float(_phase) * 1.57) * 1.5)
		var top: float = -POLE_HEIGHT + 1.0 + wave + float(column) * 0.12
		var height: float = CLOTH_HEIGHT - float(column) * 0.18
		draw_rect(Rect2(1.0 + float(column), top, 2.0, height), cloth)
		draw_rect(Rect2(1.0 + float(column), top + height - 2.0, 2.0, 2.0), CLOTH_SHADE)
		column += 2
