## ===== 行军摊位与事件道具共用图集，陈设不碰撞、不参与交互 =====
extends Node2D

const PART: Script = preload("res://scene/events/event_texture_part.gd")
const SHEET: Texture2D = preload("res://resources/texture/shop/field_stalls.png")
const DISPLAYS: Texture2D = preload("res://resources/texture/shop/field_displays.png")
const DISPLAY_REGIONS: Dictionary = {
	"case": Rect2(25, 61, 389, 311),
	"projector": Rect2(431, 130, 394, 226),
	"sign": Rect2(879, 40, 332, 356),
	"tonic": Rect2(105, 429, 238, 400),
	"soup": Rect2(474, 430, 320, 400),
	"soda": Rect2(935, 425, 213, 411),
	"tarp": Rect2(13, 863, 396, 367),
	"rug": Rect2(414, 895, 425, 316),
	"cable": Rect2(843, 873, 397, 352),
}
## 透明间隔不等宽，各件独立取景，最下行分别是遮棚、物资和营灯。
const REGIONS: Dictionary = {
	"bench": Rect2(10, 30, 420, 380),
	"machine": Rect2(454, 32, 368, 383),
	"lottery": Rect2(925, 12, 311, 407),
	"drink": Rect2(69, 429, 279, 399),
	"map": Rect2(395, 477, 453, 334),
	"wish": Rect2(864, 444, 377, 366),
	"canopy": Rect2(0, 972, 412, 193),
	"cargo": Rect2(432, 881, 392, 333),
	"lamp": Rect2(934, 841, 245, 395),
}
const AMBER: Color = Color("#ffad48")
const ICE: Color = Color("#58edff")
static var _halo: GradientTexture2D

## 图集区域只读，复用原有商铺材质、半纹素夹边和世界像素网格。
static func piece(parent: Node2D, title: String, key: String, rect: Rect2) -> Node2D:
	var atlas: AtlasTexture = AtlasTexture.new()
	if DISPLAY_REGIONS.has(key):
		atlas.atlas = DISPLAYS
		atlas.region = DISPLAY_REGIONS[key]
	else:
		atlas.atlas = SHEET
		atlas.region = REGIONS[key]
	var part: Node2D = PART.new() as Node2D
	part.name = title
	part.call("setup", atlas, rect)
	(part.material as ShaderMaterial).set_shader_parameter("field_ink", true)
	parent.add_child(part)
	return part

## 营灯与线圈共用一张低分辨率径向衰减图，透明边缘不挡角色。
static func halo(parent: Node2D, at: Vector2, diameter: Vector2, tint: Color, strength: float) -> Sprite2D:
	if _halo == null:
		_halo = GradientTexture2D.new()
		_halo.width = 48
		_halo.height = 48
		_halo.fill = GradientTexture2D.FILL_RADIAL
		_halo.fill_from = Vector2(0.5, 0.5)
		_halo.fill_to = Vector2(1.0, 0.5)
		var ramp: Gradient = Gradient.new()
		ramp.offsets = PackedFloat32Array([0.0, 0.32, 0.72, 1.0])
		ramp.colors = PackedColorArray([Color.WHITE, Color(1,1,1,0.54), Color(1,1,1,0.09), Color(1,1,1,0)])
		_halo.gradient = ramp
	var glow: Sprite2D = Sprite2D.new()
	glow.texture = _halo
	glow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	glow.position = at
	glow.scale = diameter / 48.0
	glow.modulate = Color(tint, strength)
	var blend: CanvasItemMaterial = CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow.material = blend
	parent.add_child(glow)
	return glow

## 脚边三层扁投影跟随物体宽度，避免每种事件都踩在同一块方形阴影上。
static func shade(canvas: Node2D, at: Vector2, width: float, depth: float) -> void:
	for step: int in range(3):
		var inset: float = float(step) * 0.12
		canvas.draw_set_transform(at + Vector2(0, -step), 0.0, Vector2(width, depth) * (0.5 - inset))
		canvas.draw_circle(Vector2.ZERO, 1.0, Color(0.025, 0.038, 0.065, 0.20 + 0.07 * step))
	canvas.draw_set_transform(Vector2.ZERO)

