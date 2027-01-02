## =============================================================================
## test_pixel_fx.gd — 程序化像素特效层与预设回归
## =============================================================================
## 用法：godot --headless --path . --script res://_tools/tests/combat/test_pixel_fx.gd
## 覆盖：每房间各材质共用一层、整数像素对齐、预设选择与缩放、步进帧率、粒子延迟、
## 自动释放与空闲停刷、锁定色板去重/上限、刀光代理跟随与释放、术士命中只播一次。
## =============================================================================
extends "res://_tools/tests/support/test_harness.gd"

const SLASH: Script = preload("res://scene/chapter4/chapter4_slash_fx.gd")

## 延迟到场景树就绪。
func _initialize() -> void:
	call_deferred("_run")

## 用实心色块卡住同一像素，检查遮挡关系及叠加上限，避开随机粒子和角色动画。
func _swatch(parent: Node2D, at: Vector2, ink: Color) -> void:
	var patch: Polygon2D = Polygon2D.new()
	patch.polygon = PackedVector2Array([Vector2(-6, -6), Vector2(6, -6), Vector2(6, 6), Vector2(-6, 6)])
	patch.color = ink
	parent.add_child(patch)
	patch.position = at

## 实际窗口取样使用世界坐标，适配不同显示倍率。
func _pick(frame: Image, world: Vector2) -> Color:
	var screen: Vector2 = root.get_canvas_transform() * world
	return frame.get_pixelv(Vector2i(screen * Vector2(frame.get_size()) / root.get_visible_rect().size))

## 交错创建三个地面图层；验证角色、火芯、刀光与预警的真实顺序和重复爆炸的上限。
func _test_composition() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	var tiles: TileMapLayer = TileMapLayer.new()
	room.add_child(tiles)
	var actor: Node2D = Node2D.new()
	room.add_child(actor)
	actor.position = Vector2(230, 146)
	## 复现荒原房间较晚增加的背景瓦片。
	var late_decor: TileMapLayer = TileMapLayer.new()
	late_decor.z_index = -1
	room.add_child(late_decor)
	var fire: PixelFxLayer = PixelFxLayer.for_context(room, &"blast")
	var surface: PixelFxLayer = PixelFxLayer.for_context(room, &"surface")
	var fill: PixelFxLayer = PixelFxLayer.for_context(room, &"ground")
	var strike: PixelFxLayer = PixelFxLayer.for_context(room, &"strike")
	var danger: PixelFxLayer = PixelFxLayer.for_context(room, &"over")
	var heat: Sprite2D = fire.display.get_node("Heat") as Sprite2D
	check(tiles.get_index() < fill.get_index() and fill.get_index() < surface.get_index()
		and surface.get_index() < fire.get_index() and fire.get_index() < actor.get_index(), "ground passes stay between tiles and units in reverse creation order")
	check(heat.texture == fire.display.texture and heat.material != fire.display.material, "two fire materials use the same viewport")
	check(fire.z_index == 0 and heat.z_index > 0 and heat.z_index < strike.z_index
		and strike.z_index < 7 and strike.z_index < danger.z_index, "body, embers, blade, projectile and warning in depth order")
	check(PixelFxLayer.for_context(actor, &"blast") == fire and PixelFxLayer.for_context(actor) != fire, "dedicated effects keep a separate canvas")
	if DisplayServer.get_name() != "headless":
		for i: int in range(6):
			var at: Vector2 = actor.position + Vector2(i * 22, 0)
			_swatch(actor, actor.to_local(at), Color.BLUE)
			_swatch(surface.canvas, at, Color.RED)
			if i > 0:
				for n: int in range(8 if i == 3 else 1):
					_swatch(fire.canvas, at, Color("4a4552") if i == 1 else Color.WHITE)
			if i >= 4:
				_swatch(strike.canvas, at, Color.GREEN)
			if i == 5:
				_swatch(danger.canvas, at, Color.RED)
		for sorted_room: bool in [false, true]:
			room.y_sort_enabled = sorted_room
			await process_frame
			await process_frame
			await RenderingServer.frame_post_draw
			var frame: Image = root.get_texture().get_image()
			var floor_pixel: Color = _pick(frame, actor.position)
			var smoke: Color = _pick(frame, actor.position + Vector2(22, 0))
			var core: Color = _pick(frame, actor.position + Vector2(44, 0))
			var stack: Color = _pick(frame, actor.position + Vector2(66, 0))
			var blade: Color = _pick(frame, actor.position + Vector2(88, 0))
			var warning: Color = _pick(frame, actor.position + Vector2(110, 0))
			check(floor_pixel.b > 0.98 and floor_pixel.r < 0.02, "field passes under actor")
			check(smoke.b > 0.98 and smoke.r < 0.02, "smoke does not stain actor")
			check(core.r > 0.48 and core.r < 0.56 and core.b > 0.98, "brightest flame is translucent on actor: " + str(core))
			check(absf(core.r - stack.r) < 0.01, "eight blasts have the same peak opacity as one")
			check(blade.g > 0.9 and blade.b < 0.1, "contact passes in front of the flame")
			check(warning.r > 0.98 and warning.g < 0.02, "telegraph stays above contact")
	room.queue_free()
	await process_frame

