## ===== 三人站位/连贯跟随与碎骨待机、左向握持：真实节点及物理帧 =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node = null
var _members: Array = []
var _skull: Node2D = null

## autoload完成后加载真实训练场。
func _initialize() -> void:
	call_deferred("_run")

## 失败必须返回非零，不只输出断言数量。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("SQUAD_FEEDBACK_FAIL: " + label)

## 先冻结输入做姿态/目标验证，再恢复真实AI和物理移动。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	_room = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate()
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_members = _room.get("members")
	_room.set_physics_process(false)
	for actor: Node in _members:
		actor.set_physics_process(false)
		if actor.get("role_id") == "skullshatterer":
			_skull = actor as Node2D
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)
	_test_visual()
	_test_slots()
	_test_follow_hysteresis()
	await _test_live_follow()
	_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	OS.delay_msec(250)
	await process_frame
	print("SQUAD_FEEDBACK_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)

## 核对锁脚呼吸、镜像握持和朝天炮的固定炮尾。
func _test_visual() -> void:
	var visual: Node2D = _skull.get("_skull_visual") as Node2D
	visual.set_process(false)
	_skull.set("velocity", Vector2.ZERO)
	_skull.set("_gun_pose_left", 0.0)
	_skull.call("_update_skull_pose")
	visual.set("_idle_motion_clock", 0.0)
	var sprite: AnimatedSprite2D = visual.get("body_sprite") as AnimatedSprite2D
	var frames: SpriteFrames = sprite.sprite_frames
	for direction: String in ["down", "up", "right", "left"]:
		var gait: StringName = StringName("move_" + direction)
		_check(frames.has_animation(StringName("idle_" + direction)) and frames.get_frame_count(gait) == 4, "各方向具备待机与四步相：" + direction)
	_check(frames.get_frame_count(&"down") == 4 and frames.get_frame_texture(&"down", 3) == frames.get_frame_texture(&"downed", 0), "四帧倒地停在最后一帧")
	_test_pose_layers(visual, sprite)
	_test_bayonet_posture(visual, sprite)
	visual.call("set_locomotion", &"down", false)
	visual.call("set_action", "idle", 0.0, Vector2.DOWN)
	var front_hand: Vector2 = visual.call("_launcher_hand")
	var front_cannon: Vector2 = visual.call("_launcher_origin")
	_check(front_cannon.x < front_hand.x and front_cannon.y < front_hand.y, "正面榴弹炮位于握点左上")
	_test_stock_pose(visual, front_cannon)
	var feet: Vector2 = visual.call("_body_origin")
	visual.call("_process", 0.25)
	var inhale: Vector2 = visual.call("_body_transform_scale")
	var raised_hand: Vector2 = visual.call("_launcher_hand")
	visual.call("_process", 0.5)
	var exhale: Vector2 = visual.call("_body_transform_scale")
	_check(inhale.is_equal_approx(Vector2(1.0, 1.015)) and exhale.is_equal_approx(Vector2(1.0, 0.985)), "碎骨呼吸锁脚、每秒一次且幅度为百分之一点五")
	var lowered_hand: Vector2 = visual.call("_launcher_hand")
	_check(raised_hand.y < lowered_hand.y and (visual.call("_body_origin") as Vector2).is_equal_approx(feet), "握点随呼吸移动且脚底固定")
	visual.call("set_locomotion", &"right", true)
	visual.call("_process", 0.1)
	_check(is_equal_approx(float(visual.get("breath_scale")), 1.0), "跑动切换恢复原身高")
	for direction: Vector2 in [Vector2.RIGHT, Vector2(1, -1).normalized(), Vector2(1, 1).normalized()]:
		visual.call("set_action", "shoot", 1.0, direction)
		var right: Vector2 = visual.call("_weapon_pixel_position", Vector2(4, 3), Vector2(-2, 5))
		var left_direction: Vector2 = Vector2(-direction.x, direction.y)
		visual.call("set_action", "shoot", 1.0, left_direction)
		var left: Vector2 = visual.call("_weapon_pixel_position", Vector2(-4, 3), Vector2(-2, 5))
		_check(left.is_equal_approx(Vector2(-right.x, right.y)), "左/左斜向握把正确水平镜像：" + str(left_direction))
	visual.call("set_locomotion", &"left", false)
	visual.call("set_action", "grenade_windup", 0.0, Vector2.LEFT)
	visual.call("_process", 0.1)
	var stock: Vector2 = visual.call("_launcher_pivot")
	var tail: Vector2 = visual.call("_launcher_point", stock)
	var initial_muzzle: Vector2 = visual.get("weapon_muzzle_point")
	visual.call("set_action", "grenade_windup", 0.5, Vector2.LEFT)
	_check(is_equal_approx(float(visual.get("weapon_angle")), -PI * 0.75), "左向炮从水平抬到竖直")
	visual.call("set_action", "grenade_fire", 0.0, Vector2.LEFT)
	var firing_tail: Vector2 = visual.call("_launcher_point", stock)
	var muzzle: Vector2 = visual.get("weapon_muzzle_point")
	_check(stock.x < 5.0 and tail.is_equal_approx(firing_tail) and muzzle.y < initial_muzzle.y, "发射以固定炮尾为轴抬高炮口")
	_check(is_equal_approx(float(visual.get("breath_scale")), 1.0) and is_equal_approx(float(visual.get("weapon_angle")), -PI * 0.5), "垂直发射期间暂停呼吸")
	visual.call("set_action", "idle", 0.0, Vector2.RIGHT)
	visual.call("set_locomotion", &"right", false)
	visual.set_process(true)

## 检查平持、独立瞄准、终局无炮以及挥刀过程，保证不重复绘制武器。
func _test_pose_layers(visual: Node2D, sprite: AnimatedSprite2D) -> void:
	var frames: SpriteFrames = sprite.sprite_frames
	for direction: StringName in [&"right", &"left", &"down"]:
		var suffix: String = "down" if direction == &"down" else "right"
		visual.call("set_locomotion", direction, true)
		for index: int in 4:
			sprite.frame = index
			visual.call("set_action", "idle", 0.0, Vector2.RIGHT)
			_check(visual.call("_body_frame") == frames.get_frame_texture(StringName("walk_" + suffix), index), "平持使用对应步相的带炮图")
			visual.call("set_action", "shoot", 0.3, Vector2.RIGHT)
			_check(visual.call("_body_frame") == frames.get_frame_texture(StringName("move_" + suffix), index), "射击切空手底图且不重置步相")
	visual.call("set_locomotion", &"right", false)
	visual.set("weapon_visible", false)
	visual.call("set_action", "idle", 0.0, Vector2.RIGHT)
	_check(visual.call("_body_frame") == frames.get_frame_texture(&"idle_right", 0), "终局抱弹不残留炮身")
	visual.set("weapon_visible", true)
	visual.set("melee_time", 0.12)
	visual.call("set_action", "idle", 0.0, Vector2.RIGHT)
	_check(not visual.call("_uses_carry_frame") and float(visual.get("weapon_angle")) < 0.0, "刺刀起手抬炮")
	visual.set("melee_time", 0.28)
	visual.call("set_action", "idle", 0.0, Vector2.RIGHT)
	_check(float(visual.get("weapon_angle")) > 0.0, "挥过命中点后向下收势")
	visual.set("melee_time", -1.0)
	sprite.frame = 0

## 劈砍的转轴留在手上，检查起手、命中、过挥和收势以及移动中的步相。
func _test_bayonet_posture(visual: Node2D, sprite: AnimatedSprite2D) -> void:
	for octant: int in range(8):
		var direction: Vector2 = Vector2.RIGHT.rotated(octant * PI / 4.0)
		var facing: StringName = _skull.call("_skull_direction_facing", direction)
		var scale_expected: Vector2 = Vector2(-1.0 if facing == &"left" else 1.0, 1.0)
		for moving: bool in [false, true]:
			visual.call("set_locomotion", facing, moving)
			var pivot: Vector2 = Vector2.ZERO
			for t: float in [0.0, 0.12, 0.20, 0.28, 0.41]:
				sprite.frame = int(t * 10.0) % 4
				visual.set("melee_time", t)
				visual.call("set_action", "idle", 0.0, direction)
				if t == 0.0:
					pivot = visual.call("_launcher_origin")
				var scale_now: Vector2 = visual.call("_body_transform_scale")
				_check(scale_now.is_equal_approx(scale_expected) and is_zero_approx(float(visual.get("body_lean"))), "挥刀全程身体直立且等比：" + str(facing))
				_check((visual.call("_launcher_origin") as Vector2).is_equal_approx(pivot), "挥刀转轴固定在手上：" + str(facing))
				if is_equal_approx(t, 0.20):
					_check(Vector2.from_angle(float(visual.get("weapon_angle"))).is_equal_approx(direction), "刺刀命中时沿实际攻击方向：" + str(facing))
					## 同一拍也能开炮，武器优先瞄准，不能把移动时的压低叠回近战。
					visual.call("set_action", "shoot", 0.25, direction)
					_check((visual.call("_body_transform_scale") as Vector2).is_equal_approx(scale_expected), "开炮和挥刀重叠仍沿用原画比例：" + str(facing))
	visual.set("melee_time", -1.0)
	sprite.frame = 0

## 五点钟与侧向使用各自的身体帧，左向镜像，走动与射击沿用炮托转轴。
func _test_stock_pose(visual: Node2D, front_cannon: Vector2) -> void:
	var front_frame: Texture2D = visual.call("_body_frame") as Texture2D
	var stock: Vector2 = visual.call("_launcher_pivot")
	var front_muzzle: Vector2 = visual.get("weapon_muzzle_point")
	visual.call("set_locomotion", &"right", false)
	visual.call("set_action", "idle", 0.0, Vector2.RIGHT)
	_check(visual.call("_body_frame") != front_frame and (visual.call("_launcher_origin") as Vector2).is_equal_approx(front_cannon), "右向与五点钟使用不同身体帧和相同托炮位置")
	visual.call("set_locomotion", &"right", true)
	visual.call("set_action", "idle", 0.0, Vector2.RIGHT)
	_check((visual.call("_launcher_pivot") as Vector2).is_equal_approx(stock), "右向行走的炮尾仍由后手托住")
	visual.call("set_action", "shoot", 0.5, Vector2.RIGHT)
	_check((visual.call("_launcher_pivot") as Vector2).is_equal_approx(stock), "普攻后坐与移动共用炮尾转轴")
	visual.call("set_locomotion", &"left", false)
	visual.call("set_action", "idle", 0.0, Vector2.LEFT)
	_check((visual.call("_launcher_origin") as Vector2).is_equal_approx(Vector2(-front_cannon.x, front_cannon.y)), "左向托炮位置水平镜像")
	_check((visual.get("weapon_muzzle_point") as Vector2).is_equal_approx(Vector2(-front_muzzle.x, front_muzzle.y)), "左向炮口随身体水平镜像")
	visual.call("set_locomotion", &"up", false)
	visual.call("set_action", "idle", 0.0, Vector2.UP)
	_check(visual.call("_body_frame") != front_frame and not bool(visual.call("_holds_stock")), "朝上用背面帧并把炮放在披风后方")
	visual.call("set_locomotion", &"down", false)
	visual.call("set_action", "idle", 0.0, Vector2.DOWN)

## 训练和正式管理器在切任意主控时都给两个队友不同中近距离槽位。
func _test_slots() -> void:
	var mainline: Node = load("res://scene/squad/mainline_squad.gd").new()
	var typed: Array[Node2D] = []
	for member: Node2D in _members:
		typed.append(member)
	mainline.set("members", typed)
	for manager: Node in [_room, mainline]:
		for index: int in range(3):
			manager.set("controlled_index", index)
			var leader: Node2D = _members[index] as Node2D
			leader.set("velocity", Vector2.RIGHT * 50.0)
			var points: Array[Vector2] = []
			for member: Node2D in _members:
				if member == leader:
					continue
				var point: Vector2 = manager.call("get_follow_goal", member)
				points.append(point)
				var slot_limit: float = 95.0 if str(manager.get("formation")) == "spread" else 55.0
				_check(point.distance_to(leader.global_position) >= 40.0 and point.distance_to(leader.global_position) <= slot_limit, "默认槽位与主控距离符合当前阵型")
			_check(points[0].distance_to(points[1]) >= 40.0, "切主控后两个队友仍独立左右站位")
			leader.set("velocity", Vector2.ZERO)
			var peers: Array[Node2D] = []
			for member: Node2D in _members:
				if member != leader:
					peers.append(member)
			_check((manager.call("get_follow_goal", peers[0]) as Vector2).is_equal_approx(points[0]), "主控停下保留行军槽位朝向")
	mainline.free()
	_room.call("_select_member", 0)

## 满速跟随停/跑有独立阈值，救援不被同伴分离推出读条范围。
func _test_follow_hysteresis() -> void:
	var ai: Node = (_room.get("_ais") as Array)[2]
	ai.call("_prepare", 0.016)
	_skull.global_position = Vector2(152, 104)
	ai.set("_follow_running", false)
	_check((ai.call("_follow_move", Vector2(152, 124)) as Vector2).is_zero_approx(), "停止后小于24px不反复起跑")
	_check(is_equal_approx((ai.call("_follow_move", Vector2(152, 132)) as Vector2).length(), 1.0), "超过24px以满速方向起跑")
	_check(is_equal_approx((ai.call("_follow_move", Vector2(152, 124)) as Vector2).length(), 1.0), "跑动时中间缓冲区保持连贯")
	_check((ai.call("_follow_move", Vector2(152, 114)) as Vector2).is_zero_approx(), "12px内到位停下")
	_skull.set("is_rescuing", true)
	_check((ai.call("_separate_teammates", Vector2.ZERO) as Vector2).is_zero_approx(), "真实救援状态不会被站位分离推出")
	_skull.set("is_rescuing", false)

## 从三人重合开始实际运行四秒，检查分开到位、满速跟随及末段不反复启停。
func _test_live_follow() -> void:
	for platform: Node in get_nodes_in_group(&"tactical_platform"):
		platform.queue_free()
	await physics_frame
	_room.call("reset_room")
	_room.set_meta(&"follow_heading", Vector2.UP)
	var leader: Node2D = _members[0] as Node2D
	leader.global_position = Vector2(152, 104)
	for member: Node2D in _members:
		member.global_position = leader.global_position
		member.set("ai_move_input", Vector2.ZERO)
		member.set("ai_shoot_input", Vector2.ZERO)
		member.set_physics_process(true)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(true)
	var partial_steps: int = 0
	var moving_steps: int = 0
	var late_steps: int = 0
	var phases: Dictionary = {}
	for frame: int in range(240):
		await physics_frame
		for index: int in [1, 2]:
			var member: Node = _members[index]
			var move: Vector2 = member.get("ai_move_input")
			if move.length() > 0.01:
				moving_steps += 1
				if move.length() < 0.99:
					partial_steps += 1
				var sprite: AnimatedSprite2D = member.get("body_sprite") as AnimatedSprite2D
				phases[str(index) + ":" + str(sprite.frame)] = true
				if frame >= 180:
					late_steps += 1
	var first: Node2D = _members[1] as Node2D
	var second: Node2D = _members[2] as Node2D
	print("FOLLOW_POSITIONS leader=%s first=%s second=%s goals=%s/%s inputs=%s/%s" % [leader.global_position, first.global_position, second.global_position, _room.call("get_follow_goal", first), _room.call("get_follow_goal", second), first.get("ai_move_input"), second.get("ai_move_input")])
	print("FOLLOW_METRICS pair_distance=%.1f leader_distances=%.1f/%.1f moving_steps=%d partial=%d late=%d phases=%d" % [first.global_position.distance_to(second.global_position), first.global_position.distance_to(leader.global_position), second.global_position.distance_to(leader.global_position), moving_steps, partial_steps, late_steps, phases.size()])
	_check(first.global_position.distance_to(second.global_position) >= 25.0, "重合起点真实物理移动后分开站位")
	_check(first.global_position.distance_to(leader.global_position) >= 28.0 and first.global_position.distance_to(leader.global_position) <= 75.0, "队友一实际保持中近队距")
	_check(second.global_position.distance_to(leader.global_position) >= 28.0 and second.global_position.distance_to(leader.global_position) <= 75.0, "队友二实际保持中近队距")
	_check(moving_steps > 20 and partial_steps == 0, "实际跟随跑动保持完整输入，不低速慢走")
	_check(late_steps < 10, "到位后末段不持续碎步追逐落点")
	_check(phases.size() >= 4, "两个队友实际跑步都推进连续动画帧")
