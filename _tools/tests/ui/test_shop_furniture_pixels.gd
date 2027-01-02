## ===== 商店家具像素化视觉专项：AtlasTexture 采样实测 + GPU 像素级验收 =====
## 覆盖五件事：
##   1. 材质契约：merchant / counter / bank / shelf 均挂 shop_furniture.gdshader；
##      运行时切 visual_kind 能正确挂上/摘掉；uniform 与 AtlasTexture 的 region 对得上。
##   2. 绘制几何：四种陈设按目标尺寸绘制，脚底锚点、柜台与存钱罐的碰撞、商店交互点保持原值。
##   3. AtlasTexture 实测：合成图谱（region 之外全是洋红）证明采样 0 漏色，并与 CPU
##      参考实现逐像素一致；顺带量出引擎内置 UV / TEXTURE_PIXEL_SIZE / 颜色空间口径，
##      以及 fix_alpha_border 在透明区留下的渗色（这正是采样要按 alpha 加权的原因）。
##   4. 像素化证据：真实家具只有 0/1 alpha、颜色全部落在色板内、同一世界像素格同色、
##      色板条目数在 24~32 之间、轮廓尺寸与锚点跟原图等比一致。
##
## 无窗口（--headless）时 GPU 段跳过并打印 SKIP，退出码仍为 0；真正的验收要带窗口跑：
##   godot --path . --script res://_tools/tests/ui/test_shop_furniture_pixels.gd
extends SceneTree

const MERCHANT_SCRIPT: String = "res://scene/ui/big_bob_merchant.gd"
const FURNITURE_SHADER: String = "res://scene/effects/shaders/shop_furniture.gdshader"
const SHOP_TEXTURE_DIR: String = "res://resources/texture/shop/"
const ROOM_SCENES: Array[String] = [
	"res://scene/chapter4/chapter4_shop_floor1.tscn",
	"res://scene/chapter4/chapter4_shop_floor2.tscn",
	"res://scene/chapter4/chapter4_shop_floor3.tscn",
	"res://scene/chapter4/chapter4_shop_floor4.tscn",
	"res://scene/battle/layer3/layer3_shop_1.tscn",
	"res://scene/chapter5/chapter5_shop_1.tscn",
	"res://scene/chapter5/chapter5_shop_2.tscn",
]
const PREVIEW_FONT: String = "res://resources/font/IPix.ttf"
const FURNITURE_KINDS: Array[String] = ["counter", "bank", "shelf", "merchant"]
const ALL_KINDS: Array[String] = ["merchant", "counter", "bank", "shelf"]
## 存钱罐半格，商人和其余家具整格。放大视口时按世界坐标验收，避免只取半格中的一角。
const EXPECTED_GRID: Dictionary = {"merchant": 1.0, "bank": 0.5, "counter": 1.0, "shelf": 1.0}
## 商人保留44×47并下移8像素，存钱罐保持原下沿。
const EXPECTED_RECTS: Dictionary = {
	"merchant": Rect2(-22, -39, 44, 47),
	"counter": Rect2(-58, -25, 116, 33),
	"bank": Rect2(-14, -24, 28, 26),
	"shelf": Rect2(-72, -37, 144, 37),
}
## 贴图文件名与 .tres 里登记的 region、原图页尺寸（家具贴图仅裁掉透明留白）。
const EXPECTED_ATLAS: Dictionary = {
	"merchant": {"file": "big_bob", "region": Rect2(0, 0, 1230, 1278), "page": Vector2(1230, 1278)},
	"counter": {"file": "shop_counter", "region": Rect2(36, 61, 2033, 621), "page": Vector2(2098, 750)},
	"bank": {"file": "piggy_bank", "region": Rect2(164, 73, 1104, 1030), "page": Vector2(1375, 1144)},
	"shelf": {"file": "shop_shelf", "region": Rect2(49, 109, 1886, 583), "page": Vector2(1983, 793)},
}
## 着色器必须暴露的 uniform（名字写错会静默失效，所以逐个点名核对）。
const EXPECTED_UNIFORMS: Array[String] = [
	"source_tex", "atlas_size", "region_uv", "draw_rect",
	"pixel_size", "sample_taps", "alpha_cutoff", "palette_size", "bank_coin", "armor",
]
const PALETTE_MIN: int = 24
const PALETTE_MAX: int = 32
## CPU 参考实现与 GPU 结果的允许差异（浮点精度只在纹素边界附近可能差 1 个纹素）。
const REFERENCE_MISMATCH_LIMIT: float = 0.01
## 轮廓回归容差（输出像素）：格心采样相邻一格就会让包围盒差 1~2 像素。
const BOUNDS_TOLERANCE: float = 3.0
## 颜色空间探针用的常量色，用于判定 2D 着色器是否做 sRGB↔线性转换。
const PROBE_COLOR: Vector3 = Vector3(0.5, 0.25, 0.75)

var _checks: int = 0
var _failures: int = 0
var _palette: PackedColorArray = PackedColorArray()
var _palette_hex: PackedStringArray = PackedStringArray()
var _shader_source: String = ""

## 等 autoload 就绪后再跑，避免 --script 入口在 autoload 之前碰到房间脚本。
func _initialize() -> void:
	_run.call_deferred()

## 记一条断言；失败时打印上下文，最后统一返回非零退出码。
func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		print("  FAIL: %s" % message)

## 从着色器源码里解析 PALETTE 常量数组，作为像素验收的唯一色板口径。
func _load_palette() -> void:
	var file: FileAccess = FileAccess.open(FURNITURE_SHADER, FileAccess.READ)
	if file == null:
		return
	_shader_source = file.get_as_text()
	file.close()
	var start: int = _shader_source.find("const vec3 PALETTE[")
	if start < 0:
		return
	var end: int = _shader_source.find(");", start)
	if end < 0:
		return
	var block: String = _shader_source.substr(start, end - start)
	var pattern: RegEx = RegEx.new()
	pattern.compile("vec3\\(\\s*([0-9.]+)\\s*,\\s*([0-9.]+)\\s*,\\s*([0-9.]+)\\s*\\)")
	for found: RegExMatch in pattern.search_all(block):
		var red: float = float(found.get_string(1))
		var green: float = float(found.get_string(2))
		var blue: float = float(found.get_string(3))
		_palette.append(Color(red, green, blue, 1.0))
		_palette_hex.append("#%02x%02x%02x" % [_byte(red), _byte(green), _byte(blue)])

