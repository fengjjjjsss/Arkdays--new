## ===== 穿刺手卡肉火星：重击时朝冲刺方向迸出的一簇火星 =====
## 用户绘制的特效表 sparks 动作（64x64格，画面朝右）：闪光后火星成锥形飞散熄灭，播完自行释放。
extends AnimatedSprite2D

## ===== 参数 =====

const FRAMES: SpriteFrames = preload("res://resources/animation/sarkaz/sarkaz_piercer_fx_frames.tres") ## 穿刺手特效图集。
const DISPLAY_SCALE: float = 0.75 ## 显示倍率：火星锥约与一名队员等宽。
const ORIGIN_OFFSET: Vector2 = Vector2(14, 0) ## 闪光点在格内偏左，整体右移让闪光落在撞击点。

## 在 world_position 朝 direction 迸出一簇火星。
static func burst(context: Node, world_position: Vector2, direction: Vector2) -> Node2D:
	if context == null or not context.is_inside_tree():
		return null
	var node: AnimatedSprite2D = (load("res://scene/effects/piercer_sparks.gd") as Script).new() as AnimatedSprite2D
	node.name = "PiercerSparks"
	node.z_index = 20
	context.add_child(node)
	node.global_position = world_position
	node.rotation = (direction if direction != Vector2.ZERO else Vector2.RIGHT).angle()
	return node

## 播放一次火星，播完释放。
func _ready() -> void:
	sprite_frames = FRAMES
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	scale = Vector2.ONE * DISPLAY_SCALE
	offset = ORIGIN_OFFSET
	animation_finished.connect(queue_free)
	play(&"sparks")
