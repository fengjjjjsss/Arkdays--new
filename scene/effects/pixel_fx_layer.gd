## =============================================================================
## pixel_fx_layer.gd — 按房间和用途共享的低分辨率特效画布
## =============================================================================
## 为什么需要：镜头 zoom 为 2.25（Boss 房 1.6）这类非整数倍率，直接在世界里
## draw_line / draw_arc 的特效会以屏幕分辨率抗锯齿，线条比角色像素细且粗细
## 不均，和逐像素绘制的角色、瓦片格格不入。
##
## 做法：特效节点画进一个 SubViewport，它的 1 个纹素 = 1 个世界像素，并跟随
## 当前镜头可见区域（左上角吸附到整数世界坐标）；再用 Sprite2D 把这张纹理
## 原样贴回世界。镜头放大时，特效像素与角色像素一起被最近邻放大，严格对齐。
## 贴回时经过 pixel_fx_composite.gdshader：按材质做抖动、分级半透明和色板吸附。
##
## 同类特效共用一张渲染目标，爆炸前后景也共用同一份像素；没有活动特效时
## 子视口停止刷新、贴图隐藏。物理查询仍由原特效逻辑节点在主世界中完成，
## 低分辨率层里只放纯视觉节点。
## =============================================================================
extends Node2D
class_name PixelFxLayer

const COMPOSITE_SHADER: Shader = preload("res://scene/effects/shaders/pixel_fx_composite.gdshader")
const LAYER_NAME: StringName = &"PixelFxLayer"
const MARGIN: int = 16 ## 可见区域四周留白（世界像素），镜头当帧移动也不露边。
const MAX_PALETTE: int = 64 ## 合成着色器色板上限。
const FX_Z_INDEX: int = 8 ## 原有专属特效层。
const STRIKE_Z: int = 5 ## 近战与命中，高于高台上的单位，低于飞行弹体、状态标记和预警。
const HEAT_OPACITY: float = 0.52 ## 前景白芯的混合上限。
const HEAT_Z: int = 2 ## 单位身前只透出火光，烟与地面尘浪留在身后。
## 与地砖同为 z=0，按此顺序插到瓦片之后，避免首个触发的技能决定前后关系。
const FLOOR_ORDER: Array[StringName] = [&"ground", &"surface", &"blast"]
## 每层共用 [不透明度上限, z_index, 半透明档数]。0 档仍用原来的 Bayer 抖动。
## 所有同层图元先合成再限幅，三发同时命中也不会叠成一整块实色。
const VARIANTS: Dictionary = {
	&"": [1.0, FX_Z_INDEX, 0],
	&"ground": [0.3, 0, 0], ## 干员领域底色。
	&"surface": [0.76, 0, 24], ## 地面压力波和领域切面。
	&"blast": [0.92, 0, 12], ## 后景烟火与尘浪，前景只采样其中的高温色阶。
	&"strike": [0.96, STRIKE_Z, 12], ## 刀锋、晶体、枪焰与命中。
	&"soft": [0.75, 9, 0], ## 百夫长三阶段火柱。
	&"over": [1.0, 10, 4], ## 危险预警和保护罩。
}

var viewport: SubViewport = null ## 低分辨率渲染目标。
var canvas: Node2D = null ## 特效挂载点（世界坐标）。
var display: Sprite2D = null ## 贴回世界的显示精灵。
var origin: Vector2i = Vector2i.ZERO ## 子视口左上角对应的世界整数坐标。
var _heat: Sprite2D = null ## 继承后景的可见性与镜头位移，不另建子视口。
var _material: ShaderMaterial = null
var _palette: PackedColorArray = PackedColorArray()
var _palette_dirty: bool = false
var _active: bool = false
var variant: StringName = &"" ## 本层的合成参数键（见 VARIANTS）。

## 取得（必要时创建）上下文节点所在房间的特效层。房间 = 根视口下最上层的祖先。
## layer_variant 选择合成参数（见 VARIANTS），每种参数每个房间各一层。
static func for_context(context: Node, layer_variant: StringName = &"") -> PixelFxLayer:
	if context == null or not is_instance_valid(context) or not context.is_inside_tree():
		return null
	var room: Node = context
	var root: Node = context.get_tree().root
	while room.get_parent() != null and room.get_parent() != root:
		room = room.get_parent()
	if room == root:
		return null
	var layer_name: String = String(LAYER_NAME) if layer_variant == &"" else "%s_%s" % [LAYER_NAME, layer_variant]
	var existing: PixelFxLayer = room.get_node_or_null(NodePath(layer_name)) as PixelFxLayer
	if existing != null and not existing.is_queued_for_deletion():
		return existing
	var layer: PixelFxLayer = PixelFxLayer.new()
	layer.name = layer_name
	layer.apply_variant(layer_variant)
	room.add_child(layer)
	var rank: int = FLOOR_ORDER.find(layer.variant)
	if rank >= 0:
		var after_tiles: int = 0
		for child: Node in room.get_children():
			## 荒原的负层装饰瓦片可能排在玩家节点之后，不能把地表特效带到玩家身前。
			if child is TileMapLayer and (child as TileMapLayer).z_index == 0:
				after_tiles = child.get_index() + 1
			elif child is PixelFxLayer:
				var other: int = FLOOR_ORDER.find((child as PixelFxLayer).variant)
				if other >= 0 and other < rank:
					after_tiles = child.get_index() + 1
		room.move_child(layer, after_tiles)
	return layer