## 0~1 浮点转 0~255 整数（GPU 回读与色板比较都用它，保证同一套取整规则）。
func _byte(value: float) -> int:
	return int(round(clampf(value, 0.0, 1.0) * 255.0))

## 把颜色打成 8bit 四元组，便于日志核对。
func _rgba(color: Color) -> String:
	return "(%d,%d,%d,%d)" % [_byte(color.r), _byte(color.g), _byte(color.b), _byte(color.a)]

## 8bit 量化下两个颜色是否完全相同。
func _same_bytes(left: Color, right: Color) -> bool:
	return _byte(left.r) == _byte(right.r) and _byte(left.g) == _byte(right.g) \
		and _byte(left.b) == _byte(right.b) and _byte(left.a) == _byte(right.a)

## 把纹素坐标夹到 region 内部半纹素（与着色器同一条边界规则）。
func _clamp_texel(point: Vector2, region: Rect2) -> Vector2:
	return Vector2(
		clampf(point.x, region.position.x + 0.5, region.position.x + region.size.x - 0.5),
		clampf(point.y, region.position.y + 0.5, region.position.y + region.size.y - 0.5))

## 与着色器一致的最近色吸附（sqrt-luma 权重，并列取靠前条目）。
func _palette_snap(rgb: Color) -> Color:
	var best: Color = rgb
	var best_distance: float = 1e9
	for entry: Color in _palette:
		var delta_r: float = (entry.r - rgb.r) * 0.547
		var delta_g: float = (entry.g - rgb.g) * 0.766
		var delta_b: float = (entry.b - rgb.b) * 0.338
		var distance: float = delta_r * delta_r + delta_g * delta_g + delta_b * delta_b
		if distance < best_distance:
			best_distance = distance
			best = entry
	return best

## 色板里是否存在与给定颜色完全相同的条目（按 8bit 取整比）。
func _in_palette(color: Color) -> bool:
	var key: String = "#%02x%02x%02x" % [_byte(color.r), _byte(color.g), _byte(color.b)]
	return _palette_hex.has(key)

## 读脚本常量（保持与生产脚本同一份参数，不在测试里复写数值）。
func _script_constant(name: String, fallback: float) -> float:
	var script_resource: Script = load(MERCHANT_SCRIPT) as Script
	if script_resource == null:
		return fallback
	var constants: Dictionary = (script_resource as GDScript).get_script_constant_map()
	if not constants.has(name):
		return fallback
	return float(constants[name])

## CPU 参考实现：与 shop_furniture.gdshader 的 fragment() 逐步对应。
func _reference_pixel(source: Image, region: Rect2, draw_rect: Rect2, node_position: Vector2,
		pixel: Vector2i, grid: float, taps: int, cutoff: float, kind: String) -> Color:
	var world: Vector2 = Vector2(float(pixel.x) + 0.5, float(pixel.y) + 0.5)
	var local: Vector2 = world - node_position
	var cell: Vector2 = (Vector2(floor(world.x / grid), floor(world.y / grid)) + Vector2(0.5, 0.5)) * grid
	var cell_local: Vector2 = local + (cell - world)
	var cell_texel: Vector2 = region.position + (cell_local - draw_rect.position) / draw_rect.size * region.size
	var footprint: Vector2 = grid * region.size / draw_rect.size
	var tap_step: Vector2 = footprint / float(taps)
	var total: int = taps * taps
	var center_texel: Vector2 = _clamp_texel(cell_texel, region)
	var center_sample: Color = source.get_pixel(int(floor(center_texel.x)), int(floor(center_texel.y)))
	var accum: Vector3 = Vector3.ZERO
	var alpha_sum: float = 0.0
	for index: int in range(total):
		var column: int = index % taps
		var row: int = int(floor(float(index) / float(taps)))
		var offset: Vector2 = Vector2(float(column), float(row)) + Vector2(0.5, 0.5) \
			- Vector2(float(taps) * 0.5, float(taps) * 0.5)
		var sample_texel: Vector2 = _clamp_texel(cell_texel + offset * tap_step, region)
		var sample: Color = source.get_pixel(int(floor(sample_texel.x)), int(floor(sample_texel.y)))
		accum += Vector3(sample.r, sample.g, sample.b) * sample.a
		alpha_sum += sample.a
	var divisor: float = maxf(alpha_sum, 0.0001)
	var rgb: Color = Color(accum.x / divisor, accum.y / divisor, accum.z / divisor, 1.0)
	if center_sample.a >= cutoff:
		var coverage: float = 0.65 if kind == "merchant" else (0.38 if kind == "bank" else 0.0)
		rgb = center_sample.lerp(rgb, coverage)
	if kind == "bank":
		var coin: Vector2 = center_texel - region.position - Vector2(375, 0)
		if coin.x > 0.0 and coin.x < 193.0 and coin.y < 115.0 + coin.x * 0.31 and rgb.g > 0.30:
			rgb = Color(rgb.g * 1.45, rgb.g * 1.12, rgb.g * 0.36)
	if alpha_sum / float(total) < cutoff:
		return Color(0.0, 0.0, 0.0, 0.0)
	return _palette_snap(rgb)

## 载入 AtlasTexture 对应的原图页像素（优先用导入后的数据，退回直接读 PNG）。
func _load_page_image(page: Texture2D, file_name: String) -> Image:
	var image: Image = null
	if page != null:
		image = page.get_image()
	if image == null or image.is_empty():
		image = Image.load_from_file(ProjectSettings.globalize_path(SHOP_TEXTURE_DIR + file_name + ".png"))
	if image != null and image.is_compressed():
		image.decompress()
	return image

## 建一个 1:1 的透明子视口：1 世界单位 = 1 渲染像素，读回即是世界像素。
func _make_viewport(size_value: Vector2i) -> SubViewport:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = size_value
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	root.add_child(viewport)
	return viewport

