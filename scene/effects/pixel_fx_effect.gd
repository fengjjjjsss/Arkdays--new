## =============================================================================
## pixel_fx_effect.gd — 按 PixelFxPreset 组装的一次性特效实例
## =============================================================================
## 形状层按预设选择逐帧图集或专属热度场，每层一份材质。
## 粒子层 → 一次性 CPUParticles2D（整数像素贴图、恒定色阶、步进 fixed_fps）
## 所有层都按自己的 delay 启动，到 preset.total_duration() 后整体释放。
## 本节点只负责画面，不做任何伤害或物理查询。
## =============================================================================
extends Node2D
class_name PixelFxEffect

const SHAPE_SHADER: Shader = preload("res://scene/effects/shaders/pixel_fx_shape.gdshader")

const SHEET_SHADER: Shader = preload("res://scene/effects/shaders/pixel_fx_sheet.gdshader")
## 只在通用预设中替换对应层，角色专属预设即使使用相同模式也不改动。
const SHEET_MODES: Dictionary = {
	&"explosion_small": [0], &"explosion_large": [0, 2], &"originium_burst": [1],
	&"shockwave_ring": [2], &"sword_qi": [5]
}

## 单个形状层的绘制面，范围含烟焰抬升和震波外缘。
class ShapeCanvas:
	extends Node2D
	var rect: Rect2 = Rect2() ## 局部坐标下的绘制范围（含 2px 余量）。
	## 只提交一块矩形，颜色完全由着色器决定。
	func _draw() -> void:
		draw_rect(rect, Color.WHITE)

var preset: PixelFxPreset = null ## 数值来源，实例之间共享、不修改。
var size_scale: float = 1.0 ## 生成尺寸 / 设计尺寸。
var beam_length: float = 0.0 ## beam 模式的长度（世界像素）。
var age: float = 0.0 ## 本特效时钟，随房间暂停。
var lifetime: float = 0.0 ## 到时自动释放。
var _shape_nodes: Array[ShapeCanvas] = []
var _shape_specs: Array[PixelFxShape] = []
var _emitter_nodes: Array[CPUParticles2D] = []
var _emitter_specs: Array[PixelFxEmitter] = []
var _seed: float = 0.0
var time_scale: float = 1.0 ## >1 放慢整段特效（让一次性特效的时长对齐玩法判定时长）。
var persistent: bool = false ## 持续型：不自动到时释放，由 drive() 推进并跟随宿主。
var _follow: WeakRef = null ## 持续型的宿主；宿主释放后特效随之释放。
var _offset: Vector2 = Vector2.ZERO ## 相对宿主的偏移。
static var _sprite_cache: Dictionary = {} ## 粒子贴图只生成一次。

## 依预设组装全部层；scale 为整体尺寸倍率，seed 让同屏多个特效各不相同。
func setup(effect_preset: PixelFxPreset, scale_factor: float, beam_px: float = 0.0, seed_value: float = -1.0) -> void:
	preset = effect_preset
	size_scale = maxf(scale_factor, 0.05)
	beam_length = beam_px
	_seed = seed_value if seed_value >= 0.0 else randf() * 97.0
	lifetime = preset.total_duration() + 0.05
	add_to_group(&"pixel_fx")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for spec: PixelFxShape in preset.shapes:
		if spec != null and spec.ramp != null:
			_build_shape(spec)
	for spec: PixelFxEmitter in preset.emitters:
		if spec != null and spec.ramp != null:
			_build_emitter(spec)
	_apply(0.0)

