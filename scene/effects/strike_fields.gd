## ===== 共用地面投影与震荡弹、滞缓、静默的逐帧姿态 =====
extends Node2D

const SHEET: Texture2D = preload("res://resources/fx/strike_fields.png")
const WAVE: int = 0
const SLOW: int = 1
const SILENCE: int = 2

var _surface: Node2D = null ## 仅绘制代理进入地表画布，玩法节点与碰撞查询留在原世界。

## 按房间共用一层地面材质。即使房间按脚点排序，也不让整个圆环随中心点盖到角色脸上。
func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 1
	_surface = PixelFx.proxy_for(self, PackedColorArray(), &"surface")
	if _surface != null:
		_surface.draw.connect(_paint_surface.bind(_surface))
		visibility_changed.connect(_sync_visibility)
		_sync_visibility()

## 代理不在宿主子树下，需要显式传递显隐。
func _sync_visibility() -> void:
	if is_instance_valid(_surface):
		_surface.visible = is_visible_in_tree()

## 场地上一次只画一份，预览没有房间时使用宿主本身。
func _draw() -> void:
	if is_instance_valid(_surface):
		_surface.global_position = global_position.round()
		_surface.modulate = modulate
		_surface.queue_redraw()
	else:
		_paint_surface(self)

## 各种地面效果只提供自己的本地坐标画稿。
func _paint_surface(_canvas: Node2D) -> void:
	pass

## 姿态固定在范围内。持续场边界烘在最外一层像素，缩放时同步对齐判定半径。
static func paint(host: Node2D, radius: float, row: int, pose: int, tint: Color = Color.WHITE) -> void:
	if radius <= 0.0:
		return
	var dest: Rect2 = Rect2(-radius, -radius, radius * 2.0, radius * 2.0)
	var source: Rect2 = Rect2(pose * 160, row * 160, 160, 160)
	host.draw_texture_rect_region(SHEET, dest, source, tint)


## 开场合拢只播放一次，维持期局部亮边轮换，最后三格依次放开。
static func field_pose(age: float, left: float) -> int:
	if left <= 0.30:
		return clampi(11 - floori(left * 10.0), 9, 11)
	if age < 0.20:
		return clampi(floori(age * 20.0), 0, 3)
	return 4 + floori((age - 0.20) * 6.0) % 5


## 对齐同半径的真实效果，两种材质只占用边界以内的地面。
static func field(host: Node2D, radius: float, row: int, age: float, left: float) -> void:
	if radius <= 0.0 or left <= 0.0:
		return
	paint(host, radius, row, field_pose(age, left))