## 等绘制落地后读回子视口像素。
func _capture(viewport: SubViewport) -> Image:
	for index: int in range(3):
		await process_frame
	await RenderingServer.frame_post_draw
	var image: Image = viewport.get_texture().get_image()
	if image == null or image.is_empty():
		return Image.create(1, 1, false, Image.FORMAT_RGBA8)
	return image

## 等根视口绘制完成（实景截图用）。
## 用 big_bob_merchant.gd 真实挂出来的节点画一件陈设（走生产路径，不绕过脚本）。
func _spawn_prop(viewport: SubViewport, kind: String) -> Node2D:
	var prop: Node2D = Node2D.new()
	prop.set_script(load(MERCHANT_SCRIPT) as Script)
	prop.set("visual_kind", kind)
	var rect: Rect2 = EXPECTED_RECTS[kind]
	prop.position = -rect.position
	viewport.add_child(prop)
	return prop

## 分析一张家具渲染图：硬边 alpha、色板覆盖、可见范围与颜色数量。
func _analyse(image: Image, label: String) -> Dictionary:
	var distinct: Dictionary = {}
	var opaque: int = 0
	var semi: int = 0
	var outside_palette: int = 0
	var min_x: int = image.get_width()
	var min_y: int = image.get_height()
	var max_x: int = -1
	var max_y: int = -1
	for y: int in range(image.get_height()):
		for x: int in range(image.get_width()):
			var color: Color = image.get_pixel(x, y)
			var alpha: int = _byte(color.a)
			if alpha == 0:
				continue
			if alpha < 255:
				semi += 1
			opaque += 1
			if not _in_palette(color):
				outside_palette += 1
			var key: String = "#%02x%02x%02x" % [_byte(color.r), _byte(color.g), _byte(color.b)]
			distinct[key] = true
			min_x = mini(min_x, x)
			min_y = mini(min_y, y)
			max_x = maxi(max_x, x)
			max_y = maxi(max_y, y)
	_check(semi == 0, "%s 只允许硬边 alpha（0/1），实测半透明像素 %d 个" % [label, semi])
	_check(outside_palette == 0, "%s 颜色必须全部落在色板内，实测越界 %d 个" % [label, outside_palette])
	_check(opaque > 0, "%s 必须真的画出东西（不透明像素 %d）" % [label, opaque])
	return {
		"opaque": opaque, "distinct": distinct.size(),
		"bounds": Rect2i(Vector2i(min_x, min_y), Vector2i(max_x - min_x + 1, max_y - min_y + 1)),
	}

## 逐像素比对 GPU 结果与 CPU 参考实现，只比 area 覆盖的输出像素。
func _compare_reference(image: Image, source: Image, region: Rect2, draw_rect: Rect2,
		node_position: Vector2, grid: float, taps: int, cutoff: float, area: Rect2i, kind: String = "") -> int:
	var mismatches: int = 0
	for y: int in range(area.position.y, area.position.y + area.size.y):
		for x: int in range(area.position.x, area.position.x + area.size.x):
			if x < 0 or y < 0 or x >= image.get_width() or y >= image.get_height():
				continue
			var expected: Color = _reference_pixel(source, region, draw_rect, node_position,
				Vector2i(x, y), grid, taps, cutoff, kind)
			var actual: Color = image.get_pixel(x, y)
			if _byte(expected.a) != _byte(actual.a):
				mismatches += 1
				continue
			if _byte(expected.a) == 0:
				continue
			if _byte(expected.r) != _byte(actual.r) or _byte(expected.g) != _byte(actual.g) \
					or _byte(expected.b) != _byte(actual.b):
				mismatches += 1
	return mismatches

## 同一世界像素格内的像素必须完全同色（栅格证据）。
func _count_cell_splits(image: Image, grid: int) -> int:
	var splits: int = 0
	var cells: Dictionary = {}
	for y: int in range(image.get_height()):
		for x: int in range(image.get_width()):
			var key: String = "%d_%d" % [int(floor(float(x) / float(grid))), int(floor(float(y) / float(grid)))]
			var color: Color = image.get_pixel(x, y)
			var value: String = "%d_%d_%d_%d" % [_byte(color.r), _byte(color.g), _byte(color.b), _byte(color.a)]
			if cells.has(key):
				if str(cells[key]) != value:
					splits += 1
			else:
				cells[key] = value
	return splits

## 原图页里某 region 的不透明包围盒（region 局部纹素坐标，供等比换算用）。
func _opaque_bounds(page: Image, region: Rect2) -> Rect2i:
	var min_x: int = int(region.position.x) + int(region.size.x)
	var min_y: int = int(region.position.y) + int(region.size.y)
	var max_x: int = int(region.position.x) - 1
	var max_y: int = int(region.position.y) - 1
	for y: int in range(int(region.position.y), int(region.position.y + region.size.y)):
		for x: int in range(int(region.position.x), int(region.position.x + region.size.x)):
			if page.get_pixel(x, y).a >= 0.5:
				min_x = mini(min_x, x)
				min_y = mini(min_y, y)
				max_x = maxi(max_x, x)
				max_y = maxi(max_y, y)
	if max_x < min_x or max_y < min_y:
		return Rect2i(Vector2i.ZERO, Vector2i.ZERO)
	return Rect2i(Vector2i(min_x - int(region.position.x), min_y - int(region.position.y)),
		Vector2i(max_x - min_x + 1, max_y - min_y + 1))