## 形状层：矩形大小覆盖最大半径（ring 需要再加环宽，beam 用长度）。
func _build_shape(spec: PixelFxShape) -> void:
	var node: ShapeCanvas = ShapeCanvas.new()
	var radius: float = spec.radius * size_scale
	if spec.mode == 4:
		var half: float = ceilf(radius) + 2.0
		node.rect = Rect2(-2.0, -half, ceilf(beam_length) + 4.0, half * 2.0)
	else:
		if spec.mode in [6, 7]:
			var column_half: float = ceilf(radius) + 6.0
			var column_height: float = ceilf(spec.height * size_scale) + 10.0
			node.rect = Rect2(-column_half, -column_height, column_half * 2.0, column_height + ceilf(radius * 0.6) + 2.0)
		var ring_extra: float = spec.ring_width * size_scale if spec.mode in [2, 5] else 0.0
		if spec.mode not in [6, 7]:
			var extent: float = ceilf(radius + ring_extra + 3.0)
			var lift: float = ceilf(radius * spec.rise) if spec.mode == 0 else 0.0
			node.rect = Rect2(-extent, -extent - lift, extent * 2.0, extent * 2.0 + lift)
	var shape_material: ShaderMaterial = ShaderMaterial.new()
	if SHEET_MODES.has(preset.id) and spec.mode in SHEET_MODES[preset.id]:
		shape_material.shader = SHEET_SHADER
		shape_material.set_shader_parameter("sheet", StrikeArt.BLADES if spec.mode == 5 else StrikeArt.SHARED)
	else:
		shape_material.shader = SHAPE_SHADER
		shape_material.set_shader_parameter("length_px", beam_length)
		shape_material.set_shader_parameter("seed", _seed + float(_shape_nodes.size()) * 13.1)
		shape_material.set_shader_parameter("cool_power", spec.cool_power)
		shape_material.set_shader_parameter("height_px", spec.height * size_scale)
		shape_material.set_shader_parameter("ring_width", spec.ring_width * size_scale)
		shape_material.set_shader_parameter("spikes", spec.spikes)
		shape_material.set_shader_parameter("noise_speed", spec.noise_speed)
		shape_material.set_shader_parameter("noise_amount", spec.noise_amount)
		shape_material.set_shader_parameter("noise_scale", spec.noise_scale * sqrt(size_scale))
	var ramp_texture: GradientTexture1D = GradientTexture1D.new()
	ramp_texture.gradient = spec.ramp
	ramp_texture.width = 256
	shape_material.set_shader_parameter("ramp", ramp_texture)
	shape_material.set_shader_parameter("mode", spec.mode)
	shape_material.set_shader_parameter("radius", radius)
	shape_material.set_shader_parameter("grow", spec.grow)
	shape_material.set_shader_parameter("rise", spec.rise)
	shape_material.set_shader_parameter("arc_degrees", spec.arc_degrees)
	shape_material.set_shader_parameter("ring_power", spec.ring_power)
	node.material = shape_material
	node.z_index = spec.z_offset
	node.visible = false
	add_child(node)
	_shape_nodes.append(node)
	_shape_specs.append(spec)

## 设置页"特效质量"的粒子数量倍率；无设置 autoload（离线预览/测试）时按高画质。
func _quality_scale() -> float:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var settings: Node = tree.root.get_node_or_null("GameSettings") if tree != null else null
	return float(settings.call("fx_particle_scale")) if settings != null else 1.0

## 粒子层：一次性爆发，延迟到 delay 才开始发射。
func _build_emitter(spec: PixelFxEmitter) -> void:
	var particles: CPUParticles2D = CPUParticles2D.new()
	var limits: Vector2 = preset.amount_scale_limit
	particles.amount = maxi(1, roundi(float(spec.amount) * clampf(size_scale, limits.x, limits.y) * _quality_scale()))
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.emitting = false
	particles.lifetime = maxf(spec.lifetime, 0.02)
	particles.lifetime_randomness = spec.lifetime_random
	particles.local_coords = false
	particles.fixed_fps = roundi(spec.frame_rate) if spec.frame_rate > 0.0 else 0
	particles.fract_delta = spec.frame_rate <= 0.0
	particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = maxf(spec.emission_radius * size_scale, 0.01)
	particles.direction = spec.direction.normalized() if spec.direction.length_squared() > 0.0 else Vector2.UP
	particles.spread = spec.spread
	particles.initial_velocity_min = spec.speed_min * size_scale
	particles.initial_velocity_max = spec.speed_max * size_scale
	particles.gravity = spec.gravity * size_scale
	particles.damping_min = spec.damping * size_scale
	particles.damping_max = spec.damping * size_scale
	particles.scale_amount_min = spec.size_min
	particles.scale_amount_max = spec.size_max
	particles.color_ramp = spec.ramp
	particles.texture = _sprite_texture(spec.sprite)
	particles.particle_flag_align_y = spec.sprite == 2
	particles.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	particles.z_index = spec.z_offset
	add_child(particles)
	_emitter_nodes.append(particles)
	_emitter_specs.append(spec)

## 生成整数像素粒子贴图：1×1 方块、3×3 菱形、1×3 拖尾。
static func _sprite_texture(kind: int) -> Texture2D:
	if _sprite_cache.has(kind):
		return _sprite_cache[kind] as Texture2D
	var image: Image = null
	if kind == 1:
		image = Image.create(3, 3, false, Image.FORMAT_RGBA8)
		for cell: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(1, 2)]:
			image.set_pixelv(cell, Color.WHITE)
	elif kind == 2:
		image = Image.create(1, 3, false, Image.FORMAT_RGBA8)
		image.fill(Color.WHITE)
	else:
		image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
		image.fill(Color.WHITE)
	var texture: ImageTexture = ImageTexture.create_from_image(image)
	_sprite_cache[kind] = texture
	return texture

## 推进时钟、启动到时的粒子层、更新形状层进度；到时释放。
func _process(delta: float) -> void:
	step(delta)

## 与测试共用的确定性推进入口。
func step(delta: float) -> void:
	if persistent:
		if _follow != null and not is_instance_valid(_follow.get_ref()):
			queue_free()
		return
	age += maxf(delta, 0.0) / maxf(time_scale, 0.01)
	if age >= lifetime:
		queue_free()
		return
	_apply(age)