## 统计特效层画布里的特效实例。
func effect_count(layer: PixelFxLayer) -> int:
	var count: int = 0
	for child: Node in layer.canvas.get_children():
		count += 1 if child is PixelFxEffect and not child.is_queued_for_deletion() else 0
	return count

## 实战半径下，把火、晶、尘浪和延迟烟分别按三种帧率播完。第一拍就要有主体。
func _test_exposures() -> void:
	var atlas: Image = StrikeArt.SHARED.get_image()
	for preset: PixelFxPreset in [PixelFx.EXPLOSION_SMALL, PixelFx.EXPLOSION_LARGE, PixelFx.ORIGINIUM_BURST, PixelFx.SHOCKWAVE]:
		for spec: PixelFxShape in preset.shapes:
			check(spec.mode != 3, "%s removes the radial flash" % preset.id)
			var first: Vector2 = StrikeArt.burst_cell(preset.id, spec, 0)
			var row: int = int(first.y)
			var count: int = StrikeArt.CEL_STARTS[row].size()
			for i: int in range(count):
				var region: Image = atlas.get_region(Rect2i(i * 80, row * 80, 80, 80))
				check(region.get_used_rect().size.x >= 12, "painted strip %d cel %d" % [row, i])
			for fps: int in [30, 60, 120]:
				var played: Array[int] = []
				for frame: int in range(ceili(spec.duration * fps)):
					var tick: int = floori(float(frame) * spec.frame_rate / fps)
					var col: int = int(StrikeArt.burst_cell(preset.id, spec, tick).x)
					if played.is_empty() or played.back() != col:
						played.append(col)
				check(played == range(count), "%s %d fps exposes each key in order" % [preset.id, fps])
	var crystal: PixelFxPreset = PixelFx.ORIGINIUM_BURST
	check(crystal.shapes.size() == 1 and crystal.shapes[0].mode == 1, "one crystalline impact without a dust ring")
	var shutter: PixelFxEffect = PixelFxEffect.new()
	shutter.setup(PixelFx.EXPLOSION_LARGE, 1.0)
	check(shutter.visible_shape_count() == 2, "powder and ground wake begin together")
	shutter.step(0.119)
	check(shutter.visible_shape_count() == 2, "after-smoke waits for its own clock")
	shutter.step(0.002)
	var soot: ShaderMaterial = (shutter.get_child(2) as CanvasItem).material as ShaderMaterial
	var main: ShaderMaterial = (shutter.get_child(1) as CanvasItem).material as ShaderMaterial
	check(shutter.visible_shape_count() == 3 and soot.get_shader_parameter("cell") == Vector2(0, StrikeArt.Burst.SOOT), "delayed plume opens at 120 ms")
	check(main.get_shader_parameter("cell") == Vector2(1, StrikeArt.Burst.LARGE), "delayed smoke is distinct from the foreground flame")
	shutter.free()