## 第一段：脚本契约（不渲染）——材质挂载/摘除、uniform 数值、绘制矩形与色板口径。
func _static_checks() -> void:
	var script_resource: Script = load(MERCHANT_SCRIPT) as Script
	_check(script_resource != null, "能加载 big_bob_merchant.gd")
	_check(script_resource != null and script_resource.is_tool(),
		"big_bob_merchant.gd 是 @tool 脚本，编辑器里打开场景也会挂材质")
	var constants: Dictionary = (script_resource as GDScript).get_script_constant_map()
	var rects: Dictionary = constants.get("DRAW_RECTS", {})
	for kind: String in ALL_KINDS:
		_check(rects.has(kind), "DRAW_RECTS 登记了 %s" % kind)
		if rects.has(kind):
			_check(rects[kind] == EXPECTED_RECTS[kind],
				"%s 绘制矩形符合目标尺寸（期望 %s，实际 %s）" % [kind, EXPECTED_RECTS[kind], rects[kind]])
	_check(int(constants.get("PALETTE_SIZE", 0)) == _palette.size(),
		"脚本 PALETTE_SIZE(%d) 与着色器色板条目(%d)一致" % [int(constants.get("PALETTE_SIZE", 0)), _palette.size()])
	_check(_palette.size() >= PALETTE_MIN and _palette.size() <= PALETTE_MAX,
		"色板条目数 %d 必须在 %d~%d 之间" % [_palette.size(), PALETTE_MIN, PALETTE_MAX])
	_check(_shader_source.contains("filter_nearest"),
		"着色器采样器必须声明 filter_nearest（否则会被线性插值糊掉）")
	var shader: Shader = load(FURNITURE_SHADER) as Shader
	_check(shader != null, "能加载 shop_furniture.gdshader")
	var uniform_names: PackedStringArray = PackedStringArray()
	for entry: Dictionary in shader.get_shader_uniform_list():
		uniform_names.append(str(entry.get("name", "")))
	for wanted: String in EXPECTED_UNIFORMS:
		_check(uniform_names.has(wanted), "着色器暴露 uniform %s" % wanted)

	var holder: Node2D = Node2D.new()
	root.add_child(holder)
	for kind: String in ALL_KINDS:
		holder.set_script(script_resource)
		holder.set("visual_kind", kind)
		var material_value: ShaderMaterial = holder.material as ShaderMaterial
		_check(material_value != null, "%s 挂上了 ShaderMaterial" % kind)
		if material_value == null:
			continue
		_check(material_value.shader == shader, "%s 用的是 shop_furniture.gdshader" % kind)
		var atlas_entry: Dictionary = EXPECTED_ATLAS[kind]
		var texture: Texture2D = _source_texture(kind)
		if kind == "merchant":
			_check(texture != null and texture.get_size() == atlas_entry["page"], "商人完整原图尺寸保持不变")
		else:
			var cropped: AtlasTexture = load(SHOP_TEXTURE_DIR + str(atlas_entry["file"]) + ".tres") as AtlasTexture
			_check(cropped != null and cropped.region == atlas_entry["region"], "%s 的Atlas区域保持不变" % kind)
		var region_uv: Vector4 = material_value.get_shader_parameter("region_uv")
		var page_size: Vector2 = atlas_entry["page"]
		var region: Rect2 = atlas_entry["region"]
		_check(absf(region_uv.x - region.position.x / page_size.x) < 0.000001
			and absf(region_uv.y - region.position.y / page_size.y) < 0.000001
			and absf(region_uv.z - region.size.x / page_size.x) < 0.000001
			and absf(region_uv.w - region.size.y / page_size.y) < 0.000001,
			"%s 的 region_uv 与 .tres region 对应" % kind)
		var atlas_size: Vector2 = material_value.get_shader_parameter("atlas_size")
		_check(atlas_size == page_size, "%s 的 atlas_size 等于原图页尺寸" % kind)
		var draw_rect: Vector4 = material_value.get_shader_parameter("draw_rect")
		var expected_rect: Rect2 = EXPECTED_RECTS[kind]
		_check(draw_rect == Vector4(expected_rect.position.x, expected_rect.position.y,
			expected_rect.size.x, expected_rect.size.y), "%s 的 draw_rect uniform 等于绘制矩形" % kind)
		_check(float(material_value.get_shader_parameter("pixel_size")) == float(EXPECTED_GRID[kind]),
			"%s 的像素格应为 %s 世界单位" % [kind, EXPECTED_GRID[kind]])
		_check(bool(material_value.get_shader_parameter("armor")) == (kind == "merchant"),
			"%s 仅商人启用重甲取色" % kind)
		_check(bool(material_value.get_shader_parameter("bank_coin")) == (kind == "bank"),
			"%s 仅存钱罐启用硬币着色" % kind)
		_check(int(material_value.get_shader_parameter("sample_taps")) == int(constants.get("SAMPLE_TAPS", 0)),
			"%s 的 sample_taps 用脚本常量" % kind)
		_check(absf(float(material_value.get_shader_parameter("alpha_cutoff"))
			- float(constants.get("ALPHA_CUTOFF", 0.0))) < 0.000001, "%s 的 alpha_cutoff 用脚本常量" % kind)
		_check(material_value.get_shader_parameter("source_tex") == texture,
			"%s 的采样源是完整原图页" % kind)
	holder.set("visual_kind", "counter")
	_check(holder.material != null, "运行时切到 counter 挂上材质")
	holder.set("visual_kind", "merchant")
	_check(holder.material != null, "运行时切到 merchant 保持像素化材质")
	holder.set("visual_kind", "shelf")
	_check(holder.material != null, "运行时切到 shelf 挂上材质")
	holder.free()
	var ready_holder: Node2D = Node2D.new()
	ready_holder.set_script(script_resource)
	ready_holder.set("visual_kind", "shelf")
	ready_holder.material = null
	root.add_child(ready_holder)
	_check(ready_holder.material != null, "进入场景树时 _ready() 会重新挂材质（编辑器打开场景走的就是这条路径）")
	ready_holder.free()

