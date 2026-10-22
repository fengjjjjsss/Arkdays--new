@tool
## ===== 商人透明贴图与柜台、货架、存钱罐像素家具 =====
## 商人和家具（merchant / counter / bank / shelf）走 shop_furniture.gdshader：按世界像素栅格重采样 +
## 有限色板 + 硬边 alpha，全部在 GPU 上逐像素计算，不生成替代位图、不改原图与
## AtlasTexture region。商人普通贴图以完整原图作为采样区域。
## 四种陈设的绘制矩形与脚底锚点沿用原值；柜台/存钱罐的碰撞与交互点不受影响。
extends Node2D

const COUNTER_TEXTURE: Texture2D = preload("res://resources/texture/shop/shop_counter.tres")
const SHELF_TEXTURE: Texture2D = preload("res://resources/texture/shop/shop_shelf.tres")
const BANK_TEXTURE: Texture2D = preload("res://resources/texture/shop/piggy_bank.tres")
const MERCHANT_TEXTURE: Texture2D = preload("res://resources/texture/shop/big_bob.png")
const FURNITURE_SHADER: Shader = preload("res://scene/effects/shaders/shop_furniture.gdshader")

## 一个美术像素 = 1 世界单位，与瓦片栅格、PixelFxLayer 的“1 纹素 = 1 世界像素”同口径。
const PIXEL_SIZE: float = 1.0
## 每格足迹 4×4 个采样点只用于算 alpha 覆盖率；颜色取格心的单点最近邻（保暗描边）。
const SAMPLE_TAPS: int = 4
## 覆盖率阈值：>= 实心，< 全透明，输出 alpha 只有 0 和 1。
const ALPHA_CUTOFF: float = 0.5
## 与 shop_furniture.gdshader 里 PALETTE 的条目数一致；视觉专项会断言两者相等。
const PALETTE_SIZE: int = 28

## 四种陈设的绘制矩形（本地空间，脚底锚点在 y = 0）：柜台/存钱罐与碰撞、交互点对齐。
const DRAW_RECTS: Dictionary = {
	"merchant": Rect2(-29, -62, 58, 62),
	"counter": Rect2(-58, -25, 116, 33),
	"bank": Rect2(-16, -28, 32, 30),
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

## 取出当前陈设的绘制矩形；未登记或 merchant 一律用商人矩形（原值）。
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
	result.set_shader_parameter("pixel_size", PIXEL_SIZE)
	result.set_shader_parameter("sample_taps", SAMPLE_TAPS)
	result.set_shader_parameter("alpha_cutoff", ALPHA_CUTOFF)
	result.set_shader_parameter("palette_size", PALETTE_SIZE)
	return result