## 套用一组合成参数：整层不透明度与层级。
func apply_variant(layer_variant: StringName) -> void:
	variant = layer_variant if VARIANTS.has(layer_variant) else &""
	var settings: Array = VARIANTS[variant]
	z_index = int(settings[1])
	_material.set_shader_parameter("layer_opacity", float(settings[0]))
	_material.set_shader_parameter("alpha_levels", int(settings[2]))
	_material.set_shader_parameter("alpha_floor", 0.012 if variant == &"surface" else 0.08)
	_material.set_shader_parameter("fire_pass", 1 if variant == &"blast" else 0)
	if variant == &"blast" and _heat == null:
		_heat = Sprite2D.new()
		_heat.name = "Heat"
		_heat.centered = false
		_heat.z_index = HEAT_Z
		_heat.texture = display.texture
		var light: ShaderMaterial = ShaderMaterial.new()
		light.shader = COMPOSITE_SHADER
		light.set_shader_parameter("fire_pass", 2)
		light.set_shader_parameter("layer_opacity", HEAT_OPACITY)
		light.set_shader_parameter("alpha_levels", int(settings[2]))
		_heat.material = light
		display.add_child(_heat)
	if _heat != null:
		_heat.visible = variant == &"blast"

## 建立子视口、挂载点与合成显示；房间释放时一起释放。
func _init() -> void:
	add_to_group(&"pixel_fx_layer")
	process_priority = 1000 ## 在镜头更新之后再取可见区域。
	viewport = SubViewport.new()
	viewport.name = "Viewport"
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.snap_2d_transforms_to_pixel = true
	viewport.snap_2d_vertices_to_pixel = true
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.size = Vector2i(64, 64)
	add_child(viewport)
	canvas = Node2D.new()
	canvas.name = "Canvas"
	viewport.add_child(canvas)
	_material = ShaderMaterial.new()
	_material.shader = COMPOSITE_SHADER
	display = Sprite2D.new()
	display.name = "Display"
	display.centered = false
	display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display.material = _material
	display.visible = false
	add_child(display)
	z_index = FX_Z_INDEX

## 贴图在加入场景树后才可取得。
func _ready() -> void:
	display.texture = viewport.get_texture()
	if _heat != null:
		_heat.texture = display.texture
	_sync_region()

## 跟随镜头；无特效时停止刷新以免空耗。
func _process(_delta: float) -> void:
	var busy: bool = canvas.get_child_count() > 0
	if busy != _active:
		_active = busy
		display.visible = busy
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if busy else SubViewport.UPDATE_DISABLED
	if busy:
		_sync_region()
	if _palette_dirty:
		_upload_palette()

## 把子视口对准当前可见世界区域，左上角吸附整数像素。
func _sync_region() -> void:
	var host: Viewport = get_viewport()
	if host == null:
		return
	var screen: Rect2 = host.get_visible_rect()
	var to_world: Transform2D = host.get_canvas_transform().affine_inverse()
	var world_rect: Rect2 = Rect2(to_world * screen.position, Vector2.ZERO)
	world_rect = world_rect.expand(to_world * (screen.position + Vector2(screen.size.x, 0.0)))
	world_rect = world_rect.expand(to_world * (screen.position + Vector2(0.0, screen.size.y)))
	world_rect = world_rect.expand(to_world * screen.end)
	var top_left: Vector2i = Vector2i(floori(world_rect.position.x) - MARGIN, floori(world_rect.position.y) - MARGIN)
	var wanted: Vector2i = Vector2i(ceili(world_rect.size.x) + MARGIN * 2, ceili(world_rect.size.y) + MARGIN * 2)
	wanted = wanted.clamp(Vector2i(16, 16), Vector2i(4096, 4096))
	if viewport.size != wanted:
		viewport.size = wanted
	origin = top_left
	viewport.canvas_transform = Transform2D(0.0, Vector2(-top_left))
	## 显示精灵在房间的局部坐标里放置，房间若有偏移也能对齐。
	display.global_position = Vector2(top_left)
	display.global_rotation = 0.0
	display.global_scale = Vector2.ONE
	_material.set_shader_parameter("origin", Vector2(top_left))

## 登记新颜色进锁定色板（去重，超过上限的颜色不再吸附）。
func register_palette(colors: PackedColorArray) -> void:
	for color: Color in colors:
		var opaque: Color = Color(color.r, color.g, color.b, 1.0)
		if _palette.size() >= MAX_PALETTE:
			return
		var known: bool = false
		for existing: Color in _palette:
			if existing.is_equal_approx(opaque):
				known = true
				break
		if not known:
			_palette.append(opaque)
			_palette_dirty = true
	if _palette_dirty and is_inside_tree():
		_upload_palette()

## 当前色板（测试与预览用）。
func palette() -> PackedColorArray:
	return _palette

## 把色板写成 N×1 纹理交给合成着色器。
func _upload_palette() -> void:
	_palette_dirty = false
	if _palette.is_empty():
		_material.set_shader_parameter("palette_size", 0)
		return
	var image: Image = Image.create(_palette.size(), 1, false, Image.FORMAT_RGBA8)
	for index: int in range(_palette.size()):
		image.set_pixel(index, 0, _palette[index])
	_material.set_shader_parameter("palette", ImageTexture.create_from_image(image))
	_material.set_shader_parameter("palette_size", _palette.size())

## 把纯视觉节点挂进低分辨率画布；位置使用世界坐标。
func adopt(node: Node2D, world_position: Vector2) -> void:
	canvas.add_child(node)
	node.global_position = world_position
	if not _active:
		_process(0.0)