## 第二段：七个商店场景的家具节点、碰撞与交互点回归。
func _scene_checks() -> void:
	var target_script: Script = load(MERCHANT_SCRIPT) as Script
	var furniture_shader: Shader = load(FURNITURE_SHADER) as Shader
	for path: String in ROOM_SCENES:
		var packed: PackedScene = load(path) as PackedScene
		_check(packed != null, "能加载 %s" % path.get_file())
		if packed == null:
			continue
		var room: Node = packed.instantiate()
		var furniture: Array[Node] = []
		for node: Node in room.find_children("*", "Node2D", true, false):
			if node.get_script() == target_script:
				furniture.append(node)
		_check(furniture.size() >= 3, "%s 至少包含三件家具" % path.get_file())
		var kinds: PackedStringArray = PackedStringArray()
		for node: Node in furniture:
			## 默认merchant属性不会触发setter；实例尚未入树，执行真实ready材质初始化。
			node.call("_ready")
			var kind: String = str(node.get("visual_kind"))
			kinds.append(kind)
			var material_value: ShaderMaterial = node.get("material") as ShaderMaterial
			_check(material_value != null and material_value.shader == furniture_shader,
				"%s 的 %s 挂了像素化材质" % [path.get_file(), kind])
		for wanted: String in FURNITURE_KINDS:
			_check(kinds.has(wanted), "%s 有 %s 陈设" % [path.get_file(), wanted])
		var counter_body: Node = room.find_child("Counter", true, false)
		_check(counter_body != null, "%s 有柜台碰撞体" % path.get_file())
		if counter_body != null:
			var shape_node: CollisionShape2D = counter_body.get_node_or_null("CollisionShape2D") as CollisionShape2D
			_check(shape_node != null and shape_node.shape is RectangleShape2D
				and (shape_node.shape as RectangleShape2D).size == Vector2(116, 14),
				"%s 柜台碰撞矩形保持 116x14" % path.get_file())
			_check(shape_node != null and shape_node.position == Vector2.ZERO,
				"%s 柜台碰撞体位置保持 (0,0)" % path.get_file())
			var counter_visual: Node = counter_body.get_node_or_null("Visual")
			_check(counter_visual != null and str(counter_visual.get("visual_kind")) == "counter",
				"%s 柜台视觉节点仍是 counter" % path.get_file())
			var merchant: Node2D = room.get_node("Merchant") as Node2D
			_check(merchant.get_index() < counter_body.get_index() and counter_visual.has_node("CounterLip"),
				"%s 柜台及后沿绘制在商人前方" % path.get_file())
		var bank_body: Node = room.find_child("PiggyBank", true, false)
		_check(bank_body != null, "%s 有存钱罐碰撞体" % path.get_file())
		if bank_body != null:
			var bank_shape: CollisionShape2D = bank_body.get_node_or_null("CollisionShape2D") as CollisionShape2D
			_check(bank_shape != null and bank_shape.shape is CircleShape2D
				and absf((bank_shape.shape as CircleShape2D).radius - 12.0) < 0.0001,
				"%s 存钱罐碰撞半径保持 12" % path.get_file())
			_check(bank_shape != null and bank_shape.position == Vector2(0, -6),
				"%s 存钱罐碰撞体位置保持 (0,-6)" % path.get_file())
		var center: int = 160 if path.get_file() in ["chapter4_shop_floor1.tscn", "chapter4_shop_floor2.tscn"] else 176
		var marker: Node = room.find_child("counter", true, false)
		var bank_marker: Node = room.find_child("bank", true, false)
		_check(marker is Marker2D and (marker as Marker2D).position == Vector2(center, 120),
			"%s 柜台交互点不动" % path.get_file())
		_check(bank_marker is Marker2D and (bank_marker as Marker2D).position == Vector2(center + 72, 136),
			"%s 存钱罐交互点不动" % path.get_file())
		room.free()

## 第三段：诊断探针——量出引擎内置 UV / TEXTURE_PIXEL_SIZE / 颜色空间 / 透明渗色口径。
func _probe_capabilities() -> void:
	var probe_shader: Shader = Shader.new()
	probe_shader.code = "shader_type canvas_item;\nvoid fragment() {\n\tCOLOR = vec4(UV, TEXTURE_PIXEL_SIZE.x * 1024.0, 1.0);\n}\n"
	var constant_shader: Shader = Shader.new()
	constant_shader.code = "shader_type canvas_item;\nvoid fragment() {\n\tCOLOR = vec4(%.3f, %.3f, %.3f, 1.0);\n}\n" % [PROBE_COLOR.x, PROBE_COLOR.y, PROBE_COLOR.z]
	var passthrough_shader: Shader = Shader.new()
	passthrough_shader.code = "shader_type canvas_item;\nvoid fragment() {\n\tCOLOR = texture(TEXTURE, UV);\n}\n"
	var viewport: SubViewport = _make_viewport(Vector2i(64, 24))
	var atlas: AtlasTexture = load(SHOP_TEXTURE_DIR + "shop_counter.tres") as AtlasTexture
	var region: Rect2 = EXPECTED_ATLAS["counter"]["region"]
	var page_size: Vector2 = EXPECTED_ATLAS["counter"]["page"]
	var probe: Sprite2D = Sprite2D.new()
	probe.texture = atlas
	probe.centered = false
	probe.position = Vector2(0, 0)
	probe.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var probe_material: ShaderMaterial = ShaderMaterial.new()
	probe_material.shader = probe_shader
	probe.material = probe_material
	viewport.add_child(probe)
	var constant: ColorRect = ColorRect.new()
	constant.color = Color(1, 1, 1, 1)
	constant.position = Vector2(0, 20)
	constant.size = Vector2(24, 2)
	var constant_material: ShaderMaterial = ShaderMaterial.new()
	constant_material.shader = constant_shader
	constant.material = constant_material
	viewport.add_child(constant)
	var passthrough: Sprite2D = Sprite2D.new()
	passthrough.texture = atlas
	passthrough.centered = false
	passthrough.position = Vector2(0, 22)
	passthrough.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var pass_material: ShaderMaterial = ShaderMaterial.new()
	pass_material.shader = passthrough_shader
	passthrough.material = pass_material
	viewport.add_child(passthrough)
	var image: Image = await _capture(viewport)
	var uv_pixel: Color = image.get_pixel(0, 0)
	var texel_hint: float = uv_pixel.b / 1024.0
	var constant_pixel: Color = image.get_pixel(4, 20)
	var pass_pixel: Color = image.get_pixel(4, 22)
	var imported: Image = _load_page_image(atlas.atlas, "shop_counter")
	var raw: Image = Image.load_from_file(ProjectSettings.globalize_path(SHOP_TEXTURE_DIR + "shop_counter.png"))
	print("  PROBE 内置 UV(左上角纹素中心) = %.6f | 按 region 归一化应为 %.6f | 按整页归一化应为 %.6f"
		% [uv_pixel.r, 0.5 / region.size.x, (region.position.x + 0.5) / page_size.x])
	print("  PROBE TEXTURE_PIXEL_SIZE = %.8f | 若为 1/region 应为 %.8f | 若为 1/page 应为 %.8f"
		% [texel_hint, 1.0 / region.size.x, 1.0 / page_size.x])
	print("  PROBE 常量色 (%.2f,%.2f,%.2f) 回读 = (%d,%d,%d)（身份映射应为 128/64/191）"
		% [PROBE_COLOR.x, PROBE_COLOR.y, PROBE_COLOR.z,
		_byte(constant_pixel.r), _byte(constant_pixel.g), _byte(constant_pixel.b)])
	print("  PROBE 直通 texture(TEXTURE,UV) 在 sprite 局部 (4.5,0.5) 回读 = (%d,%d,%d,%d)"
		% [_byte(pass_pixel.r), _byte(pass_pixel.g), _byte(pass_pixel.b), _byte(pass_pixel.a)])
	print("  PROBE 候选纹素：导入页(40,61)=%s 原PNG(40,61)=%s 导入页(4,0)=%s 原PNG(4,0)=%s"
		% [_rgba(imported.get_pixel(40, 61)), _rgba(raw.get_pixel(40, 61)),
		_rgba(imported.get_pixel(4, 0)), _rgba(raw.get_pixel(4, 0))])
	print("  PROBE fix_alpha_border 抽样：导入页(36,61)=%s 原PNG(36,61)=%s"
		% [_rgba(imported.get_pixel(36, 61)), _rgba(raw.get_pixel(36, 61))])
	_check(absf(texel_hint - 1.0 / region.size.x) < 0.00002 or absf(texel_hint - 1.0 / page_size.x) < 0.00002,
		"TEXTURE_PIXEL_SIZE 实测值对应 region 或整页之一")
	_check(uv_pixel.r < 0.5, "内置 UV 口径已实测记录（见上面的打印）")
	_check(_byte(constant_pixel.r) >= 126 and _byte(constant_pixel.r) <= 129 and _byte(constant_pixel.g) == 64,
		"2D 着色器颜色空间是身份映射（无色度转换），色板常量可以直接写 sRGB 字节值")
	viewport.queue_free()