## 只改碎骨起爆和余烬，原本的卷火与其他使用者仍逐格读取同一张贴图。
func _test_grenade(room: Node2D) -> void:
	var old: SpriteFrames = preload("res://resources/animation/fx/explosion_frames.tres")
	var own: SpriteFrames = preload("res://resources/animation/fx/skull_grenade_frames.tres")
	var total: float = 0.0
	for i: int in range(own.get_frame_count(&"explode")):
		total += own.get_frame_duration(&"explode", i)
		if i in [2, 3, 4]:
			var src: AtlasTexture = old.get_frame_texture(&"explode", i) as AtlasTexture
			var dst: AtlasTexture = own.get_frame_texture(&"explode", i) as AtlasTexture
			check(src.atlas == dst.atlas and src.region == dst.region, "preserve original grenade curl %d" % i)
	check(is_equal_approx(total / own.get_animation_speed(&"explode"), 0.625), "grenade duration unchanged")
	var breach: Image = own.get_frame_texture(&"explode", 0).get_image()
	check(breach.get_used_rect().size.x >= 24 and breach.get_pixel(24, 24).a > 0.9, "first grenade pose is an open fissure at impact")
	for special: bool in [false, true]:
		var grenade: Node2D = (load("res://scene/effects/skull_grenade.gd") as Script).new() as Node2D
		if special:
			grenade.set_meta(&"w_basic_projectile", true)
		room.add_child(grenade)
		grenade.global_position = Vector2(117, 95)
		grenade.call("_spawn_flash")
		var parent: Node = room if special else PixelFxLayer.for_context(room, &"blast").canvas
		var light: AnimatedSprite2D = parent.get_child(-1) as AnimatedSprite2D
		check(light != null and light.sprite_frames == (old if special else own), "only Skull grenades use the new poses")
		check(light != null and light.global_position == grenade.global_position, "grenade explosion remains at impact")
		if light != null:
			light.free()
		grenade.free()

## 三档画质只减少散粒，起爆姿态与同屏上限一致。直接改内存值，不写玩家设置。
func _test_budget(room: Node2D) -> void:
	var settings: Node = root.get_node("GameSettings")
	var saved: int = int(settings.get("fx_quality"))
	var prior: int = 1000
	for quality: int in range(3):
		settings.set("fx_quality", quality)
		var sample: PixelFxEffect = PixelFxEffect.new()
		sample.setup(PixelFx.EXPLOSION_LARGE, 1.0)
		var first: ShaderMaterial = (sample.get_child(1) as CanvasItem).material as ShaderMaterial
		var sparks: CPUParticles2D = sample.get_child(sample.preset.shapes.size()) as CPUParticles2D
		check(first.get_shader_parameter("cell") == Vector2(0, StrikeArt.Burst.LARGE), "same first cel at quality %d" % quality)
		check(sparks.amount < prior and sparks.amount > 0, "only debris thins at quality %d" % quality)
		prior = sparks.amount
		sample.free()
	settings.set("fx_quality", saved)
	var stack: Array[PixelFxEffect] = []
	for i: int in range(8):
		stack.append(PixelFx.explosion(room, Vector2(207, 133), 32.0))
	check(not stack.has(null) and PixelFx.explosion(room, Vector2(207, 133), 32.0) == null, "eight overlapping explosions are drawn")
	for fx: PixelFxEffect in stack:
		if fx != null:
			fx.free()

