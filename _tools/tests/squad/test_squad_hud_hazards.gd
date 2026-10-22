extends "res://_tools/tests/support/test_harness.gd"
## ===== 队伍HUD和共享爆炸真实节点回归 =====
## 延迟载入避免autoload尚未初始化。
func _initialize() -> void:
	call_deferred("_run")
## 输出明确失败与总检查数。
## 冻结AI后在无遮挡位置验证两人都受伤，倒地者不承伤。
func _run() -> void:
	await process_frame
	var room: Node = load("res://scene/squad_test.tscn").instantiate()
	root.add_child(room)
	current_scene = room
	await physics_frame
	room.set_physics_process(false)
	var members: Array = room.get("members")
	for ai: Node in room.get("_ais"):
		ai.set_physics_process(false)
	for member: Node in members:
		member.set_physics_process(false)
		member.set("global_position", Vector2(120, 104))
	## 旧的名字行已被"头像+储能格"取代：现在每行是主控三角/倒地红闪/储能格各一份。
	var markers: Array = room.get("_member_markers")
	var overlays: Array = room.get("_member_overlays")
	var cells: Array = room.get("_member_cells")
	var symbols: Array = room.get("_member_infinity")
	var hearts: Array = room.get("_member_hearts")
	_check(markers.size() == 2 and overlays.size() == 2 and cells.size() == 2 and symbols.size() == 2 and hearts.size() == 2,
			"双人各自有标记/红闪/储能格/无限符号与独立生命HUD")
	var panel: Control = room.get_node("SquadHUD").get_child(0) as Control
	_check(panel.size.x <= 250 and panel.size.y < 180, "HUD收缩为角落小面板（实际 %s）" % str(panel.size))
	room.call("_update_hud")
	_check(hearts[0].size() == 3 and hearts[1].size() == 4, "分别显示真实生命")
	_check((markers[0] as TextureRect).modulate.a > 0.5 or (markers[1] as TextureRect).modulate.a > 0.5, "主控行显示三角标记")
	_check((cells[0] as Array).size() == 3 and (cells[0] as Array)[0].custom_minimum_size.x >= 10.0, "每人预建3格且格子已加大")
	var shields: Array = room.get("_member_shields")
	members[0].set("shield_cells", 2)
	members[1].set("shield_cells", 1)
	room.call("_update_hud")
	_check(shields[0][0].visible and shields[0][1].visible and not shields[0][2].visible and shields[1][0].visible and not shields[1][1].visible, "盾图案逐角色显示实际盾数")
	members[0].set("shield_cells", 0)
	members[1].set("shield_cells", 0)
	var marker: Node2D = load("res://scene/effects/bomb_marker.gd").new() as Node2D
	marker.set("duration", 10.0)
	marker.position = Vector2(120, 104)
	room.add_child(marker)
	marker.set_process(false)
	marker.call("_explode")
	_check(int(members[0].get("current_hp")) == 1 and int(members[1].get("current_hp")) == 2, "庞贝爆炸命中覆盖范围内两名队员")
	for member: Node in members:
		member.call("reset_member")
		member.set_physics_process(false)
	var source: Node2D = load("res://resources/enemies/common/enemy_basic.tscn").instantiate() as Node2D
	source.position = Vector2(240, 104)
	room.add_child(source)
	source.set_physics_process(false)
	var telegraph: Node2D = load("res://scene/floor2/floor2_telegraph.gd").new() as Node2D
	telegraph.set("source", source)
	telegraph.position = Vector2(120, 104)
	room.add_child(telegraph)
	telegraph.set_physics_process(false)
	telegraph.call("_detonate")
	_check(int(members[0].get("current_hp")) == 1 and int(members[1].get("current_hp")) == 2, "重击爆炸对两名队员结算")
	room.call("_update_hud")
	_check(hearts[0][0].modulate == Color.WHITE and hearts[0][1].modulate.a < 1.0 and hearts[1][1].modulate == Color.WHITE and hearts[1][2].modulate.a < 1.0, "受伤后心图案同步")
	for member: Node in members:
		member.call("reset_member")
		member.set_physics_process(false)
	(members[0] as Node2D).position = Vector2(120, 104)
	(members[1] as Node2D).position = Vector2(144, 104)
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.position = Vector2(132, 104)
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(4, 24)
	shape.shape = rectangle
	wall.add_child(shape)
	room.add_child(wall)
	await physics_frame
	await physics_frame
	var covered: Node2D = load("res://scene/effects/bomb_marker.gd").new() as Node2D
	covered.set("duration", 10.0)
	covered.set("blast_radius", 40.0)
	covered.position = Vector2(120, 104)
	room.add_child(covered)
	covered.set_process(false)
	covered.call("_explode")
	_check(int(members[0].get("current_hp")) == 1 and int(members[1].get("current_hp")) == 4, "掩体墙正确遮挡庞贝爆炸")
	for member: Node in members:
		member.call("reset_member")
		member.set_physics_process(false)
	var covered_telegraph: Node2D = load("res://scene/floor2/floor2_telegraph.gd").new() as Node2D
	covered_telegraph.set("source", source)
	covered_telegraph.set("blast_radius", 40.0)
	covered_telegraph.position = Vector2(120, 104)
	room.add_child(covered_telegraph)
	covered_telegraph.set_physics_process(false)
	covered_telegraph.call("_detonate")
	_check(int(members[0].get("current_hp")) == 1 and int(members[1].get("current_hp")) == 4, "掩体墙正确遮挡重击爆炸")
	if failures == 0:
		print("SQUAD_HUD_HAZARDS_PASS: checks=%d" % checks)
	else:
		print("SQUAD_HUD_HAZARDS_FAIL: failures=%d" % failures)
	room.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