## 测量三张原图页的透明区渗色情况（采样必须按 alpha 加权的依据）。
func _bleed_measurements() -> void:
	for kind: String in FURNITURE_KINDS:
		var atlas_entry: Dictionary = EXPECTED_ATLAS[kind]
		var texture: Texture2D = _source_texture(kind)
		var page: Image = _load_page_image(texture, str(atlas_entry["file"]))
		if page == null or page.is_empty():
			continue
		var colored_transparent: int = 0
		var transparent: int = 0
		for y: int in range(0, page.get_height(), 2):
			for x: int in range(0, page.get_width(), 2):
				var color: Color = page.get_pixel(x, y)
				if _byte(color.a) != 0:
					continue
				transparent += 1
				if _byte(color.r) + _byte(color.g) + _byte(color.b) > 24:
					colored_transparent += 1
		var ratio: float = float(colored_transparent) / float(maxi(transparent, 1))
		var raw: Image = Image.load_from_file(ProjectSettings.globalize_path(
			SHOP_TEXTURE_DIR + str(atlas_entry["file"]) + ".png"))
		var import_diff: int = 0
		var import_samples: int = 0
		if raw != null and not raw.is_empty() and raw.get_size() == page.get_size():
			for y: int in range(0, page.get_height(), 4):
				for x: int in range(0, page.get_width(), 4):
					import_samples += 1
					if not _same_bytes(page.get_pixel(x, y), raw.get_pixel(x, y)):
						import_diff += 1
		print("  PROBE 渗色 %s：全透明抽样 %d 个，其中 RGB 非黑 %d 个（%.1f%%）—— 采样必须按 alpha 加权"
			% [kind, transparent, colored_transparent, ratio * 100.0])
		print("  PROBE 导入差异 %s：导入页与原 PNG 抽样 %d 个像素，不同 %d 个（fix_alpha_border 的可见影响）"
			% [kind, import_samples, import_diff])
		_check(transparent > 0, "%s 存在全透明像素（region 里确实有留白）" % kind)

