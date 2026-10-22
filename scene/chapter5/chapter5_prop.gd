## ===== 第五层地图道具（晶簇/残骸/废墟）：脚部实体在瓦片层，立体上半部遮挡时淡化 =====
## 碰撞与寻路只看 GroundTileMapLayer 的实体地面格；本节点只负责显示，不暗藏伤害或减速。
extends Sprite2D

@export var foot_size: Vector2 = Vector2(48, 32) ## 脚部实体（与瓦片层实体格一致）。
const FADE_ALPHA: float = 0.45 ## 我方角色被上半部挡住时的透明度。
var _check_left: float = 0.0

## 底部对齐脚部：position 是脚部底边中点，也是房间 Y 排序的基准，
## 所以与角色同层（z 0）：角色站在脚部前方时画在道具之上，绕到后方时被立体上半部遮住（我方再淡化）。
func _ready() -> void:
	centered = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if texture != null:
		offset = Vector2(-texture.get_width() * 0.5, -texture.get_height())
	z_index = 0

## 每 0.1 秒检查一次：队员身体落在脚部以上的贴图区域内就淡化。
func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left > 0.0 or texture == null:
		return
	_check_left = 0.1
	var upper: Rect2 = Rect2(global_position + offset, Vector2(texture.get_width(), texture.get_height() - foot_size.y))
	var hidden: bool = false
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		if node is Node2D and upper.has_point((node as Node2D).global_position):
			hidden = true
			break
	modulate.a = FADE_ALPHA if hidden else 1.0
