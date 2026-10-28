## ===== 第五层晶簇与敌我编队：真实窗口渲染验证逐成员Y排序 =====
extends "res://_tools/tests/support/test_harness.gd"

## 等待自动加载单例再创建实际编队。
func _initialize() -> void:
	_run.call_deferred()

## 生成纯色纹理以直接验证真实绘制像素的前后关系。
func _texture(color: Color, size_value: Vector2i) -> Texture2D:
	var image: Image = Image.create(size_value.x, size_value.y, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)

## 构造真正的敌方或友方编队，保持其父子层级和成员脚点。
func _formation(room: Node2D, team: String, base: Vector2, roster: Array) -> Node2D:
	var unit: Node2D = (load("res://scene/chapter4/chapter4_unit.gd") as Script).new() as Node2D
	unit.call("setup", "weak_squad_police4", team, 7)
	unit.call("set_authored_roster", roster)
	unit.position = base
	unit.process_mode = Node.PROCESS_MODE_DISABLED
	room.add_child(unit)
	return unit

## 将现有演员的显示替换为纯色矩形；人物节点和 AnimatedSprite2D 均走生产绘制层级。
func _paint(actor: Node2D, color: Color, foot: Vector2) -> void:
	actor.global_position = foot
	var sprite: AnimatedSprite2D = actor.get("animated_sprite") as AnimatedSprite2D
	var frames: SpriteFrames = SpriteFrames.new()
	frames.add_frame(&"default", _texture(color, Vector2i(20, 80)))
	sprite.sprite_frames = frames
	sprite.animation = &"default"
	sprite.centered = false
	sprite.offset = Vector2(-10, -80)
	sprite.position = Vector2.ZERO
	sprite.scale = Vector2.ONE
	sprite.modulate = Color.WHITE
	sprite.self_modulate = Color.WHITE
	sprite.material = null

## 等真实GPU绘制后读取像素；透明背景之外不依赖截图文件。
func _capture(viewport: SubViewport) -> Image:
	for index: int in range(3):
		_hide_layers(root)
		await process_frame
	_hide_layers(root)
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

## 读取点位并检查颜色，留出8位采样误差。
func _pixel(image: Image, point: Vector2i, expected: Color, label: String) -> void:
	var actual: Color = image.get_pixelv(point)
	check(absf(actual.r - expected.r) < 0.03 and absf(actual.g - expected.g) < 0.03 and absf(actual.b - expected.b) < 0.03, label + " got " + str(actual))