## 第四段：合成图谱——region 之外全洋红，证明像素化采样 0 漏色且映射方向正确。
func _synthetic_checks() -> void:
	var page: Image = Image.create(96, 96, false, Image.FORMAT_RGBA8)
	page.fill(Color(1.0, 0.0, 1.0, 1.0))
	var region: Rect2 = Rect2(32, 16, 32, 32)
	var quadrant: Array[Color] = [
		Color(0.239216, 0.270588, 0.125490, 1.0),
		Color(0.862745, 0.835294, 0.768627, 1.0),
		Color(0.784314, 0.270588, 0.227451, 1.0),
		Color(0.168627, 0.188235, 0.211765, 1.0),
	]
	for y: int in range(int(region.size.y)):
		for x: int in range(int(region.size.x)):
			var index: int = (1 if x >= 16 else 0) + (2 if y >= 16 else 0)
			page.set_pixel(int(region.position.x) + x, int(region.position.y) + y, quadrant[index])
	for hole_y: int in range(4):
		for hole_x: int in range(4):
			page.set_pixel(36 + hole_x, 20 + hole_y, Color(0, 0, 0, 0))
	var texture: ImageTexture = ImageTexture.create_from_image(page)
	var atlas: AtlasTexture = AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = region
	var draw_rect: Rect2 = Rect2(0, 0, 32, 32)
	var node_position: Vector2 = Vector2(16, 16)
	var area: Rect2i = Rect2i(Vector2i(16, 16), Vector2i(32, 32))
	var viewport: SubViewport = _make_viewport(Vector2i(64, 64))
	var sprite: Sprite2D = Sprite2D.new()
	sprite.texture = atlas
	sprite.centered = false
	sprite.position = node_position
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var material_value: ShaderMaterial = ShaderMaterial.new()
	material_value.shader = load(FURNITURE_SHADER) as Shader
	material_value.set_shader_parameter("source_tex", texture)
	material_value.set_shader_parameter("atlas_size", Vector2(96, 96))
	material_value.set_shader_parameter("region_uv", Vector4(32.0 / 96.0, 16.0 / 96.0, 32.0 / 96.0, 32.0 / 96.0))
	material_value.set_shader_parameter("draw_rect", Vector4(0, 0, 32, 32))
	material_value.set_shader_parameter("pixel_size", 1.0)
	material_value.set_shader_parameter("sample_taps", 4)
	material_value.set_shader_parameter("alpha_cutoff", 0.5)
	material_value.set_shader_parameter("palette_size", _palette.size())
	sprite.material = material_value
	viewport.add_child(sprite)
	var image: Image = await _capture(viewport)
	var magenta: int = 0
	for y: int in range(64):
		for x: int in range(64):
			var color: Color = image.get_pixel(x, y)
			if _byte(color.a) > 0 and _byte(color.r) > 200 and _byte(color.g) < 60 and _byte(color.b) > 200:
				magenta += 1
	_check(magenta == 0, "合成图谱：像素化采样漏出 region 之外的洋红 %d 像素（必须为 0）" % magenta)
	var mismatch: int = _compare_reference(image, page, region, draw_rect, node_position, 1.0, 4, 0.5, area)
	_check(mismatch == 0, "合成图谱 1:1 映射与 CPU 参考实现逐像素一致（不一致 %d）" % mismatch)
	var hole: Color = image.get_pixel(21, 21)
	_check(_byte(hole.a) == 0, "合成图谱透明孔保持全透明（实测 alpha=%d）" % _byte(hole.a))
	var olive: Color = image.get_pixel(18, 18)
	_check(_byte(olive.g) > _byte(olive.r) and _byte(olive.a) == 255,
		"合成图谱左上象限取向正确（橄榄色压在左上，实测 (%d,%d,%d,%d)）"
		% [_byte(olive.r), _byte(olive.g), _byte(olive.b), _byte(olive.a)])
	var medkit: Color = image.get_pixel(45, 18)
	_check(_byte(medkit.r) > 200 and _byte(medkit.g) > 200, "合成图谱右上象限是暖白医疗箱")
	var red: Color = image.get_pixel(18, 45)
	_check(_byte(red.r) > 180 and _byte(red.g) < 110, "合成图谱左下象限是医疗红")

	var coarse: ShaderMaterial = ShaderMaterial.new()
	coarse.shader = material_value.shader
	coarse.set_shader_parameter("source_tex", texture)
	coarse.set_shader_parameter("atlas_size", Vector2(96, 96))
	coarse.set_shader_parameter("region_uv", Vector4(32.0 / 96.0, 16.0 / 96.0, 32.0 / 96.0, 32.0 / 96.0))
	coarse.set_shader_parameter("draw_rect", Vector4(0, 0, 32, 32))
	coarse.set_shader_parameter("pixel_size", 4.0)
	coarse.set_shader_parameter("sample_taps", 4)
	coarse.set_shader_parameter("alpha_cutoff", 0.5)
	coarse.set_shader_parameter("palette_size", _palette.size())
	sprite.material = coarse
	var coarse_image: Image = await _capture(viewport)
	var splits: int = _count_cell_splits(coarse_image, 4)
	_check(splits == 0, "合成图谱 pixel_size=4 时同一世界像素格必须同色（分裂 %d 个像素）" % splits)
	var coarse_mismatch: int = _compare_reference(coarse_image, page, region, draw_rect,
		node_position, 4.0, 4, 0.5, area)
	_check(coarse_mismatch == 0, "合成图谱 pixel_size=4 也与 CPU 参考实现一致（不一致 %d）" % coarse_mismatch)
	viewport.queue_free()

