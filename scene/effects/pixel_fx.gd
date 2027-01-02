## =============================================================================
## pixel_fx.gd — 战斗像素特效的统一入口（静态 API）
## =============================================================================
## 用法：
##   PixelFx.explosion(get_parent(), global_position, blast_radius)
##   PixelFx.originium_burst(get_parent(), hit_point, Vector2.LEFT)
##   PixelFx.shockwave(get_parent(), global_position, 48.0)
##   PixelFx.beam(get_parent(), from, to)            # 激光
##   PixelFx.spawn(get_parent(), my_preset, global_position, 24.0)  # 任意新预设
##
## 只要传入一个已在场景树里的节点作为上下文，特效就会按用途画进房间共用的
## PixelFxLayer（低分辨率 SubViewport），与角色像素对齐。新特效 = 新 .tres，
## 见 docs/assets.md。
## =============================================================================
extends RefCounted
class_name PixelFx

const EFFECT_SCRIPT: Script = preload("res://scene/effects/pixel_fx_effect.gd")
const PRESET_DIR: String = "res://resources/fx/pixel/"
const EXPLOSION_SMALL: PixelFxPreset = preload("res://resources/fx/pixel/explosion_small.tres")
const EXPLOSION_LARGE: PixelFxPreset = preload("res://resources/fx/pixel/explosion_large.tres")
const ORIGINIUM_BURST: PixelFxPreset = preload("res://resources/fx/pixel/originium_burst.tres")
const SHOCKWAVE: PixelFxPreset = preload("res://resources/fx/pixel/shockwave_ring.tres")
const LASER: PixelFxPreset = preload("res://resources/fx/pixel/laser_beam.tres")
const SWORD_QI: PixelFxPreset = preload("res://resources/fx/pixel/sword_qi.tres")
const BLAST_FRAMES: SpriteFrames = preload("res://resources/animation/fx/explosion_frames.tres")
## 旧卷火帧与逐帧爆口有少量不同色阶，与同屏大小爆炸一起登记，避免出场顺序改变颜色。
const BLAST_INK: Array[Color] = [
	Color("1c1b25"), Color("531130"), Color("ef5c0f"), Color("f8aa2a"), Color("ebb01d"),
	Color("fefdfe"), Color("ffffff"), Color("e95f10"), Color("dcdcdc"), Color("ffe680"),
	Color("a12a1e"), Color("4a4552")
]
const MAX_ACTIVE_EXPLOSIONS: int = 8 ## 同屏爆炸画面上限；伤害与预警由玩法节点独立维护。
const LARGE_EXPLOSION_RADIUS: float = 32.0 ## 半径达到此值改用大爆炸预设（带冲击波与烟柱）。

## 通用生成：size<=0 时使用预设设计尺寸；rotation 旋转整个特效（粒子方向随之旋转）；
## time_scale>1 放慢整段（让特效时长对齐玩法判定）；layer_variant 选特效层（见 PixelFxLayer.VARIANTS）。
static func spawn(context: Node, preset: PixelFxPreset, world_position: Vector2, size: float = -1.0, rotation: float = 0.0, time_scale: float = 1.0, layer_variant: StringName = &"") -> PixelFxEffect:
	if preset == null or context == null or not is_instance_valid(context) or not context.is_inside_tree():
		return null
	var scale_factor: float = (size / preset.base_radius) if size > 0.0 and preset.base_radius > 0.0 else 1.0
	var effect: PixelFxEffect = EFFECT_SCRIPT.new() as PixelFxEffect
	effect.name = "PixelFx_%s" % String(preset.id)
	effect.setup(preset, scale_factor)
	effect.rotation = rotation
	if not is_equal_approx(time_scale, 1.0):
		effect.set_time_scale(time_scale)
	_attach(context, effect, world_position.round(), layer_variant)
	_play_sound(context, preset)
	return effect

## 持续型特效：跟随 host 移动，host 每帧调用返回值的 drive(时钟, 收缩, 熄灭) 推进；host 释放即释放。
## 适合火柱、龙卷、持续光环这类生命周期由玩法节点掌控的效果。
static func attach(host: Node2D, preset: PixelFxPreset, size: float = -1.0, layer_variant: StringName = &"", offset: Vector2 = Vector2.ZERO) -> PixelFxEffect:
	if preset == null or host == null or not is_instance_valid(host) or not host.is_inside_tree():
		return null
	var scale_factor: float = (size / preset.base_radius) if size > 0.0 and preset.base_radius > 0.0 else 1.0
	var effect: PixelFxEffect = EFFECT_SCRIPT.new() as PixelFxEffect
	effect.name = "PixelFx_%s" % String(preset.id)
	effect.setup(preset, scale_factor)
	effect.follow(host, offset)
	_attach(host, effect, (host.global_position + offset).round(), layer_variant)
	effect.drive(0.0)
	host.tree_exiting.connect(effect.queue_free)
	return effect

## 爆炸：小半径用短促火球，大半径叠加冲击波环与上升烟团。
static func explosion(context: Node, world_position: Vector2, radius: float) -> PixelFxEffect:
	var preset: PixelFxPreset = EXPLOSION_LARGE if radius >= LARGE_EXPLOSION_RADIUS else EXPLOSION_SMALL
	if context != null and is_instance_valid(context) and context.is_inside_tree():
		if context.get_tree().get_nodes_in_group(&"pixel_fx_explosion").size() >= MAX_ACTIVE_EXPLOSIONS:
			_play_sound(context, preset)
			return null
	var effect: PixelFxEffect = spawn(context, preset, world_position, radius)
	if effect != null:
		effect.add_to_group(&"pixel_fx_explosion")
	return effect