## 放慢/加快整段特效：形状层按缩放后的时钟推进，粒子寿命与速度同步换算。
func set_time_scale(value: float) -> void:
	time_scale = maxf(value, 0.01)
	for index: int in range(_emitter_nodes.size()):
		var particles: CPUParticles2D = _emitter_nodes[index]
		var spec: PixelFxEmitter = _emitter_specs[index]
		particles.lifetime = maxf(spec.lifetime * time_scale, 0.02)
		particles.initial_velocity_min = spec.speed_min * size_scale / time_scale
		particles.initial_velocity_max = spec.speed_max * size_scale / time_scale

## 持续型：跟随宿主节点，时钟与尺寸由宿主每帧经 drive() 给出。
func follow(host: Node2D, offset: Vector2 = Vector2.ZERO) -> void:
	persistent = true
	_follow = weakref(host)
	_offset = offset

## 宿主驱动：clock 为动画时钟（秒），shrink 同时缩放半径与柱高（收尾收缩用），fade 为 0~1 的熄灭进度。
func drive(clock: float, shrink: float = 1.0, fade: float = 0.0) -> void:
	var host: Node2D = _follow.get_ref() as Node2D if _follow != null else null
	if host != null:
		global_position = (host.global_position + _offset).round()
	for index: int in range(_shape_nodes.size()):
		var spec: PixelFxShape = _shape_specs[index]
		var shape_material: ShaderMaterial = _shape_nodes[index].material as ShaderMaterial
		var stepped: float = floorf(clock * spec.frame_rate) / spec.frame_rate if spec.frame_rate > 0.0 else clock
		shape_material.set_shader_parameter("clock", stepped)
		shape_material.set_shader_parameter("progress", clampf(fade, 0.0, 1.0))
		shape_material.set_shader_parameter("radius", spec.radius * size_scale * shrink)
		shape_material.set_shader_parameter("height_px", spec.height * size_scale * shrink)
		_shape_nodes[index].visible = shrink > 0.01

## 宿主按自身玩法进度（0~1）驱动一次性形状：形状层进度与判定严格同步，
## 不受特效自身时钟、攻速倍率或暂停差异影响；粒子层在首次驱动时发射。
## 适合“判定圈随时间扩张”的效果（百夫长台波），需配合 PixelFx.attach() 使用。
func drive_progress(progress: float) -> void:
	var host: Node2D = _follow.get_ref() as Node2D if _follow != null else null
	if host != null:
		global_position = (host.global_position + _offset).round()
	var t: float = clampf(progress, 0.0, 1.0)
	for index: int in range(_shape_nodes.size()):
		var spec: PixelFxShape = _shape_specs[index]
		var shape_material: ShaderMaterial = _shape_nodes[index].material as ShaderMaterial
		_sample_shape(shape_material, spec, t * spec.duration)
		shape_material.set_shader_parameter("radius", spec.radius * size_scale)
		_shape_nodes[index].visible = t < 1.0
	for particles: CPUParticles2D in _emitter_nodes:
		if not particles.has_meta(&"fired"):
			particles.set_meta(&"fired", true)
			particles.restart()
			particles.emitting = true

## 位移与明暗连续过渡，贴图帧和噪声按素材帧率更新。延迟层从自身起点计时。
func _sample_shape(mat: ShaderMaterial, spec: PixelFxShape, local: float) -> void:
	var duration: float = maxf(spec.duration, 0.001)
	var tick: int = floori(local * spec.frame_rate)
	var detail: float = tick / spec.frame_rate if spec.frame_rate > 0.0 else local
	mat.set_shader_parameter("progress", local / duration)
	mat.set_shader_parameter("detail_progress", detail / duration)
	if mat.shader == SHAPE_SHADER:
		mat.set_shader_parameter("clock", detail)
	elif spec.mode != 5:
		mat.set_shader_parameter("cell", StrikeArt.burst_cell(preset.id, spec, tick))

## 根据时钟刷新每层，粒子层到点开始发射。
func _apply(clock: float) -> void:
	for index: int in range(_shape_nodes.size()):
		var spec: PixelFxShape = _shape_specs[index]
		var node: ShapeCanvas = _shape_nodes[index]
		var local: float = clock - spec.delay
		if local < 0.0 or local >= spec.duration:
			node.visible = false
			continue
		_sample_shape(node.material as ShaderMaterial, spec, local)
		node.visible = true
	for index: int in range(_emitter_nodes.size()):
		var particles: CPUParticles2D = _emitter_nodes[index]
		if not particles.emitting and not particles.has_meta(&"fired") and clock >= _emitter_specs[index].delay:
			particles.set_meta(&"fired", true)
			particles.restart()
			particles.emitting = true

## 预设中最先可见的形状层数量，测试与预览用。
func visible_shape_count() -> int:
	var count: int = 0
	for node: ShapeCanvas in _shape_nodes:
		count += 1 if node.visible else 0
	return count

## 已开始发射的粒子层数量。
func fired_emitter_count() -> int:
	var count: int = 0
	for particles: CPUParticles2D in _emitter_nodes:
		count += 1 if particles.has_meta(&"fired") else 0
	return count