## 成员初始站在晶簇前后，再交换位置；两支编队的根节点保持原始出生坐标。
func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("This test requires window rendering, not --headless")
		quit(1)
		return
	root.get_node("GameState").call("reset_run")
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(220, 180)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	root.add_child(viewport)
	(root.get_node("GameState").get("campaign_dialogue_seen") as Dictionary)["chapter5_doctor_intro"] = true
	var room: Node2D = (load("res://scene/chapter5/chapter5_boss.tscn") as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	viewport.add_child(room)
	var props: Node2D = room.get_node("Props") as Node2D
	for child: Node in room.get_children():
		if child != props and child is CanvasItem:
			(child as CanvasItem).hide()
		if child is CanvasLayer:
			(child as CanvasLayer).hide()
	var camera: Camera2D = room.get_node_or_null("Player/Camera2D") as Camera2D
	if camera != null:
		camera.enabled = false
	for prop: Node in props.get_children():
		if prop is CanvasItem:
			(prop as CanvasItem).hide()
	var crystal: Sprite2D = (load("res://scene/chapter5/chapter5_prop.gd") as Script).new() as Sprite2D
	crystal.texture = _texture(Color.WHITE, Vector2i(160, 100))
	crystal.position = Vector2(110, 130)
	props.add_child(crystal)
	crystal.set_process(false)
	var hostiles: Node2D = _formation(room, "enemy", Vector2(0, 40), ["police_melee", "police_ranged"])
	var allies: Node2D = _formation(room, "support", Vector2(0, 160), ["support_soldier"])
	check(room.y_sort_enabled and props.y_sort_enabled and hostiles.y_sort_enabled and allies.y_sort_enabled, "room, props and both actual formations enable nested sorting")
	check((hostiles.get("members") as Array).size() == 2 and (allies.get("members") as Array).size() == 1, "actual actor factories created all requested bodies")
	if (hostiles.get("members") as Array).size() < 2 or (allies.get("members") as Array).is_empty():
		quit(1)
		return
	check(room.is_connected("child_entered_tree", Callable(room, "_enable_formation_y_sort")), "production room connects the actual formation sorting hook")
	_paint((hostiles.get("members") as Array)[0] as Node2D, Color.RED, Vector2(70, 140))
	_paint((hostiles.get("members") as Array)[1] as Node2D, Color.BLUE, Vector2(110, 100))
	_paint((allies.get("members") as Array)[0] as Node2D, Color.GREEN, Vector2(150, 100))
	## 同一布景先关闭编队排序，复现出生位置排序的错误，确保用例能辨认回归。
	hostiles.y_sort_enabled = false
	allies.y_sort_enabled = false
	var image: Image = await _capture(viewport)
	_pixel(image, Vector2i(70, 75), Color.WHITE, "without formation sorting the front enemy is incorrectly hidden")
	_pixel(image, Vector2i(150, 75), Color.GREEN, "without formation sorting the rear support incorrectly covers crystal")
	hostiles.y_sort_enabled = true
	allies.y_sort_enabled = true
	image = await _capture(viewport)
	_pixel(image, Vector2i(70, 75), Color.RED, "enemy in front is drawn over crystal despite formation spawn behind")
	_pixel(image, Vector2i(110, 75), Color.WHITE, "another member behind same crystal remains behind")
	_pixel(image, Vector2i(150, 75), Color.WHITE, "friendly behind crystal remains behind despite formation spawn in front")
	_paint((hostiles.get("members") as Array)[0] as Node2D, Color.RED, Vector2(70, 100))
	_paint((hostiles.get("members") as Array)[1] as Node2D, Color.BLUE, Vector2(110, 140))
	_paint((allies.get("members") as Array)[0] as Node2D, Color.GREEN, Vector2(150, 140))
	image = await _capture(viewport)
	_pixel(image, Vector2i(70, 75), Color.WHITE, "enemy moved behind is occluded")
	_pixel(image, Vector2i(110, 75), Color.BLUE, "enemy squadmate moved in front is visible")
	_pixel(image, Vector2i(150, 75), Color.GREEN, "friendly moved in front is visible")
	## 独立 Boss 场景挂在 Chapter5BossUnit 内，也必须按本体与护卫各自脚点排序。
	hostiles.hide()
	allies.hide()
	var boss_unit: Node2D = (load("res://scene/chapter5/chapter5_boss_unit.gd") as Script).new() as Node2D
	boss_unit.call("setup", "c5_boss_exusiai_group", "enemy", 31)
	boss_unit.call("set_authored_roster", ["enemy_exusiai", "rhodes_melee"])
	boss_unit.position = Vector2(0, 40)
	boss_unit.process_mode = Node.PROCESS_MODE_DISABLED
	room.add_child(boss_unit)
	check(boss_unit.y_sort_enabled, "Boss formation inherits fifth-floor sorting")
	var boss: Node2D = boss_unit.get("boss") as Node2D
	var boss_members: Array = boss_unit.get("members") as Array
	check(boss != null and boss_members.size() == 2, "actual Boss and escort are present")
	if boss != null and boss_members.size() == 2:
		_paint(boss, Color.RED, Vector2(70, 140))
		_paint(boss_members[1] as Node2D, Color.BLUE, Vector2(110, 100))
		image = await _capture(viewport)
		_pixel(image, Vector2i(70, 75), Color.RED, "Boss in front is visible")
		_pixel(image, Vector2i(110, 75), Color.WHITE, "Boss escort behind remains behind")
	boss_unit.hide()
	## 第四层保存场景使用原房间脚本，新增编队不应受到第五层钩子的影响。
	var floor4: Node2D = (load("res://scene/chapter4/chapter4_hard_1.tscn") as PackedScene).instantiate() as Node2D
	floor4.process_mode = Node.PROCESS_MODE_DISABLED
	floor4.hide()
	viewport.add_child(floor4)
	var fourth_unit: Node2D = _formation(floor4, "enemy", Vector2(0, 40), ["police_melee"])
	check(not fourth_unit.y_sort_enabled, "fourth-floor formation sorting remains unchanged")
	floor4.queue_free()
	await process_frame
	## 同一个房间被移出并重新加回时，连接仍唯一，之后新编队照常获得排序。
	viewport.remove_child(room)
	viewport.add_child(room)
	var hook_count: int = 0
	for entry: Dictionary in room.get_signal_connection_list("child_entered_tree"):
		var callback: Callable = entry["callable"] as Callable
		if callback.get_object() == room and callback.get_method() == "_enable_formation_y_sort":
			hook_count += 1
	check(hook_count == 1, "room reentry keeps exactly one sorting hook")
	var late: Node2D = _formation(room, "support", Vector2(0, 60), ["support_soldier"])
	check(late.y_sort_enabled, "later spawned formation is sorted after room reentry")
	viewport.queue_free()
	for index: int in range(4):
		await process_frame
	root.get_node("GameState").call("reset_run")
	_stop_audio(root)
	await create_timer(0.2, true, false, true).timeout
	print("CHAPTER5_CRYSTAL_SORT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 清理已播放的音频，防止退出时播放器保留流资源。
func _stop_audio(node: Node) -> void:
	if node is AudioStreamPlayer:
		(node as AudioStreamPlayer).stop()
		(node as AudioStreamPlayer).stream = null
	for child: Node in node.get_children():
		_stop_audio(child)

## 藏起真实房间加载的 HUD，让测试视口只比较世界对象。
func _hide_layers(node: Node) -> void:
	if node is CanvasLayer:
		(node as CanvasLayer).hide()
	for child: Node in node.get_children():
		_hide_layers(child)