## 按货架局部坐标布置，两种房宽共用，商人和柜台仍在棚前。
func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var canvas: Node2D = piece(self, "ShopMat", "tarp", Rect2(-66, 5, 132, 59))
	canvas.show_behind_parent = true
	canvas.modulate = Color(0.82,0.84,0.84)
	# 灯光落在货架和人物之间，为深色肩甲留出一圈暖背景。
	halo(self, Vector2(-3, -9), Vector2(54, 39), Color("#ffc980"), 0.45)
	piece(self, "Awning", "canopy", Rect2(-88, -64, 176, 31))
	piece(self, "SpareRadio", "cargo", Rect2(-103, -11, 39, 33))
	piece(self, "FieldLamp", "lamp", Rect2(72, -33, 31, 51))
	halo(self, Vector2(77,-17), Vector2(46,44), AMBER, 0.52)
	halo(self, Vector2(77,17), Vector2(67,24), AMBER, 0.18)
	for x: int in [-68, -49, -29, -14, 9, 28, 47, 70]:
		halo(self, Vector2(x, -37), Vector2(18, 16), AMBER, 0.25)

## 让地毯与电缆依附地面，所有队员从上面经过，翻页与交易重建均不重复铺设。
static func stage(room: Node2D, kind: String) -> void:
	var ground: Node2D = room.get_node_or_null("GroundTileMapLayer") as Node2D
	if ground == null or ground.has_node("EventDressing"):
		return
	var floor_art: Node2D = Node2D.new()
	floor_art.name = "EventDressing"
	ground.add_child(floor_art)
	floor_art.global_transform = room.global_transform
	match kind:
		"workshop":
			_mat(floor_art, "tarp", Rect2(38, 36, 76, 48))
			_mat(floor_art, "cable", Rect2(177, 46, 37, 26))
			halo(floor_art, Vector2(212,65), Vector2(84,37), ICE, 0.18)
		"drink":
			_mat(floor_art, "cable", Rect2(146, 43, 35, 21))
			_mat(floor_art, "tarp", Rect2(47, 107, 194, 27))
			halo(floor_art, Vector2(144,62), Vector2(80,33), ICE, 0.25)
		"lottery", "exchange", "wish":
			_mat(floor_art, "rug", Rect2(90, 32, 108, 42))
			if kind == "lottery":
				_mat(floor_art, "cable", Rect2(152, 48, 32, 20))
				halo(floor_art, Vector2(144,68), Vector2(94,34), AMBER, 0.26)
			if kind == "wish":
				halo(floor_art, Vector2(144,56), Vector2(99,55), AMBER, 0.24)
		"scout", "dispute":
			_mat(floor_art, "tarp", Rect2(94, 35, 100, 40))
		"centurion", "standard":
			_mat(floor_art, "rug", Rect2(104, 35, 80, 50))

## 降低地面织物和线缆的明度，主物件与走动角色保持前景对比。
static func _mat(parent: Node2D, key: String, rect: Rect2) -> void:
	var item: Node2D = piece(parent, key.capitalize(), key, rect)
	item.modulate = Color(0.72, 0.74, 0.76)

## 门面下的货物接地，柜台前沿留出空地给来客。
func _draw() -> void:
	shade(self, Vector2(0, 0), 153.0, 9.0)
	shade(self, Vector2(-84, 22), 46.0, 10.0)
	shade(self, Vector2(86, 18), 28.0, 8.0)
	shade(self, Vector2(0, 47), 125.0, 12.0)
	shade(self, Vector2(72, 60), 35.0, 9.0)
	for side: int in [-1, 1]:
		var x: int = side * 75
		draw_rect(Rect2(x-2,-49,5,56),Color("#181f26"))
		draw_rect(Rect2(x-1,-48,2,52),Color("#5c6666"))
		for y: int in [-26, -10, 2]:
			draw_rect(Rect2(x-3,y,7,2),Color("#252d34"))
			draw_rect(Rect2(x-2,y,4,1),Color("#a99362"))
