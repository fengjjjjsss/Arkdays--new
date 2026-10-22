## ===== 事件实物贴图部件：复用商店世界像素采样与现有图集 =====
extends Node2D

var source_texture: Texture2D = null ## 原有素材，不生成平行位图。
var draw_rect: Rect2 = Rect2() ## 脚底锚定的目标体型。

## 图集逐层展开后使用已有商店材质，像素尺寸与场景保持一致。
func setup(texture: Texture2D, rect: Rect2) -> void:
	source_texture = texture
	draw_rect = rect
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var page: Texture2D = texture
	var region: Rect2 = Rect2(Vector2.ZERO,texture.get_size())
	while page is AtlasTexture:
		var atlas: AtlasTexture = page as AtlasTexture
		region.position += atlas.region.position
		page = atlas.atlas
	var size: Vector2 = page.get_size()
	var pixels: ShaderMaterial = ShaderMaterial.new()
	pixels.shader = preload("res://scene/effects/shaders/shop_furniture.gdshader")
	pixels.set_shader_parameter("source_tex",page)
	pixels.set_shader_parameter("atlas_size",size)
	pixels.set_shader_parameter("region_uv",Vector4(region.position.x/size.x,region.position.y/size.y,region.size.x/size.x,region.size.y/size.y))
	pixels.set_shader_parameter("draw_rect",Vector4(rect.position.x,rect.position.y,rect.size.x,rect.size.y))
	pixels.set_shader_parameter("pixel_size",1.0)
	pixels.set_shader_parameter("sample_taps",4)
	pixels.set_shader_parameter("alpha_cutoff",0.5)
	pixels.set_shader_parameter("palette_size",28)
	material = pixels
	queue_redraw()

## 世界栅格由材质锁定，轮廓与颜色直接取复用素材。
func _draw() -> void:
	if source_texture != null:
		draw_texture_rect(source_texture,draw_rect,false)
