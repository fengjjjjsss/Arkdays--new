## ===== 博士指挥半身像：五种同风格像素姿势，全部使用透明纹理 =====
## 与战略态势同步，不显示态势名；以最近邻采样保持手套与兜帽轮廓。
extends Control

const TEXTURES: Dictionary = {
	"economy": preload("res://resources/texture/floor5/doctor_economy.png"),
	"defense": preload("res://resources/texture/floor5/doctor_defense.png"),
	"counter": preload("res://resources/texture/floor5/doctor_counter.png"),
	"hunt": preload("res://resources/texture/floor5/doctor_hunt.png"),
	"decisive": preload("res://resources/texture/floor5/doctor_decisive.png"),
} ## 经营、防御、反攻、猎杀、决战各自的独立姿势。

const COAT_SPANS: Dictionary = {
	"economy": Vector2i(29, 86), "defense": Vector2i(35, 108),
	"counter": Vector2i(28, 93), "hunt": Vector2i(25, 67),
	"decisive": Vector2i(40, 121),
} ## 各姿势躯干衣服的横向范围，不移动头部与手臂。
const HEM_BOTTOM: int = 102 ## 人物局部底线：HUD偏移-4后恰好接到血条y98。

var posture: String = "economy" ## 与DoctorStrategy使用相同态势键。

## 初始化尺寸与输入穿透；人物不拦截战场操作。
func _ready() -> void:
	custom_minimum_size = Vector2(180, 104)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	clip_contents = false

## 只在姿势变化时重绘，不修改战斗状态。
func set_posture(value: String) -> void:
	var next: String = value if TEXTURES.has(value) else "economy"
	if posture == next:
		return
	posture = next
	queue_redraw()

## 衣服下缘按原像素延伸到血条上沿，头部与手臂保持原位置；血条仍在前层。
func _draw() -> void:
	var texture: Texture2D = TEXTURES[posture] as Texture2D
	var dimensions: Vector2 = texture.get_size()
	var at: Vector2 = Vector2(floorf((180.0 - dimensions.x) * 0.5), 0)
	var pixels: Image = texture.get_image()
	var span: Vector2i = COAT_SPANS[posture]
	for x: int in range(span.x, span.y):
		for y: int in range(mini(HEM_BOTTOM - 1, pixels.get_height() - 1), 77, -1):
			var color: Color = pixels.get_pixel(x, y)
			if color.a < 0.5:
				continue
			if y + 1 < HEM_BOTTOM:
				draw_rect(Rect2(at + Vector2(x, y + 1), Vector2(1, HEM_BOTTOM - y - 1)), color)
			break
	draw_texture(texture, at)