## 播放通用爆炸序列。只把动画精灵挂进烟火画布，判定和音效仍由原调用方处理。
static func blast_sprite(context: Node, world_position: Vector2, magnification: float,
		frames: SpriteFrames = BLAST_FRAMES) -> AnimatedSprite2D:
	var flash: AnimatedSprite2D = AnimatedSprite2D.new()
	flash.sprite_frames = frames
	flash.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	flash.scale = Vector2.ONE * magnification
	flash.top_level = true
	var layer: PixelFxLayer = PixelFxLayer.for_context(context, &"blast")
	if layer != null:
		layer.register_palette(PackedColorArray(BLAST_INK))
		layer.adopt(flash, world_position)
	else:
		context.add_child(flash)
		flash.global_position = world_position
		flash.z_index = PixelFxLayer.HEAT_Z
		flash.self_modulate.a = PixelFxLayer.HEAT_OPACITY
	flash.animation_finished.connect(flash.queue_free)
	flash.play(&"explode")
	return flash

## 源石法术命中：结晶亮芯与碎晶，朝来袭反方向迸散。
static func originium_burst(context: Node, world_position: Vector2, incoming: Vector2 = Vector2.ZERO, size: float = -1.0) -> PixelFxEffect:
	var angle: float = 0.0
	if incoming.length_squared() > 0.0001:
		angle = (-incoming).angle() + PI * 0.5 ## 预设方向是 UP，转到来袭反方向。
	return spawn(context, ORIGINIUM_BURST, world_position, size, angle)

## 冲击波：逐帧冲击波与地面尘屑。
static func shockwave(context: Node, world_position: Vector2, radius: float) -> PixelFxEffect:
	return spawn(context, SHOCKWAVE, world_position, radius)

## 激光束：从 from 指向 to，长度即两点距离；width 为半宽（世界像素）。
static func beam(context: Node, from: Vector2, to: Vector2, width: float = -1.0, preset: PixelFxPreset = null) -> PixelFxEffect:
	var used: PixelFxPreset = preset if preset != null else LASER
	if context == null or not is_instance_valid(context) or not context.is_inside_tree() or used == null:
		return null
	var scale_factor: float = (width / used.base_radius) if width > 0.0 and used.base_radius > 0.0 else 1.0
	var effect: PixelFxEffect = EFFECT_SCRIPT.new() as PixelFxEffect
	effect.name = "PixelFx_%s" % String(used.id)
	effect.setup(used, scale_factor, from.distance_to(to))
	effect.rotation = (to - from).angle()
	_attach(context, effect, from.round())
	_play_sound(context, used)
	return effect

## 挂进房间特效层；拿不到层时（测试夹具等）退回直接挂在上下文旁边。
static func _attach(context: Node, effect: PixelFxEffect, world_position: Vector2, layer_variant: StringName = &"") -> void:
	## 显式指定的专属层优先。通用预设无论从快捷接口还是预览入口生成，都使用相同的材质。
	if layer_variant == &"":
		match effect.preset.id:
			&"explosion_small", &"explosion_large", &"shockwave_ring":
				layer_variant = &"blast"
			&"originium_burst", &"sword_qi":
				layer_variant = &"strike"
	var layer: PixelFxLayer = PixelFxLayer.for_context(context, layer_variant)
	if layer != null:
		layer.register_palette(effect.preset.palette_colors())
		layer.adopt(effect, world_position)
		return
	var parent: Node = context if context is CanvasItem else context.get_parent()
	parent.add_child(effect)
	effect.global_position = world_position
	effect.z_index = PixelFxLayer.FX_Z_INDEX

## 预设音效沿用 AudioManager 的限流与通道。
static func _play_sound(context: Node, preset: PixelFxPreset) -> void:
	if preset.sound == null:
		return
	var audio: Node = context.get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_sfx"):
		audio.call("play_sfx", preset.sound, preset.sound_db)

## 让任意纯视觉节点画进低分辨率层（例如跟随出手时钟的刀光）。
## 返回代理节点；没有层时返回 null，调用方继续在自身绘制。
static func proxy_for(owner: Node2D, palette: PackedColorArray = PackedColorArray(), layer_variant: StringName = &"") -> Node2D:
	var layer: PixelFxLayer = PixelFxLayer.for_context(owner, layer_variant)
	if layer == null:
		return null
	var proxy: Node2D = Node2D.new()
	proxy.name = "Proxy_%s" % owner.name
	proxy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	layer.register_palette(palette)
	layer.adopt(proxy, owner.global_position)
	owner.tree_exiting.connect(proxy.queue_free)
	return proxy

## 列出 resources/fx/pixel/ 下全部预设（预览与测试用）。
static func all_presets() -> Array[PixelFxPreset]:
	var found: Array[PixelFxPreset] = []
	var dir: DirAccess = DirAccess.open(PRESET_DIR)
	if dir == null:
		return found
	var names: PackedStringArray = dir.get_files()
	names.sort()
	for file_name: String in names:
		var clean: String = file_name.trim_suffix(".remap")
		if clean.ends_with(".tres"):
			var preset: PixelFxPreset = load(PRESET_DIR + clean) as PixelFxPreset
			if preset != null:
				found.append(preset)
	return found
