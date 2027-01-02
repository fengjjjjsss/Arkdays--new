@tool
## ===== 商人透明贴图与柜台、货架、存钱罐像素家具 =====
## 商人和家具（merchant / counter / bank / shelf）走 shop_furniture.gdshader：按世界像素栅格重采样 +
## 有限色板 + 硬边 alpha，全部在 GPU 上逐像素计算，不生成替代位图、不改原图与
## AtlasTexture region。商人普通贴图以完整原图作为采样区域。
## 大鲍勃按原宽高的约四分之三绘制，存钱罐约为原尺寸的87%，商人下半身由柜台遮挡；柜台/存钱罐的碰撞与交互点不受影响。
extends Node2D

const COUNTER_TEXTURE: Texture2D = preload("res://resources/texture/shop/shop_counter.tres")
const SHELF_TEXTURE: Texture2D = preload("res://resources/texture/shop/shop_shelf.tres")
const BANK_TEXTURE: Texture2D = preload("res://resources/texture/shop/piggy_bank.tres")
const MERCHANT_TEXTURE: Texture2D = preload("res://resources/texture/shop/big_bob.png")
const FURNITURE_SHADER: Shader = preload("res://scene/effects/shaders/shop_furniture.gdshader")

## 大鲍勃与柜台、货架共用世界像素。存钱罐保留半格以辨认投币口。
const PIXEL_SIZE: float = 1.0
const DETAIL_PIXEL_SIZE: float = 0.5
## 4×4 足迹计算透明覆盖率。盔甲以格内平均色为主，压低零碎高光。
const SAMPLE_TAPS: int = 4
## 覆盖率阈值：>= 实心，< 全透明，输出 alpha 只有 0 和 1。
const ALPHA_CUTOFF: float = 0.5
## 与 shop_furniture.gdshader 里 PALETTE 的条目数一致；视觉专项会断言两者相等。
const PALETTE_SIZE: int = 28

## 四种陈设的绘制矩形（本地空间，只下移商人画面，让腿部落在柜台后；存钱罐下沿在 y = 2）：柜台/存钱罐与碰撞、交互点对齐。
const DRAW_RECTS: Dictionary = {
	"merchant": Rect2(-22, -39, 44, 47),
	"counter": Rect2(-58, -25, 116, 33),
	"bank": Rect2(-14, -24, 28, 26),
	"shelf": Rect2(-72, -37, 144, 37),
}
## 商人与三种家具共用像素化材质和锁定色板。
const FURNITURE_TEXTURES: Dictionary = {
	"merchant": MERCHANT_TEXTURE,
	"counter": COUNTER_TEXTURE,
	"shelf": SHELF_TEXTURE,
	"bank": BANK_TEXTURE,
}

## 选择安全屋陈设：merchant（商人）/ counter（柜台）/ bank（存钱罐）/ shelf（货架）。
@export_enum("merchant", "counter", "bank", "shelf") var visual_kind: String = "merchant":
	set(value):
		visual_kind = value
		_apply_furniture_material()
		queue_redraw()

## 进入场景时按当前 visual_kind 挂/摘材质；@tool 下编辑器打开场景同样生效。
func _ready() -> void:
	_apply_furniture_material()
	if visual_kind == "counter" and get_parent() != null and get_parent().name == &"Counter" and not has_node("CounterLip"):
		var lip: Node2D = Node2D.new()
		lip.name = "CounterLip"
		lip.position.y = -27
		lip.show_behind_parent = true
		lip.draw.connect(_draw_counter_lip.bind(lip))
		add_child(lip)
	if not Engine.is_editor_hint() and visual_kind == "shelf" and name == &"StockShelf" and get_parent().has_node("Merchant"):
		var stall: Node2D = preload("res://scene/events/field_stall_art.gd").new()
		self_modulate = Color(0.60, 0.66, 0.71)
		stall.name = "FieldStall"
		add_child(stall)

## 取出当前陈设的绘制矩形；未登记或 merchant 一律用商人矩形。
func get_draw_rect() -> Rect2:
	var rect: Rect2 = DRAW_RECTS["merchant"]
	if DRAW_RECTS.has(visual_kind):
		rect = DRAW_RECTS[visual_kind]
	return rect

## 按 visual_kind 为商人与家具绑定相同像素栅格材质。
func _apply_furniture_material() -> void:
	material = _build_furniture_material(visual_kind)

