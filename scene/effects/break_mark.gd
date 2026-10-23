## ===== 破防记号：敌人头顶半透明的护甲碎裂标 =====
## 跟随宿主显隐：破防期间显示，破防结束或宿主死亡即隐藏；沿用2px像素栅格，不做抗锯齿。
extends Node2D

const CELL: int = 2 ## 与追猎标记同一套2px像素栅格
const ALPHA: float = 0.55 ## 半透明，不遮挡敌人与弹幕
const PLATE_COLOR: Color = Color(0.78, 0.84, 0.9) ## 护甲板浅钢色
const CRACK_COLOR: Color = Color(0.95, 0.3, 0.25) ## 裂缝红
## 护甲板轮廓（每字符一个2px格）：盾形，"#"为甲板。
const PLATE_ROWS: Array[String] = [
	".#####.",
	"#######",
	"#######",
	"#######",
	"#######",
	".#####.",
	"..###..",
	"...#...",
]
## 裂缝格（列, 行）：从上沿折线劈到底部。
const CRACK_CELLS: Array[Vector2i] = [Vector2i(3, 0), Vector2i(3, 1), Vector2i(2, 2), Vector2i(3, 3), Vector2i(4, 4), Vector2i(3, 5), Vector2i(3, 6)]
const HEAD_GAP: float = 6.0 ## 记号底边与精灵上沿的间距
const FALLBACK_HEIGHT: float = 18.0 ## 找不到精灵时的头顶高度

var host: Node = null ## 挂载的敌人。

## 挂到宿主后计算头顶位置并立即同步一次显隐。
func _ready() -> void:
	host = get_parent()
	z_as_relative = false
	z_index = 9
	position = Vector2(0.0, -_head_offset())
	_sync()

## 每帧只读宿主破防状态，不改动任何战斗数据。
func _process(_delta: float) -> void:
	_sync()

## 破防中且宿主存活才显示。
func _sync() -> void:
	var active: bool = is_instance_valid(host) and host.has_method("has_defense_break") and bool(host.call("has_defense_break")) and host.get("is_dead") != true
	if visible != active:
		visible = active

## 盾形中心对齐原点，裂缝格换成红色。
func _draw() -> void:
	var width: int = PLATE_ROWS[0].length()
	var origin: Vector2 = Vector2(-float(width * CELL) * 0.5, -float(PLATE_ROWS.size() * CELL) * 0.5)
	for row: int in range(PLATE_ROWS.size()):
		var line: String = PLATE_ROWS[row]
		for column: int in range(line.length()):
			if line[column] != "#":
				continue
			var color: Color = CRACK_COLOR if CRACK_CELLS.has(Vector2i(column, row)) else PLATE_COLOR
			draw_rect(Rect2(origin + Vector2(column * CELL, row * CELL), Vector2(CELL, CELL)), Color(color, ALPHA))

## 按宿主精灵实际上沿定位，记号悬在头顶上方。
func _head_offset() -> float:
	if host == null:
		return FALLBACK_HEIGHT
	for child: Node in host.get_children():
		var height: float = 0.0
		if child is AnimatedSprite2D:
			var animated: AnimatedSprite2D = child as AnimatedSprite2D
			if animated.sprite_frames != null and animated.sprite_frames.has_animation(animated.animation) and animated.sprite_frames.get_frame_count(animated.animation) > 0:
				var frame: Texture2D = animated.sprite_frames.get_frame_texture(animated.animation, 0)
				height = float(frame.get_height()) if frame != null else 0.0
		elif child is Sprite2D:
			var still: Sprite2D = child as Sprite2D
			height = float(still.texture.get_height()) / float(maxi(1, still.vframes)) if still.texture != null else 0.0
		if height > 0.0:
			var sprite: Node2D = child as Node2D
			return height * absf(sprite.scale.y) * 0.5 - sprite.position.y + HEAD_GAP
	return FALLBACK_HEIGHT
