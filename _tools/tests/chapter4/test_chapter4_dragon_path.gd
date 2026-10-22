## ===== 龙剑气前缘发射、全图四向轨迹及真实GPU透明度 =====
extends "res://_tools/tests/support/test_harness.gd"
class Source:
	extends Node2D
	var facing: Vector2 = Vector2.RIGHT
	var current_hp: float = 260.0
	var is_dead: bool = false
class Room:
	extends Node2D
	var map_size: Vector2i = Vector2i(72, 50)
class AlphaProbe:
	extends "res://scene/chapter4/chapter4_boss_effect.gd"
	var white_frame: Texture2D = null
	## 用纯不透明纹理走完整生产合成路径，包含实际过弯叠加。
	func _sword_texture() -> Texture2D:
		return white_frame
## 等待自动加载完成再读生产脚本。
func _initialize() -> void:
	_run.call_deferred()
## 保留所有失败并以真实进程码反馈。
## 同一世界坐标中的前缘、四向、墙体与转角测试。
func _run() -> void:
	var room: Room = Room.new()
	root.add_child(room)
	var source: Source = Source.new()
	source.position = Vector2(100, 100)
	room.add_child(source)
	var effect: Node2D = load("res://scene/chapter4/chapter4_boss_effect.gd").new()
	room.add_child(effect)
	effect.call("setup", room, source, "dragon")
	effect.set_physics_process(false)
	check(effect.global_position.is_equal_approx(Vector2(283, 100)), "head starts165px past front18px")
	check((effect.call("_trail_point", 165.0) as Vector2).is_equal_approx(Vector2(118, 100)), "tail starts18px in front of Chen")
	check(not Rect2(432,208,288,384).has_point(effect.global_position), "outside central casts stay at their caster")
	for facing: Vector2 in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
		source.position = Vector2(400,400)
		source.facing = facing
		var launch: Node2D = load("res://scene/chapter4/chapter4_boss_effect.gd").new()
		room.add_child(launch)
		launch.call("setup",room,source,"dragon")
		launch.set_physics_process(false)
		check(launch.global_position.is_equal_approx(source.position + facing * 183.0),"front tip matches attack facing " + str(facing))
		check((launch.call("_trail_point",165.0) as Vector2).is_equal_approx(source.position + facing * 18.0),"front tail matches attack facing " + str(facing))
		launch.queue_free()
	source.position = Vector2(100,100)
	source.facing = Vector2.RIGHT
	check((effect.get("_roam_bounds") as Rect2).size.is_equal_approx(Vector2(1152,800)),"actual map_size determines roam bounds")
	var directions: Dictionary = {}
	var bends: bool = false
	for index: int in range(1200):
		var before: Vector2 = effect.global_position
		effect.call("_move_effect", 0.05)
		var moved: Vector2 = effect.global_position - before
		check(absf(moved.x) < 0.00001 or absf(moved.y) < 0.00001, "cardinal step" + str(index))
		check(moved.length() <= 5.0001, "bounded travel" + str(index))
		check(Rect2(0,0,1152,800).grow(-21).has_point(effect.global_position), "fullroom bounds" + str(index))
		if moved.length_squared() > 0.01:
			directions[moved.normalized().round()] = true
		var trail: Array = effect.get("_trail")
		if trail.size() >= 3:
			bends = bends or absf((trail[0]-trail[1]).cross(trail[1]-trail[2])) > 0.01
	check(directions.size() == 4, "all four headings traversed")
	check(bends, "body retains an actual corner while head has turned")
	effect.queue_free()
	await process_frame
	var wall: StaticBody2D = StaticBody2D.new()
	wall.position = Vector2(320, 150)
	wall.collision_layer = 1
	var wall_shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(8, 180)
	wall_shape.shape = rectangle
	wall.add_child(wall_shape)
	room.add_child(wall)
	await physics_frame
	await physics_frame
	var blocked: Node2D = load("res://scene/chapter4/chapter4_boss_effect.gd").new()
	room.add_child(blocked)
	blocked.call("setup",room,source,"dragon")
	blocked.set_physics_process(false)
	check(blocked.global_position.x <= 296.01, "initial front slash is shortened by actual wall")
	var turns: bool = false
	for index: int in range(40):
		var before: Vector2 = blocked.global_position
		blocked.call("_move_effect", 0.05)
		turns = turns or absf(blocked.global_position.y-before.y)>0.01
		check(bool(blocked.call("_path_clear",blocked.global_position,Vector2.RIGHT,0.0)), "head clearance never overlaps wall" + str(index))
	check(turns, "wall produces an orthogonal turn instead of freezing")
	if DisplayServer.get_name() != "headless":
		await _gpu()
	room.queue_free()
	await process_frame
	print("DRAGON_PATH_CHECKS ",checks," failures=",failures)
	quit(1 if failures else 0)
## 实际GPU量测生产透明度渐变，不保存图片。
func _gpu() -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(600,400)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var source: Source = Source.new()
	source.position = Vector2(70,140)
	viewport.add_child(source)
	var effect: Node2D = load("res://scene/chapter4/chapter4_boss_effect.gd").new()
	viewport.add_child(effect)
	effect.call("setup",viewport,source,"dragon")
	effect.set_physics_process(false)
	for index: int in range(40):
		effect.call("_move_effect",0.05)
	effect.set("age",2.0)
	effect.queue_redraw()
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	for frame: int in range(6):
		effect.set("age",float(frame)/12.0)
		effect.queue_redraw()
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var actual_image: Image = viewport.get_texture().get_image()
		var maximum_alpha: float = 0.0
		var visible_pixels: int = 0
		var edge_pixels: int = 0
		for y: int in range(actual_image.get_height()):
			for x: int in range(actual_image.get_width()):
				var alpha: float = actual_image.get_pixel(x,y).a
				maximum_alpha = maxf(maximum_alpha,alpha)
				if alpha > 0.01:
					visible_pixels += 1
					if absf(alpha-0.25) < 0.01:
						edge_pixels += 1
		check(visible_pixels > 100 and maximum_alpha <= 0.705,"actual atlas bend opacity capped70 frame"+str(frame)+" max="+str(maximum_alpha))
		check(maximum_alpha >= 0.68 and edge_pixels > 10,"actual atlas bright center70 and silhouette edge25 frame"+str(frame))
	effect.queue_free()
	await process_frame
	var probe: AlphaProbe = AlphaProbe.new()
	var image: Image = Image.create(2,2,false,Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	probe.white_frame = ImageTexture.create_from_image(image)
	viewport.add_child(probe)
	probe.setup(viewport,source,"dragon")
	probe.set_physics_process(false)
	probe.queue_redraw()
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var rendered: Image = viewport.get_texture().get_image()
	var center: Vector2 = probe.call("_spine_vertex",0.05,0.0,0.0)
	var edge: Vector2 = probe.call("_spine_vertex",0.05,0.95,0.0)
	center += probe.global_position
	edge += probe.global_position
	var center_alpha: float = rendered.get_pixelv(Vector2i(center)).a
	var edge_alpha: float = rendered.get_pixelv(Vector2i(edge)).a
	check(absf(center_alpha-0.7)<0.04,"GPU center opacity70percent " + str(center_alpha))
	check(absf(edge_alpha-0.25)<0.05,"GPU edge opacity25percent " + str(edge_alpha))
	viewport.queue_free()
	await process_frame