## 商人与家具均保留原贴图，通过材质统一为硬边像素。
func _draw() -> void:
	if visual_kind == "counter":
		_draw_counter()
	elif visual_kind == "bank":
		_draw_bank()
	elif visual_kind == "shelf":
		_draw_shelf()
	else:
		_draw_merchant()

## Big Bob: charcoal heavy armor, slit-window black helmet and a yellow-black chainsaw.
func _draw_merchant() -> void:
	var rect: Rect2 = DRAW_RECTS["merchant"]
	draw_texture_rect(MERCHANT_TEXTURE, rect, false)

## 柜台中间原有的低缺口会露出商人的靴子。折边位于人物之前、货物之后。
func _draw_counter_lip(lip: Node2D) -> void:
	lip.draw_rect(Rect2(-47, 0, 94, 10), Color("#0e1013"))
	# 货箱之间留有几处透明缝，用背板接到柜身，避免穿出靴子和锯齿。
	lip.draw_rect(Rect2(-23, 10, 46, 12), Color("#1b1f23"))
	lip.draw_rect(Rect2(-46, 1, 92, 8), Color("#2b3036"))
	lip.draw_rect(Rect2(-46, 1, 92, 1), Color("#6b747c"))
	lip.draw_rect(Rect2(-45, 2, 90, 2), Color("#3d434a"))
	lip.draw_rect(Rect2(-16, 1, 28, 1), Color("#525a62"))
	for x: int in [-30, 26]:
		lip.draw_rect(Rect2(x, 1, 4, 4), Color("#1b1f23"))
		lip.draw_rect(Rect2(x + 1, 1, 2, 2), Color("#a79c8b"))

## 柜台贴图的下沿与原碰撞范围对齐。
func _draw_counter() -> void:
	var rect: Rect2 = DRAW_RECTS["counter"]
	draw_texture_rect(COUNTER_TEXTURE, rect, false)

## 存钱罐保留脚下小体积碰撞及原交互位置。
func _draw_bank() -> void:
	var rect: Rect2 = DRAW_RECTS["bank"]
	draw_texture_rect(BANK_TEXTURE, rect, false)

## 货架在商人背后绘制，店内物资不挡通路。
func _draw_shelf() -> void:
	var rect: Rect2 = DRAW_RECTS["shelf"]
	draw_texture_rect(SHELF_TEXTURE, rect, false)

## 家具贴图的 AtlasTexture region 原样读出来当 uniform，采样绝不越出该区域。
func _build_furniture_material(kind: String) -> ShaderMaterial:
	if not FURNITURE_TEXTURES.has(kind):
		return null
	var texture: Texture2D = FURNITURE_TEXTURES[kind]
	var atlas_texture: AtlasTexture = texture as AtlasTexture
	var source: Texture2D = texture
	var region: Rect2 = Rect2(Vector2.ZERO, texture.get_size())
	if atlas_texture != null:
		if atlas_texture.atlas == null:
			return null
		source = atlas_texture.atlas
		region = atlas_texture.region
	var page_size: Vector2 = source.get_size()
	if page_size.x < 1.0 or page_size.y < 1.0:
		return null
	var rect: Rect2 = DRAW_RECTS[kind]
	var result: ShaderMaterial = ShaderMaterial.new()
	result.shader = FURNITURE_SHADER
	result.set_shader_parameter("source_tex", source)
	result.set_shader_parameter("atlas_size", page_size)
	result.set_shader_parameter("region_uv", Vector4(
		region.position.x / page_size.x, region.position.y / page_size.y,
		region.size.x / page_size.x, region.size.y / page_size.y))
	result.set_shader_parameter("draw_rect", Vector4(
		rect.position.x, rect.position.y, rect.size.x, rect.size.y))
	result.set_shader_parameter("pixel_size", DETAIL_PIXEL_SIZE if kind == "bank" else PIXEL_SIZE)
	result.set_shader_parameter("armor", kind == "merchant")
	result.set_shader_parameter("sample_taps", SAMPLE_TAPS)
	result.set_shader_parameter("bank_coin", kind == "bank")
	result.set_shader_parameter("alpha_cutoff", ALPHA_CUTOFF)
	result.set_shader_parameter("palette_size", PALETTE_SIZE)
	return result