## 第五段：真实家具——硬边 alpha、色板、栅格、轮廓等比、与 CPU 参考实现逐像素一致。
func _real_texture_checks() -> void:
	for kind: String in FURNITURE_KINDS:
		var atlas_entry: Dictionary = EXPECTED_ATLAS[kind]
		var region: Rect2 = atlas_entry["region"]
		var draw_rect: Rect2 = EXPECTED_RECTS[kind]
		var texture: Texture2D = _source_texture(kind)
		var page: Image = _load_page_image(texture, str(atlas_entry["file"]))
		_check(page != null and not page.is_empty(), "%s 能取到原图页像素" % kind)
		if page == null or page.is_empty():
			continue
		var grid: float = EXPECTED_GRID[kind]
		var zoom: float = 1.0 / grid
		var viewport: SubViewport = _make_viewport(Vector2i(draw_rect.size * zoom))
		viewport.canvas_transform = Transform2D.IDENTITY.scaled(Vector2.ONE * zoom)
		var prop: Node2D = _spawn_prop(viewport, kind)
		var image: Image = await _capture(viewport)
		var stats: Dictionary = _analyse(image, "真实家具 %s" % kind)
		if kind == "bank":
			var gold: int = 0
			for y: int in range(ceili(image.get_height() * 0.17)):
				for x: int in range(floori(image.get_width() * 0.33), ceili(image.get_width() * 0.52)):
					var coin: Color = image.get_pixel(x, y)
					if coin.a > 0.5 and coin.r > 0.80 and coin.b < 0.5:
						gold += 1
			_check(gold >= 12, "投币口有可辨认的暖金色币面，实测 %d 像素" % gold)
		var area: Rect2i = Rect2i(Vector2i.ZERO, viewport.size)
		var screen_rect: Rect2 = Rect2(draw_rect.position * zoom, draw_rect.size * zoom)
		var mismatch: int = _compare_reference(image, page, region, screen_rect, prop.position * zoom,
			grid * zoom, int(_script_constant("SAMPLE_TAPS", 4.0)),
			_script_constant("ALPHA_CUTOFF", 0.5), area, kind)
		var ratio: float = float(mismatch) / float(maxi(int(stats["opaque"]), 1))
		_check(ratio <= REFERENCE_MISMATCH_LIMIT,
			"%s 与 CPU 参考实现一致（不一致 %d/%d = %.4f，上限 %.2f）"
			% [kind, mismatch, int(stats["opaque"]), ratio, REFERENCE_MISMATCH_LIMIT])
		var source_bounds: Rect2i = _opaque_bounds(page, region)
		var scale: Vector2 = screen_rect.size / region.size
		var expected_size: Vector2 = Vector2(float(source_bounds.size.x), float(source_bounds.size.y)) * scale
		var expected_origin: Vector2 = Vector2(float(source_bounds.position.x), float(source_bounds.position.y)) * scale
		var bounds: Rect2i = stats["bounds"]
		_check(absf(float(bounds.size.x) - expected_size.x) <= BOUNDS_TOLERANCE
			and absf(float(bounds.size.y) - expected_size.y) <= BOUNDS_TOLERANCE,
			"%s 轮廓尺寸与原图等比一致（原图 %s × %.4f → 期望 %s，实测 %s）"
			% [kind, source_bounds.size, scale.x, expected_size, bounds.size])
		_check(absf(float(bounds.position.x) - expected_origin.x) <= BOUNDS_TOLERANCE
			and absf(float(bounds.position.y) - expected_origin.y) <= BOUNDS_TOLERANCE,
			"%s 轮廓锚点与原图等比一致（期望 %s，实测 %s）" % [kind, expected_origin, bounds.position])
		_check(int(stats["distinct"]) <= _palette.size(),
			"%s 颜色数 %d 不超过色板 %d" % [kind, int(stats["distinct"]), _palette.size()])
		prop.material.set_shader_parameter("pixel_size", 3.0)
		var coarse_image: Image = await _capture(viewport)
		var splits: int = _count_cell_splits(coarse_image, int(3.0 * zoom))
		_check(splits == 0, "%s pixel_size=3 时同一世界像素格同色（分裂 %d）" % [kind, splits])
		var coarse_stats: Dictionary = _analyse(coarse_image, "%s(pixel_size=3)" % kind)
		_check(int(coarse_stats["distinct"]) <= int(stats["distinct"]),
			"%s 栅格变粗后颜色数不增加（%d → %d）" % [kind, int(stats["distinct"]), int(coarse_stats["distinct"])])
		print("  MEASURE %s 不透明=%d 颜色数=%d(粗格 %d) 轮廓=%s(期望 %s) 参考不一致=%d"
			% [kind, int(stats["opaque"]), int(stats["distinct"]), int(coarse_stats["distinct"]),
			bounds.size, expected_size, mismatch])
		viewport.queue_free()

## 第六段：预览——每种家具四联图 + 商店实景 A/B，全部写到项目树之外。
## 单件家具四联图：原图 / 出厂像素化 / 更粗栅格 / 只做单点 alpha（本地 3 倍放大看像素）。
## 商店实景 A/B：真实房间 + 真实镜头，分别保留/摘掉像素化材质。
## 存一张预览图并打印路径。
## 主流程：静态契约 + 场景回归 + （有窗口时）GPU 实测。
func _run() -> void:
	_load_palette()
	print("SHOP_FURNITURE_PIXELS: palette=%d entries" % _palette.size())
	_static_checks()
	_scene_checks()
	if DisplayServer.get_name() == "headless":
		print("SHOP_FURNITURE_PIXELS_GPU_SKIPPED: 无窗口环境，GPU 段未跑（验收需带窗口执行）")
		print("SHOP_FURNITURE_PIXELS_PASS: checks=%d failures=%d gpu=skipped" % [_checks, _failures])
		quit(0 if _failures == 0 else 1)
		return
	await _probe_capabilities()
	_bleed_measurements()
	await _synthetic_checks()
	await _real_texture_checks()
	await _counter_occlusion()
	print("SHOP_FURNITURE_PIXELS_PASS: checks=%d failures=%d gpu=1" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

## 普通商人贴图和家具Atlas都返回真实原图页，保持同一采样验收流程。
func _source_texture(kind: String) -> Texture2D:
	var entry: Dictionary = EXPECTED_ATLAS[kind]
	var filename: String = SHOP_TEXTURE_DIR + str(entry["file"])
	if kind == "merchant":
		return load(filename + ".png") as Texture2D
	var cropped: AtlasTexture = load(filename + ".tres") as AtlasTexture
	return cropped.atlas

## 读取真实商店的三个画面，核对面罩未被遮挡，柜沿以下锯刃末端和双脚都在柜台后。
func _counter_occlusion() -> void:
	var room: Node = (load(ROOM_SCENES[0]) as PackedScene).instantiate()
	var merchant: Node2D = room.get_node("Merchant") as Node2D
	var counter: Node2D = room.get_node("Counter") as Node2D
	var viewport: SubViewport = _make_viewport(Vector2i(128, 80))
	var offset: Vector2 = Vector2(64, 58) - counter.position
	for prop: Node2D in [merchant, counter]:
		for child: Node in prop.get_children():
			child.owner = null
		prop.owner = null
		room.remove_child(prop)
		prop.position += offset
		viewport.add_child(prop)
	room.free()
	var together: Image = await _capture(viewport)
	merchant.hide()
	var desk: Image = await _capture(viewport)
	merchant.show()
	counter.hide()
	var bob: Image = await _capture(viewport)
	var covered: int = 0
	var exposed: int = 0
	var leaked: int = 0
	for y: int in range(together.get_height()):
		for x: int in range(together.get_width()):
			var body: Color = bob.get_pixel(x, y)
			if body.a < 0.5:
				continue
			if y < 31:
				if _same_bytes(together.get_pixel(x, y), body):
					exposed += 1
			elif desk.get_pixel(x, y).a > 0.5 and _same_bytes(together.get_pixel(x, y), desk.get_pixel(x, y)):
				covered += 1
			else:
				leaked += 1
	_check(exposed > 300, "商人头肩清晰可见")
	_check(covered > 180 and leaked == 0, "柜沿下完整遮挡商人下半身，遮挡 %d，漏出 %d" % [covered, leaked])
	viewport.queue_free()
