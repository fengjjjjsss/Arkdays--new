## =============================================================================
## test_pixel_fx.gd — 程序化像素特效层与预设回归
## =============================================================================
## 用法：godot --headless --path . --script res://_tools/tests/combat/test_pixel_fx.gd
## 覆盖：每房间唯一特效层、整数像素对齐、预设选择与缩放、步进帧率、粒子延迟、
## 自动释放与空闲停刷、锁定色板去重/上限、刀光代理跟随与释放、术士命中只播一次。
## =============================================================================
extends "res://_tools/tests/support/test_harness.gd"

const SLASH: Script = preload("res://scene/chapter4/chapter4_slash_fx.gd")

## 延迟到场景树就绪。
func _initialize() -> void:
	call_deferred("_run")

## 单项断言。
## 统计特效层画布里的特效实例。
func effect_count(layer: PixelFxLayer) -> int:
	var count: int = 0
	for child: Node in layer.canvas.get_children():
		count += 1 if child is PixelFxEffect and not child.is_queued_for_deletion() else 0
	return count

## 全部回归。
func _run() -> void:
	## 固定帧率测试可跑得比混音器更快，不在画面回归里启动声音通道。
	var audio: Node = root.get_node("AudioManager")
	var pool: Array[AudioStreamPlayer] = audio.get("_sfx_pool")
	var silent: Array[AudioStreamPlayer] = []
	audio.set("_sfx_pool", silent)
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

	## —— 层：每房间唯一、整数对齐 ——
	var layer: PixelFxLayer = PixelFxLayer.for_context(holder)
	check(layer != null and layer.get_parent() == room, "layer created under the room")
	check(PixelFxLayer.for_context(camera) == layer, "same room reuses one layer")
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
			elif preset.shapes[index].mode != 3:
				var sheet: Texture2D = StrikeArt.BLADES if preset == PixelFx.SWORD_QI else StrikeArt.SHARED
				check(mat.get_shader_parameter("sheet") == sheet, "painted preset %s layer %d" % [preset.id, index])
		sample.free()

	## —— 刀光代理 ——
	var actor: Node2D = Node2D.new()
	room.add_child(actor)
	actor.position = Vector2(220.0, 130.0)
	var slash: Node2D = SLASH.spawn(actor, Vector2.LEFT, 48.0, SLASH.BLUE_WHITE, 0.3)
	var proxy: Node2D = slash.get("_proxy") as Node2D
	check(slash.get_parent() == room, "slash logic node stays in room")
	check(proxy != null and proxy.get_parent() == layer.canvas, "slash renders through the low-res layer")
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
	for child: Node in layer.canvas.get_children():
		if child is PixelFxEffect and (child as PixelFxEffect).preset == PixelFx.ORIGINIUM_BURST:
			bursts += 1
	check(bursts == 1, "spell impact plays exactly once")
	var arrow: Area2D = projectile_script.new() as Area2D
	holder.add_child(arrow)
	arrow.set("damage_kind", &"projectile")
	arrow.call("_show_impact", Vector2(100.0, 100.0))
	var after: int = 0
	for child: Node in layer.canvas.get_children():
		after += 1 if child is PixelFxEffect else 0
	check(after == 1, "non-spell projectiles keep their original impact")
	var burst: PixelFxEffect = null
	for child: Node in layer.canvas.get_children():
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