## 全部回归。
func _run() -> void:
	## 固定帧率测试可跑得比混音器更快，不在画面回归里启动声音通道。
	var audio: Node = root.get_node("AudioManager")
	var pool: Array[AudioStreamPlayer] = audio.get("_sfx_pool")
	var silent: Array[AudioStreamPlayer] = []
	audio.set("_sfx_pool", silent)
	await _test_composition()
	var room: Node2D = Node2D.new()
	room.name = "Room"
	root.add_child(room)
	var camera: Camera2D = Camera2D.new()
	camera.zoom = Vector2.ONE * 2.25
	camera.position = Vector2(203.4, 117.7)
	room.add_child(camera)
	camera.make_current()
	var holder: Node2D = Node2D.new()
	room.add_child(holder)
	await process_frame

	_test_exposures()
	_test_grenade(room)

	## —— 每种材质共用一层，整数对齐 ——
	var layer: PixelFxLayer = PixelFxLayer.for_context(holder, &"blast")
	check(layer != null and layer.get_parent() == room, "layer created under the room")
	check(PixelFxLayer.for_context(camera, &"blast") == layer, "same room reuses one layer")
	var detached: Node = Node.new()
	check(PixelFxLayer.for_context(detached) == null, "detached context has no layer")
	detached.free()
	var effect: PixelFxEffect = PixelFx.explosion(holder, Vector2(200.6, 120.2), 16.0)
	await process_frame
	await process_frame
	check(effect != null and effect.get_parent() == layer.canvas, "explosion drawn inside low-res canvas")
	check(effect.global_position == Vector2(201.0, 120.0), "effect origin snapped to whole world pixel")
	check(layer.display.visible and layer.viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "active layer renders")
	check(layer.display.global_position == Vector2(layer.origin), "display sprite placed at integer origin")
	var visible: Rect2 = root.get_canvas_transform().affine_inverse() * root.get_visible_rect()
	var covered: Rect2 = Rect2(Vector2(layer.origin), Vector2(layer.viewport.size))
	check(covered.encloses(visible), "low-res viewport covers the whole camera view")
	check(absf(float(layer.viewport.size.x) - (visible.size.x + 2.0 * PixelFxLayer.MARGIN)) <= 2.0, "one texel per world pixel")
	check(layer.viewport.canvas_transform.origin == -Vector2(layer.origin), "viewport canvas maps world to texels")

	## —— 预设选择与缩放 ——
	check(effect.preset == PixelFx.EXPLOSION_SMALL and is_equal_approx(effect.size_scale, 1.0), "small radius uses small explosion")
	var big: PixelFxEffect = PixelFx.explosion(holder, Vector2(180.0, 100.0), 48.0)
	check(big.preset == PixelFx.EXPLOSION_LARGE and is_equal_approx(big.size_scale, 1.0), "large radius uses large explosion")
	var car: PixelFxEffect = PixelFx.explosion(holder, Vector2(160.0, 100.0), 22.0)
	check(is_equal_approx(car.size_scale, 22.0 / 16.0), "explosion scales to blast radius")
	var has_ring: bool = false
	for shape: PixelFxShape in big.preset.shapes:
		has_ring = has_ring or shape.mode == 2
	check(has_ring, "large explosion carries a shockwave ring")

	## —— 步进帧率与粒子延迟 ——
	var probe: PixelFxEffect = PixelFx.spawn(holder, PixelFx.EXPLOSION_SMALL, Vector2(150.0, 90.0))
	probe.set_process(false)
	probe.step(0.07)
	check(probe.fired_emitter_count() == 1, "delayed smoke emitter waits for its delay")
	var fireball_index: int = -1
	for index: int in range(probe.preset.shapes.size()):
		if probe.preset.shapes[index].mode == 0:
			fireball_index = index
	var fire_node: CanvasItem = probe.get_child(fireball_index) as CanvasItem
	var fire_mat: ShaderMaterial = fire_node.material as ShaderMaterial
	check(fire_mat.shader == PixelFxEffect.SHEET_SHADER and fire_mat.get_shader_parameter("sheet") == StrikeArt.SHARED, "common fireball samples its painted frames")
	var detail_a: float = float((fire_node.material as ShaderMaterial).get_shader_parameter("detail_progress"))
	var progress_a: float = float((fire_node.material as ShaderMaterial).get_shader_parameter("progress"))
	probe.step(0.005)
	var progress_b: float = float((fire_node.material as ShaderMaterial).get_shader_parameter("progress"))
	var detail_b: float = float((fire_node.material as ShaderMaterial).get_shader_parameter("detail_progress"))
	check(is_equal_approx(detail_a, detail_b), "pixel texture holds within one 15fps step")
	check(progress_b > progress_a, "shape and fade continue within the texture step")
	probe.step(0.07)
	var progress_c: float = float((fire_node.material as ShaderMaterial).get_shader_parameter("progress"))
	var detail_c: float = float((fire_node.material as ShaderMaterial).get_shader_parameter("detail_progress"))
	check(progress_c > progress_b and detail_c > detail_b, "shape and texture advance at the next step")
	probe.step(0.2)
	check(probe.fired_emitter_count() == 2, "smoke emitter fires after delay")

	## —— 自动释放与空闲停刷 ——
	for node: PixelFxEffect in [effect, big, car, probe]:
		node.set_process(false)
		node.step(node.lifetime + 0.01)
	await process_frame
	await process_frame
	check(effect_count(layer) == 0, "effects release after preset duration")
	check(not layer.display.visible and layer.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "idle layer stops rendering")
	check(not (layer.display.get_node("Heat") as Sprite2D).is_visible_in_tree(), "front flame sleeps with the main pass")

	_test_budget(room)

	## —— 锁定色板 ——
	var colors: PackedColorArray = layer.palette()
	var unique: bool = true
	for a: int in range(colors.size()):
		for b: int in range(a + 1, colors.size()):
			unique = unique and not colors[a].is_equal_approx(colors[b])
	check(unique, "palette entries are unique")
	check(colors.has(Color("#ef5c0f")) and colors.has(Color("#1c1b25")), "explosion palette matches original explosion art")
	var flood: PackedColorArray = PackedColorArray()
	for index: int in range(200):
		flood.append(Color(float(index) / 200.0, 0.3, 0.6))
	layer.register_palette(flood)
	check(layer.palette().size() == PixelFxLayer.MAX_PALETTE, "palette capped for the composite shader")

	## —— 全部预设可加载、时长有限 ——
	var presets: Array[PixelFxPreset] = PixelFx.all_presets()
	check(presets.size() >= 6, "preset folder lists all presets")
	for preset: PixelFxPreset in presets:
		check(preset.total_duration() > 0.05 and preset.total_duration() < 2.5, "finite duration: %s" % preset.id)
		check(not preset.palette_colors().is_empty(), "palette colors: %s" % preset.id)

	## —— 通用图集与专属预设隔离，不能只按形状编号覆盖整套技能 ——
	for preset: PixelFxPreset in presets:
		var sample: PixelFxEffect = PixelFxEffect.new()
		sample.setup(preset, 1.0)
		for index: int in range(preset.shapes.size()):
			var mat: ShaderMaterial = (sample.get_child(index) as CanvasItem).material as ShaderMaterial
			if String(preset.id).begins_with("centurion_") or preset == PixelFx.LASER:
				check(mat.shader == PixelFxEffect.SHAPE_SHADER, "retained preset %s layer %d" % [preset.id, index])
			else:
				check(mat.shader == PixelFxEffect.SHEET_SHADER, "no radial flash left on %s" % preset.id)
				var sheet: Texture2D = StrikeArt.BLADES if preset == PixelFx.SWORD_QI else StrikeArt.SHARED
				check(mat.get_shader_parameter("sheet") == sheet, "painted preset %s layer %d" % [preset.id, index])
		sample.free()

	## —— 刀光代理 ——
	var strike: PixelFxLayer = PixelFxLayer.for_context(holder, &"strike")
	var actor: Node2D = Node2D.new()
	room.add_child(actor)
	actor.position = Vector2(220.0, 130.0)
	var slash: Node2D = SLASH.spawn(actor, Vector2.LEFT, 48.0, SLASH.BLUE_WHITE, 0.3)
	var proxy: Node2D = slash.get("_proxy") as Node2D
	check(slash.get_parent() == room, "slash logic node stays in room")
	check(proxy != null and proxy.get_parent() == strike.canvas, "slash renders through the low-res layer")
	slash.global_position = Vector2(240.4, 150.6)
	slash.queue_redraw()
	await process_frame
	check(proxy.global_position == Vector2(240.0, 151.0), "proxy follows relocated slash on whole pixels")
	slash.queue_free()
	await process_frame
	await process_frame
	check(not is_instance_valid(proxy) or proxy.is_queued_for_deletion(), "proxy released with slash")

	## —— 术士法术命中只播一次，非法术不播 ——
	var projectile_script: Script = load("res://scene/chapter4/chapter4_projectile.gd") as Script
	var bullet: Area2D = projectile_script.new() as Area2D
	holder.add_child(bullet)
	bullet.set("damage_kind", &"spell")
	bullet.set("direction", Vector2.RIGHT)
	bullet.call("_show_impact", Vector2(100.0, 100.0))
	bullet.call("_show_impact", Vector2(100.0, 100.0))
	var bursts: int = 0
	for child: Node in strike.canvas.get_children():
		if child is PixelFxEffect and (child as PixelFxEffect).preset == PixelFx.ORIGINIUM_BURST:
			bursts += 1
	check(bursts == 1, "spell impact plays exactly once")
	var arrow: Area2D = projectile_script.new() as Area2D
	holder.add_child(arrow)
	arrow.set("damage_kind", &"projectile")
	arrow.call("_show_impact", Vector2(100.0, 100.0))
	var after: int = 0
	for child: Node in strike.canvas.get_children():
		after += 1 if child is PixelFxEffect else 0
	check(after == 1, "non-spell projectiles keep their original impact")
	var burst: PixelFxEffect = null
	for child: Node in strike.canvas.get_children():
		if child is PixelFxEffect:
			burst = child as PixelFxEffect
	check(burst != null and is_zero_approx(angle_difference(burst.rotation, Vector2.LEFT.angle() + PI * 0.5)), "shards spray against incoming direction")

	## —— 百夫长台波：着色器环由危险体进度驱动，与判定半径逐帧一致 ——
	var wave_host: Node2D = Node2D.new()
	room.add_child(wave_host)
	wave_host.global_position = Vector2(200.0, 120.0)
	var wave_preset: PixelFxPreset = load("res://resources/fx/pixel/centurion_wave.tres") as PixelFxPreset
	var ring: PixelFxEffect = PixelFx.attach(wave_host, wave_preset, 96.0)
	var wave_mat: ShaderMaterial = (ring.get_child(0) as CanvasItem).material as ShaderMaterial
	check(ring.get_parent() == PixelFxLayer.for_context(room).canvas, "dedicated boss wave stays on its original layer")
	check(wave_mat.shader == PixelFxEffect.SHAPE_SHADER, "boss wave keeps the original hazard shader")
	var synced: bool = ring != null
	for step_index: int in range(0, 11):
		var t: float = float(step_index) / 10.0
		ring.drive_progress(t)
		var ring_material: ShaderMaterial = (ring.get_child(0) as CanvasItem).material as ShaderMaterial
		var shown: float = float(ring_material.get_shader_parameter("progress")) * float(ring_material.get_shader_parameter("radius"))
		synced = synced and absf(shown - 96.0 * t) < 0.01
	check(synced, "wave ring radius equals hazard damage radius at every progress")
	check(ring.fired_emitter_count() == 1 and not (ring.get_child(0) as CanvasItem).visible, "wave sparks fire once; ring hides at completion")
	wave_host.queue_free()
	await process_frame
	check(not is_instance_valid(ring) or ring.is_queued_for_deletion(), "wave ring released with its hazard")

	room.queue_free()
	await process_frame
	audio.set("_sfx_pool", pool)
	print("PIXEL_FX_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
