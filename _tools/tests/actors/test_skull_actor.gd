## ===== 碎骨真实节点专项回归：不用替身模拟战斗 =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node = null
var _skull: Node = null
var _members: Array = []
var _shots: Array[Node] = []
var _contact_events: int = 0 ## 确认敌人真实接触信号确实触发。

## autoload就绪后载入独立训练场。
func _initialize() -> void:
	call_deferred("_run")

## 收集全部失败，保留实际退出状态。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("SKULL_CHECK_FAIL: " + label)

## 停止AI和角色自动帧，使用真实物理空间与显式推进。
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	for actor: Node in _members:
		actor.set_physics_process(false)
		actor.set("ai_move_input", Vector2.ZERO)
		actor.set("ai_shoot_input", Vector2.ZERO)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)

## 观察场景新增的真实子弹和榴弹，关闭飞行避免出界影响数量。
func _observe(node: Node) -> void:
	if node.get_script() == load("res://scene/combat/bullet.gd") or node.get_script() == load("res://scene/effects/skull_grenade.gd"):
		_shots.append(node)
		node.set_physics_process(false)

## 清理上一轮所有实弹。
func _clear_shots() -> void:
	for shot: Node in _shots:
		if is_instance_valid(shot):
			shot.free()
	_shots.clear()

## 重置独立训练成员，不覆盖正式进度。
func _reset() -> void:
	_clear_shots()
	_room.call("reset_room")
	_freeze()
	_skull.set("is_controlled", false)
	_skull.set("global_position", Vector2(96, 104))

## 查询测试高台节点而不依赖节点命名。
func _platform() -> Node:
	for node: Node in _room.find_children("*", "StaticBody2D", true, false):
		if node.has_method("try_mount"):
			return node
	return null

## 执行真实初始属性、射击、上下台、伤害、储能与三人队回归。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	var packed: PackedScene = load("res://scene/skull_squad_test.tscn") as PackedScene
	_check(packed != null, "三人碎骨训练场可载入")
	if packed == null:
		await _finish()
		return
	_room = packed.instantiate()
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_members = _room.get("members")
	_check(_members.size() == 3, "训练场实际三名队员")
	for actor: Node in _members:
		if actor.get("role_id") == "skullshatterer":
			_skull = actor
	_check(_skull != null, "第三名队员为碎骨")
	if _skull == null:
		await _finish()
		return
	_freeze()
	node_added.connect(_observe)
	_check(is_equal_approx(float(_skull.get("current_hp")), 2.0), "入场2HP")
	_check(int(_skull.get("shield_cells")) == 1, "入场1护盾")
	_check(int(_skull.get("grenade_charges")) == 3, "入场满3枚榴弹")
	_check(not bool(_skull.get("is_elevated")), "入场地面形态")
	_test_intervals()
	_test_locomotion()
	await _test_fire()
	await _test_platform()
	await _test_platform_geometry()
	await _test_live_hazards()
	_test_checkpoint()
	_test_fast_burst()
	_test_damage()
	_test_recharge()
	await _test_melee()
	await _test_grenades()
	await _test_random_cast()
	await _test_auto_physics()
	await _test_explosion()
	_test_armor_pierce()
	_test_team()
	await _finish()

## 第一版平衡修正保持明确攻击间隔，道具增速继续叠加。
func _test_intervals() -> void:
	_reset()
	_check(is_equal_approx(float(_skull.call("_get_effective_fire_interval")), 0.56), "地面普攻间隔增大至0.56秒")
	_check(is_equal_approx(float(_skull.get("melee_interval")), 0.85), "刺刀间隔增大至0.85秒")
	_skull.set("is_elevated", true)
	_check(is_equal_approx(float(_skull.call("_get_effective_fire_interval")), 0.66), "高台五连发每轮0.66秒")
	_skull.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	_check(is_equal_approx(float(_skull.call("_get_effective_fire_interval")), 0.36), "高台强化普攻每轮0.36秒")
	_skull.set("is_elevated", false)
	_check(is_equal_approx(float(_skull.call("_get_effective_fire_interval")), 0.46), "地面强化三榴弹每轮0.46秒")

## 真实身体四向动画与枪口独立，边走边射保留步相。
func _test_locomotion() -> void:
	_reset()
	var sprite: AnimatedSprite2D = _skull.get("body_sprite") as AnimatedSprite2D
	var visual: Node2D = _skull.get("_skull_visual") as Node2D
	_check(visual.get_script().resource_path == "res://scene/actors/skull_actor_visual.gd", "可玩角色使用独立Boss派生绘制层")
	var constants: Dictionary = (visual.get_script() as Script).get_script_constant_map()
	_check(is_equal_approx(float(constants.get("ACTOR_BODY_SCALE", 0.0)), 0.9), "碎骨身体缩小到原Boss90%")
	_check(is_equal_approx(float(visual.get("weapon_scale_factor")), 0.85), "炮管额外缩小到Boss武器85%")
	var directions: Array[Vector2] = [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]
	var names: Array[StringName] = [&"up", &"down", &"left", &"right"]
	for index: int in range(directions.size()):
		_skull.set("velocity", directions[index] * 40.0)
		_skull.set("_gun_pose_left", 0.0)
		_skull.call("_update_skull_pose")
		var expected: StringName = StringName("move_" + str(names[index]))
		_check(sprite.sprite_frames.has_animation(expected) and sprite.sprite_frames.get_frame_count(expected) >= 4, "四向移动具备循环帧：" + str(expected))
		_check(sprite.animation == expected and sprite.is_playing(), "实际移动播放对应方向：" + str(expected))
		_check(visual.get("locomotion_facing") == names[index] and bool(visual.get("locomotion_moving")), "绘制层识别四向身体与步相：" + str(names[index]))
		_check((visual.get("aim_direction") as Vector2).is_equal_approx(directions[index]), "地面不开火时炮管随身体四向：" + str(names[index]))
		sprite.frame = 2
		_skull.call("_fire_bullets", -directions[index])
		_skull.call("_update_skull_pose")
		var opposite: StringName = names[1 if index == 0 else (0 if index == 1 else (3 if index == 2 else 2))]
		_check(sprite.animation == StringName("move_" + str(opposite)) and sprite.is_playing() and sprite.frame == 2, "反向射击转身但保留移动步相：" + str(names[index]))
		_check(visual.get("locomotion_facing") == opposite, "地面开火时身体转向实际枪口")
		_check((visual.get("aim_direction") as Vector2).is_equal_approx(-directions[index]), "开火期间炮管保持实际弹道方向")
		_clear_shots()
	_skull.set("velocity", Vector2.ZERO)
	_skull.call("_update_skull_pose")
	_check(not sprite.is_playing() and not bool(visual.get("locomotion_moving")), "站立时停止循环步相")
	_skull.set("is_elevated", true)
	var shots: Array[Vector2] = [Vector2.UP, Vector2.DOWN, Vector2(-1, -1).normalized(), Vector2(-1, 1).normalized(), Vector2(1, -1).normalized(), Vector2(1, 1).normalized()]
	var facings: Array[StringName] = [&"up", &"down", &"left", &"left", &"right", &"right"]
	for index: int in range(shots.size()):
		_skull.set("ai_shoot_input", shots[index])
		_skull.call("_fire_bullets", shots[index])
		_skull.call("_update_skull_pose")
		_check(visual.get("locomotion_facing") == facings[index], "高台身体按八向射击映射四向：" + str(shots[index]))
		_check((visual.get("aim_direction") as Vector2).is_equal_approx(shots[index]), "高台枪口保持真实八向射击方向")
		_skull.call("_update_burst", 0.2)
		_clear_shots()
	_skull.set("_grenade_cast_left", 0.3)
	_skull.set("ai_shoot_input", Vector2.UP)
	_skull.call("_physics_process", 0.0)
	_check(visual.get("locomotion_facing") == &"up", "高台抬炮期间箭头朝上仍即时转身背面")
	_skull.set("ai_shoot_input", Vector2(1, 1).normalized())
	_skull.call("_physics_process", 0.0)
	_check(visual.get("locomotion_facing") == &"right", "高台抬炮期间右下箭头即时侧身，不受锁枪冻结")
	var raise_angle: float = float(visual.get("weapon_angle"))
	_check(raise_angle < 0.0 and raise_angle > -PI * 0.5, "朝天锁枪期间炮管继续向上抬")

## 真实三弹角度/伤害与伤害奖励倍率。
func _test_fire() -> void:
	_reset()
	_check(bool(_skull.call("_fire_bullets", Vector2.RIGHT)), "地面实际射击")
	_check(_shots.size() == 3, "地面同时生成3枚枪弹")
	var angles: Array[float] = []
	for shot: Node in _shots:
		var direction: Vector2 = shot.get("direction")
		angles.append(rad_to_deg(direction.angle()))
		_check(is_equal_approx(float(shot.get("damage")), 0.5), "基础枪弹0.5伤害")
	angles.sort()
	if angles.size() == 3:
		_check(is_equal_approx(angles[0], -8.0) and is_zero_approx(angles[1]) and is_equal_approx(angles[2], 8.0), "真实三弹精确±8度")
	_clear_shots()
	root.get_node("GameState").set("damage_bonus", 1)
	_skull.call("_fire_bullets", Vector2(1, -1).normalized())
	_check(_shots.size() == 3, "斜向仍生成3枚枪弹")
	for shot: Node in _shots:
		_check(is_equal_approx(float(shot.get("damage")), 1.0), "伤害升级后每弹(1+1)×0.5")
	_check(is_equal_approx(float(_skull.call("get_attack_damage")), 3.0), "斩击伤害2+1")
	_check(is_equal_approx(float(_skull.get("melee_range")), 56.0), "主动斩击基础范围56px")
	_check(float(_skull.get("melee_interval")) > 0.36, "刺刀间隔略大于W基础射击间隔")
	root.get_node("GameState").set("damage_bonus", 0)
	_clear_shots()
	await process_frame

## 地图实体高台、安全上下、8秒CD与疾行免CD。
func _test_platform() -> void:
	_reset()
	var platform: Node2D = _platform() as Node2D
	_check(platform != null, "训练场有地图指定高台")
	if platform == null:
		return
	_check(((platform as StaticBody2D).collision_layer & 16) != 0, "高台为独立身体碰撞障碍")
	_skull.set("global_position", platform.global_position + Vector2(0, 24))
	await physics_frame
	_check(bool(_skull.call("request_platform_toggle")), "附近按空格逻辑可登台")
	_check(bool(_skull.get("is_elevated")), "登台进入高台形态")
	_skull.call("_physics_process", 0.3)
	_check(is_equal_approx(float(_skull.get("mount_cooldown")), 8.0), "登台动作完成产生8秒CD")
	_check(not bool(platform.call("try_mount", _members[0])), "已占用高台拒绝第二人登台")
	_check(not bool(_skull.call("request_platform_toggle")), "8秒CD中拒绝下台")
	var before: Vector2 = _skull.get("global_position")
	var aim_before: Vector2 = _skull.get("grenade_aim")
	_skull.set("is_controlled", true)
	Input.action_press("move_right")
	_skull.call("_physics_process", 0.1)
	Input.action_release("move_right")
	_skull.set("is_controlled", false)
	_check((_skull.get("global_position") as Vector2).is_equal_approx(before), "高台WASD不移动身体")
	_check((_skull.get("grenade_aim") as Vector2).x > aim_before.x, "高台WASD移动榴弹准心")
	_skull.set("ai_move_input", Vector2.ZERO)
	_clear_shots()
	_skull.call("_fire_bullets", Vector2.UP)
	_check(_shots.size() == 1, "高台五连发首枚即时出现")
	_skull.call("_update_burst", 0.039)
	_check(_shots.size() == 1, "0.039秒未提前发出第二枚")
	_skull.call("_update_burst", 0.122)
	_check(_shots.size() == 5, "高台依次生成完整五连发")
	for shot: Node in _shots:
		var direction: Vector2 = shot.get("direction")
		_check(absf(rad_to_deg(direction.angle_to(Vector2.UP))) <= 6.01, "高台枪弹独立方向键且±6度内随机偏离")
	_clear_shots()
	_check(bool(_skull.call("apply_pickup", load("res://resources/pickups/pickup_speed.tres"))), "拾取移速道具")
	_check(bool(_skull.call("request_platform_toggle")), "疾行期间无需等CD即可下台")
	_check(not bool(_skull.get("is_elevated")), "成功回到地面")
	_check((_skull.get("global_position") as Vector2).distance_to(platform.global_position) >= 16.0, "下台落到障碍外安全位置")
	_skull.call("_physics_process", 0.2)
	_check(bool(_skull.call("request_platform_toggle")), "疾行期间下台动作后无需CD重新登台")

## 两个指定高台完整矩形均无原地图墙体重叠。
func _test_platform_geometry() -> void:
	_reset()
	await physics_frame
	var platforms: Array[Node] = get_nodes_in_group(&"tactical_platform")
	_check(platforms.size() == 2, "训练场恰有两个指定高台")
	for node: Node in platforms:
		var body: StaticBody2D = node as StaticBody2D
		var shape: CollisionShape2D = body.get_child(0) as CollisionShape2D
		var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
		query.shape = shape.shape
		query.transform = shape.global_transform
		query.collision_mask = 1
		query.margin = 0.0
		_check(body.get_world_2d().direct_space_state.intersect_shape(query).is_empty(), "整块高台不与原墙重叠：" + str(body.global_position))

## 真实敌人接触信号、真实敌弹碰撞和真实Boss爆炸路径。
func _test_live_hazards() -> void:
	_reset()
	var platform: Node2D = _platform() as Node2D
	_skull.set("global_position", platform.global_position + Vector2(0, 24))
	await physics_frame
	_check(bool(_skull.call("request_platform_toggle")), "实弹测试实际登台")
	_skull.call("_physics_process", 0.3)
	var enemy: Node2D = (load("res://resources/enemies/common/enemy.tscn") as PackedScene).instantiate() as Node2D
	enemy.set("config", load("res://resources/enemies/common/enemy_basic.tres"))
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	_contact_events = 0
	(enemy.get_node("ToachDamageArea") as Area2D).body_entered.connect(_on_real_contact)
	enemy.global_position = _skull.get("global_position")
	for frame: int in range(4):
		await physics_frame
	_check(_contact_events > 0, "敌人真实接触信号已命中台上碎骨")
	_check(float(_skull.get("current_hp")) == 2.0 and int(_skull.get("shield_cells")) == 1, "高台真实敌人接触不扣血或消耗盾")
	enemy.queue_free()
	await process_frame
	_skull.set("shield_cells", 0)
	_skull.set("is_invincible", false)
	var bullet: Node2D = (load("res://scene/ranged_bullet.tscn") as PackedScene).instantiate() as Node2D
	bullet.call("setup", Vector2.RIGHT, 0.5)
	_room.add_child(bullet)
	bullet.set_physics_process(false)
	bullet.global_position = _skull.get("global_position")
	for frame: int in range(4):
		await physics_frame
	_check(is_equal_approx(float(_skull.get("current_hp")), 1.5), "高台真实敌方RangedBullet碰撞扣半心")
	if is_instance_valid(bullet):
		bullet.queue_free()
	await process_frame
	_skull.set("is_invincible", false)
	var bomb: Node2D = load("res://scene/effects/bomb_marker.gd").new() as Node2D
	bomb.set("damage", 1.0)
	_room.add_child(bomb)
	bomb.set_process(false)
	bomb.global_position = _skull.get("global_position")
	bomb.call("_explode")
	_check(is_equal_approx(float(_skull.get("current_hp")), 1.0), "高台真实敌方爆炸路径按1防御保底扣半心")
	await process_frame

## 记录真实物理接触，避免免疫断言在无接触时空过。
func _on_real_contact(body: Node2D) -> void:
	if body == _skull:
		_contact_events += 1

## 通过正式GameState typed队伍API保存及恢复半心、储能和8秒CD。
func _test_checkpoint() -> void:
	_reset()
	var gs: Node = root.get_node("GameState")
	var typed_members: Array[Node2D] = []
	for member: Node in _members:
		typed_members.append(member as Node2D)
	(_members[0] as Node).set("current_hp", 0.5)
	_skull.set("current_hp", 0.5)
	_skull.set("grenade_charges", 1)
	_skull.set("grenade_recharge", 2.75)
	_skull.set("mount_cooldown", 6.25)
	gs.call("capture_squad_checkpoint", typed_members, "skullshatterer")
	_check(is_equal_approx(float(gs.get("player_hp")), 0.5), "GameState玩家存档保留0.5HP")
	var saved: Dictionary = gs.get("squad_member_states")
	_check(is_equal_approx(float(saved["skullshatterer"]["hp"]), 0.5), "GameState队伍存档保留碎骨0.5HP")
	_skull.call("reset_member")
	(_members[0] as Node).call("reset_member")
	gs.call("save_squad", typed_members, "w")
	gs.call("restore_room_checkpoint")
	_check(is_equal_approx(float(gs.get("player_hp")), 0.5), "重试checkpoint恢复玩家半心")
	_check(bool(gs.call("restore_squad_member", _skull)), "正式restore_squad_member恢复碎骨")
	_check(bool(gs.call("restore_squad_member", _members[0])), "正式restore_squad_member恢复W")
	_check(is_equal_approx(float(_skull.get("current_hp")), 0.5) and is_equal_approx(float((_members[0] as Node).get("current_hp")), 0.5), "半心队员恢复不取整也不倒地")
	_check(int(_skull.get("shield_cells")) == 1, "真实checkpoint恢复初始1盾")
	_check(int(_skull.get("grenade_charges")) == 1 and is_equal_approx(float(_skull.get("grenade_recharge")), 2.75), "正式存档恢复榴弹一枚与2.75秒充能")
	_check(is_equal_approx(float(_skull.get("mount_cooldown")), 6.25), "正式存档恢复上下台6.25秒剩余CD")
	_check(str(gs.get("squad_controlled_role")) == "skullshatterer", "真实checkpoint恢复第三人主控")
	gs.call("reset_run")

## 高射速仍每轮恰五弹，下一轮前全部发完且无待发积压。
func _test_fast_burst() -> void:
	_reset()
	_skull.set("is_elevated", true)
	_skull.set("rapid_fire_rate_multiplier", 3.0)
	root.get_node("GameState").set("fire_bonus", 1.0)
	var interval: float = float(_skull.call("_get_effective_fire_interval"))
	_check(interval < 0.16, "高射速测试每轮短于原五连发总时长")
	for round_index: int in range(6):
		_clear_shots()
		_skull.call("_fire_bullets", Vector2.RIGHT)
		_skull.call("_update_burst", interval * 0.9)
		_check(_shots.size() == 5, "高速第%d轮在下一轮前完整五发" % round_index)
		_check((_skull.get("_burst_directions") as Array).is_empty(), "高速第%d轮无积压" % round_index)
	_clear_shots()
	root.get_node("GameState").set("fire_bonus", 0.0)

## 浮点伤害、盾消耗、高台近战免疫与弹/爆炸受伤。
func _test_damage() -> void:
	_reset()
	_skull.set("shield_cells", 0)
	_skull.call("take_damage", 1.0, &"melee")
	_check(is_equal_approx(float(_skull.get("current_hp")), 1.5), "地面1防御保底半心")
	_skull.set("is_invincible", false)
	_skull.set("current_hp", 2.0)
	_skull.set("shield_cells", 1)
	_skull.set("is_elevated", true)
	_skull.call("take_damage", 5.0, &"melee")
	_check(float(_skull.get("current_hp")) == 2.0 and int(_skull.get("shield_cells")) == 1, "高台近战免疫不消耗盾")
	_skull.call("take_damage", 2.0, &"projectile")
	_check(is_zero_approx(float(_skull.get("shield_cells"))) and is_equal_approx(float(_skull.get("current_hp")), 2.0), "高台1防御：弹丸2点按1点消耗护盾")
	_skull.set("is_invincible", false)
	_skull.call("take_damage", 0.5, &"projectile")
	_check(is_equal_approx(float(_skull.get("current_hp")), 1.5), "高台防御保底，弹丸仍扣半心")
	_skull.set("is_invincible", false)
	_skull.call("take_damage", 2.0, &"explosion")
	_check(is_equal_approx(float(_skull.get("current_hp")), 0.5), "高台爆炸扣除防御后真实扣血")

## 地面持续顺序充能4.5秒一枚，强化地面2.5秒/高台1秒一枚。
func _test_recharge() -> void:
	_reset()
	_skull.set("grenade_charges", 0)
	_skull.set("grenade_recharge", 0.0)
	_skull.call("_update_grenade_recharge", 4.49)
	_check(int(_skull.get("grenade_charges")) == 0, "4.49秒不提前恢复")
	_skull.call("_update_grenade_recharge", 0.02)
	_check(int(_skull.get("grenade_charges")) == 1, "地面4.5秒恢复一枚")
	_skull.call("_update_grenade_recharge", 9.0)
	_check(int(_skull.get("grenade_charges")) == 3, "顺序13.5秒回满3枚")
	var state: Dictionary = _skull.call("capture_role_state")
	_skull.set("grenade_charges", 0)
	_skull.call("restore_role_state", state)
	_check(int(_skull.get("grenade_charges")) == 3, "角色快照恢复充能")
	_skull.call("_update_grenade_recharge", 20.0)
	_check(int(_skull.get("grenade_charges")) == 3, "充能不超过上限3")
	_skull.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	_skull.set("grenade_charges", 0)
	_skull.set("grenade_recharge", 0.0)
	_skull.call("_update_grenade_recharge", 2.49)
	_check(int(_skull.get("grenade_charges")) == 0, "强化2.49秒不提前恢复")
	_skull.call("_update_grenade_recharge", 0.02)
	_check(int(_skull.get("grenade_charges")) == 1, "强化地面2.5秒恢复一枚")
	_check(str(_skull.call("get_grenade_stock_text")) == "1/3", "地面储能文本显示真实数量")

## 地面E斩击真实消耗、索敌与命中；不再靠近自动挥刀，强化同样可以主动斩击。
func _test_melee() -> void:
	_reset()
	var enemy: Node2D = (load("res://resources/enemies/common/enemy.tscn") as PackedScene).instantiate() as Node2D
	enemy.set("config", load("res://resources/enemies/common/enemy_basic.tres"))
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = Vector2(138, 104)
	enemy.set("current_hp", 20.0)
	_skull.set("ai_allow_melee", true)
	await physics_frame
	_skull.call("_update_skull_melee", 0.0)
	_check(float(_skull.get("_attack_elapsed")) < 0.0, "接近敌人不再自动刺刀起手")
	var stock: int = int(_skull.get("grenade_charges"))
	_check(bool(_skull.call("request_grenade")), "地面E技能入口主动起手斩击")
	_check(int(_skull.get("grenade_charges")) == stock - 1, "斩击消费一格技能")
	_check((_skull.get("_attack_dir") as Vector2).is_equal_approx(Vector2.RIGHT), "自动朝范围内敌人斩击")
	_check(not bool(_skull.call("request_ground_slash")) and int(_skull.get("grenade_charges")) == stock - 1, "动作中重复E不重复扣费")
	_skull.call("_fire_bullets", Vector2.UP)
	_check(_shots.size() == 3, "刺刀动作不阻止三枚枪弹发射")
	_skull.call("_update_skull_melee", 0.20)
	_check(is_equal_approx(float(_skull.call("get_attack_damage")), 2.5), "刺刀面板伤害(5+0)×0.5=2.5")
	_check(is_equal_approx(float(enemy.get("current_hp")), 20.0 - float(_skull.call("get_attack_damage"))), "刺刀按面板结算")
	_skull.call("_update_skull_pose")
	var slash: Node2D = _skull.get("_skull_slash") as Node2D
	_check(slash != null and slash.visible, "刺刀命中段显示独立黑色刀光")
	if slash != null:
		_check((slash.get_script() as Script).get_base_script().resource_path == "res://scene/actors/skullshatterer_visual.gd", "刺刀黑色像素月牙直接继承Boss绘制")
		_check(is_equal_approx(float(slash.get("slash_trail_radius")), 56.0), "黑色刀光半径与56px实际判定一致")
		var gun: Node2D = _skull.get("_skull_visual") as Node2D
		var tip: Vector2 = gun.to_global(gun.call("bayonet_tip"))
		_check(tip.is_equal_approx(slash.to_global(slash.call("bayonet_tip"))), "同时射击时短光跟随队员当前枪尖")
		var boss_visual: Node2D = load("res://scene/actors/skullshatterer_visual.gd").new() as Node2D
		var progress: float = float(slash.get("action_progress"))
		boss_visual.call("set_action", "slash", progress, Vector2.RIGHT)
		_check(int(slash.call("slash_frame")) == int(boss_visual.call("slash_frame")), "队员与Boss按同一挥扫角度选取黑刃")
		_check(is_equal_approx(float(slash.get("slash_crescent_span")), 2.5 * (1.0 - pow(1.0 - progress, 2.0))), "命中段沿用原有加速曲线")
		boss_visual.call("set_action", "slash", 0.25, Vector2.LEFT)
		_check(is_equal_approx(float(boss_visual.get("slash_crescent_span")), 1.09375), "预警结束时Boss刀尖位置不变")
		boss_visual.call("set_action", "slash", 0.7, Vector2.LEFT)
		_check(is_equal_approx(float(boss_visual.get("slash_crescent_span")), 1.8), "全展宽度仍为1.8弧度")
		boss_visual.free()
	_skull.call("_update_skull_melee", 0.05)
	_check(is_equal_approx(float(enemy.get("current_hp")), 20.0 - float(_skull.call("get_attack_damage"))), "同次刺刀不重复命中")
	_clear_shots()
	## A1/S1：托管标志 ai_allow_melee=false 只表示"不许自动起手"，主动E已授权的斩击命中帧必须照样结算。
	_skull.call("_update_skull_melee", 0.5)
	_skull.set("_attack_cooldown", 0.0)
	enemy.set("current_hp", 20.0)
	_skull.set("ai_allow_melee", false)
	_clear_shots()
	var managed_stock: int = int(_skull.get("grenade_charges"))
	_check(bool(_skull.call("request_grenade")), "托管标志为假时主动E仍能起手")
	_skull.call("_update_skull_melee", 0.20)
	_check(is_equal_approx(float(enemy.get("current_hp")), 20.0 - float(_skull.call("get_attack_damage"))), "托管标志为假时命中帧不再整刀丢弃")
	_check(int(_skull.get("grenade_charges")) == managed_stock - 1 and _shots.is_empty(), "托管理等刀只扣一格且不额外发枪弹")
	_skull.set("ai_allow_melee", true)
	_skull.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	_skull.set("_attack_cooldown", 0.0)
	_skull.call("_update_skull_melee", 0.3)
	_check(bool(_skull.call("request_ground_slash")), "强化地面仍能消费技能主动斩击")
	_skull.call("_update_skull_melee", 0.5)
	enemy.queue_free()
	await process_frame
	_skull.set("_attack_cooldown", 0.0)
	_skull.set("visual_facing", &"up")
	## S8 之后退出无限态不再补满有限库存，本段验证的是"无敌人时朝面向挥砍"，
	## 因此显式给足一格储能作为前提（后面的用例会自己把储能置 0 验证无弹路径）。
	_skull.set("grenade_charges", 3)
	_check(bool(_skull.call("request_ground_slash")) and (_skull.get("_attack_dir") as Vector2).is_equal_approx(Vector2.UP), "无敌人时向身体前方挥砍")
	_skull.call("_update_skull_melee", 0.5)
	_skull.set("_attack_cooldown", 0.0)
	_skull.set("grenade_charges", 0)
	_check(not bool(_skull.call("request_ground_slash")), "无技能格不能斩击")
	_skull.set("grenade_charges", 1)
	_skull.get("status").call("apply_stun", 1.0)
	_check(not bool(_skull.call("request_ground_slash")) and int(_skull.get("grenade_charges")) == 1, "晕眩不斩击也不扣费")

## 强化地面三榴弹、高台单榴弹与无限自动五枚天降。
func _test_grenades() -> void:
	_reset()
	var normal_interval: float = float(_skull.call("_get_effective_fire_interval"))
	_skull.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	_check(float(_skull.call("_get_effective_fire_interval")) < normal_interval, "地面强化缩短射击间隔")
	root.get_node("GameState").set("damage_bonus", 1)
	_skull.call("_fire_bullets", Vector2.RIGHT)
	_check(_shots.size() == 3, "地面强化三枚真实榴弹")
	for shot: Node in _shots:
		_check(shot.get_script() == load("res://scene/effects/skull_grenade.gd"), "强化攻击替换为榴弹脚本")
		_check(is_equal_approx(float(shot.get("damage")), 4.5), "强化地面榴弹(8+1)×0.5")
	var target: Node2D = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node2D
	_room.add_child(target)
	target.set_physics_process(false)
	target.global_position = (_skull.get("global_position") as Vector2) + Vector2(48, 32)
	await physics_frame
	for shot: Node in _shots:
		_check(not bool(shot.get("homing")), "地面强化真实榴弹不启用追踪")
		var before_direction: Vector2 = shot.get("direction") as Vector2
		shot.call("_physics_process", 0.01)
		_check((shot.get("direction") as Vector2).is_equal_approx(before_direction), "侧方真实敌人不会让地面强化弹拐弯")
	_clear_shots()
	_skull.call("_spawn_grenade", _skull.get("global_position"), Vector2.RIGHT, false, -1.0, true, true)
	var optional_homing: Node = _shots.back()
	optional_homing.call("_physics_process", 0.01)
	_check((optional_homing.get("direction") as Vector2).y > 0.0, "其他显式追踪弹体仍向侧方敌人转向")
	_clear_shots()
	target.queue_free()
	await process_frame
	_skull.set("is_elevated", true)
	_skull.call("_fire_bullets", Vector2.UP)
	_check(_shots.size() == 1, "高台强化普攻改为单发榴弹")
	_clear_shots()
	_skull.set("grenade_aim", Vector2(120, 104))
	_skull.call("_update_auto_grenades", 0.0)
	_check(_shots.is_empty() and int(_skull.get("grenade_charges")) == -1, "强化高台即时进入无限弹药并开始首轮抬炮")
	_check(str(_skull.call("get_grenade_stock_text")) == "∞", "无限弹药文本显示无穷符号")
	_check(not bool(_skull.call("request_grenade")), "强化期间E忽略，自动轮次不被手动追加")
	_check(not bool(_skull.call("_fire_bullets", Vector2.LEFT)), "自动朝天时不能发普通攻击榴弹")
	_skull.call("_update_grenade_cast", 0.179)
	_check(_shots.is_empty(), "自动首轮0.179秒仍未发射")
	_skull.call("_update_grenade_cast", 0.002)
	_check(_shots.size() == 5, "自动首轮抬炮结束实际投放5枚榴弹")
	for shot: Node in _shots:
		_check(is_equal_approx(float(shot.get("damage")), 4.5), "自动每枚榴弹(8+1)×0.5")
		_check(bool(shot.get("from_sky")), "自动五枚均从天而降")
		_check((shot.get("global_position") as Vector2).distance_to(Vector2(120, 104)) <= 12.01, "自动落点在首轮锁定准心12px内")
	_check(not bool(_skull.call("_fire_bullets", Vector2.RIGHT)), "自动发射后恢复动作仍禁止普通攻击")
	_skull.call("_update_grenade_cast", 0.22)
	_clear_shots()
	_check(bool(_skull.call("_fire_bullets", Vector2.RIGHT)), "自动0.4秒完成后恢复普通攻击")
	_check(int(_skull.get("grenade_charges")) == -1, "强化普攻不改变无限弹药哨兵")
	_clear_shots()
	_skull.call("_update_auto_grenades", 0.99)
	_check(is_zero_approx(float(_skull.get("_grenade_cast_left"))), "自动炮击0.99秒不会提前起下一轮")
	_skull.call("_update_auto_grenades", 0.01)
	_check(float(_skull.get("_grenade_cast_left")) > 0.0, "自动炮击满1秒准时起下一轮")
	_skull.call("_update_grenade_cast", 0.18)
	_check(_shots.size() == 5, "自动第二轮仍为五枚，不消耗无限弹药")
	root.get_node("GameState").set("damage_bonus", 0)
	_clear_shots()
	await process_frame

## 固定种子检验随机散射与朝天锁枪；测试真实弹体，不比较随机实现细节。
func _test_random_cast() -> void:
	_reset()
	_skull.set("is_elevated", true)
	seed(18413)
	var observed_angles: Dictionary = {}
	var maximum_angle: float = 0.0
	for round_index: int in range(16):
		_clear_shots()
		_skull.call("_fire_bullets", Vector2.RIGHT)
		_skull.set("ai_shoot_input", Vector2.LEFT)
		_skull.call("_update_burst", 0.2)
		_check(_shots.size() == 5, "随机散射第%d轮恰五发" % round_index)
		for shot: Node in _shots:
			var angle: float = rad_to_deg((shot.get("direction") as Vector2).angle())
			maximum_angle = maxf(maximum_angle, absf(angle))
			observed_angles[snappedf(angle, 0.001)] = true
			_check(absf(angle) <= 6.01, "独立随机角度保持±6度且本轮不跟左向输入转弯")
	_check(maximum_angle > 2.0 and observed_angles.size() > 40, "高台散射超过旧±2度且每枚角度独立变化")
	_clear_shots()
	_skull.set("grenade_aim", Vector2(120, 104))
	_skull.call("_fire_bullets", Vector2.RIGHT)
	_check((_skull.get("_burst_directions") as Array).size() == 4, "常态E测试前保留四枚待发连射")
	_clear_shots()
	_check(bool(_skull.call("request_grenade")), "常态E开始朝天开炮")
	_check(is_equal_approx(float(_skull.get("_grenade_cast_left")), 0.4), "朝天开炮总锁枪时间0.4秒")
	var visual: Node2D = _skull.get("_skull_visual") as Node2D
	_check(visual.get("action_name") == "grenade_windup" and is_zero_approx(float(visual.get("weapon_angle"))), "E起手从平持开始抬炮")
	_check(not bool(_skull.call("request_grenade")), "同次朝天开炮不能重复消耗储能")
	_check(int(_skull.get("grenade_charges")) == 2, "重复E仅消耗一枚充能")
	_skull.call("_update_burst", 1.0)
	_check(_shots.is_empty() and (_skull.get("_burst_directions") as Array).is_empty(), "E取消尚未发射的五连发余弹")
	_check(not bool(_skull.call("_fire_bullets", Vector2.RIGHT)), "常态E朝天动作锁住枪弹")
	_skull.set("grenade_aim", Vector2(180, 104))
	root.get_node("GameState").set("damage_bonus", 7)
	_skull.call("_update_grenade_cast", 0.18)
	_skull.call("_update_skull_pose")
	_check(visual.get("action_name") == "grenade_fire" and bool(visual.get("grenade_flash_active")) and is_equal_approx(float(visual.get("weapon_angle")), -PI * 0.5), "抬炮结束垂直发射并播放炮口闪光")
	_check(_shots.size() == 1, "常态E抬炮结束仅生成一枚榴弹")
	if _shots.size() == 1:
		_check((_shots[0].get("global_position") as Vector2).is_equal_approx(Vector2(120, 104)), "E锁定按下时准心，抬炮中改准心不改落点")
		_check(is_equal_approx(float(_shots[0].get("damage")), 4.0), "E锁定按下时伤害(8+0)×0.5，抬炮中升级不改本次伤害")
	_skull.call("_update_grenade_cast", 0.219)
	_check(not bool(_skull.call("_fire_bullets", Vector2.RIGHT)), "0.399秒恢复段未结束仍锁枪")
	_skull.call("_update_grenade_cast", 0.002)
	_clear_shots()
	_check(bool(_skull.call("_fire_bullets", Vector2.RIGHT)), "正常朝天动作结束后枪弹恢复")
	root.get_node("GameState").set("damage_bonus", 0)
	_skull.call("_update_burst", 0.2)
	_clear_shots()
	_skull.set("form_buff_time_left", 60.0)
	var centers: Array[Vector2] = []
	var distances: Array[float] = []
	var actual_overlap: bool = false
	for round_index: int in range(20):
		_skull.set("grenade_aim", Vector2(120, 104))
		_skull.call("_update_auto_grenades", 0.0 if round_index == 0 else 1.0)
		_check(float(_skull.get("_grenade_cast_left")) > 0.0, "自动随机五榴弹第%d轮正常起手" % round_index)
		_skull.call("_update_grenade_cast", 0.18)
		_check(_shots.size() == 5, "随机五榴弹第%d轮实际五枚" % round_index)
		for shot: Node in _shots:
			var point: Vector2 = shot.get("global_position")
			var distance: float = point.distance_to(Vector2(120, 104))
			_check(distance <= 12.01 and bool(_skull.call("_valid_grenade_floor", point)), "随机榴弹短偏移落在合法地面")
			centers.append(point)
			distances.append(distance)
		if _shots.size() == 5:
			actual_overlap = actual_overlap or (_shots[0].get("global_position") as Vector2).distance_to(_shots[1].get("global_position")) < 64.0
		_skull.call("_update_grenade_cast", 0.23)
		_clear_shots()
	var unique: Dictionary = {}
	var near_center: bool = false
	var near_edge: bool = false
	for index: int in range(centers.size()):
		unique[centers[index].snapped(Vector2(0.001, 0.001))] = true
		near_center = near_center or distances[index] < 6.0
		near_edge = near_edge or distances[index] > 10.0
	_check(unique.size() > 80 and near_center and near_edge, "五榴弹在圆盘内随机分布而非固定圆环或固定偏移")
	_check(actual_overlap, "五枚真实32px爆炸覆盖范围允许重合")
	var enemy: Node2D = (load("res://resources/enemies/reunion/enemy_reunion_rioter_elite.tscn") as PackedScene).instantiate() as Node2D
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = Vector2(120, 104)
	enemy.set("current_hp", 30.0)
	_skull.set("grenade_aim", enemy.global_position)
	_skull.call("_update_auto_grenades", 1.0)
	_check(float(_skull.get("_grenade_cast_left")) > 0.0, "重合爆炸测试自动生成强化五榴弹")
	_skull.call("_update_grenade_cast", 0.18)
	var health: float = float(_skull.get("current_hp"))
	var shield: int = int(_skull.get("shield_cells"))
	for shot: Node in _shots:
		_check(is_equal_approx(float(shot.get("damage")), 4.0), "强化五榴弹单枚面板(8+0)×0.5=4")
		_check(is_equal_approx(float(shot.get("defense_scale")), 1.0), "未持穿甲弹的榴弹遵守全额防御")
		shot.call("_detonate")
	_check(is_equal_approx(float(enemy.get("current_hp")), 15.0), "同一装甲敌人被五枚重合爆炸各扣3点合计15点")
	_check(is_equal_approx(float(_skull.get("current_hp")), health) and int(_skull.get("shield_cells")) == shield, "强化重合爆炸仍无友伤")
	enemy.queue_free()
	await process_frame
	_shots.clear()
	_skull.call("_update_grenade_cast", 0.23)
	_skull.set("grenade_aim", Vector2(-1000, -1000))
	_skull.call("_update_auto_grenades", 1.0)
	_skull.call("_update_grenade_cast", 0.5)
	_check(_shots.is_empty() and int(_skull.get("grenade_charges")) == -1, "非法自动中心不发炮且无限弹药保持")
	var ground: TileMapLayer = _skull.call("_get_ground_layer") as TileMapLayer
	var boundary: Vector2 = Vector2(INF, INF)
	if ground != null:
		for cell: Vector2i in ground.get_used_cells():
			var center: Vector2 = ground.to_global(ground.map_to_local(cell))
			if not bool(_skull.call("_valid_grenade_floor", center)):
				continue
			for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				if not bool(_skull.call("_valid_grenade_floor", center + direction * 12.0)):
					boundary = center
					break
			if boundary.is_finite():
				break
	_check(boundary.is_finite(), "找到真实墙边合法中心用于随机落点重采样")
	if boundary.is_finite():
		for round_index: int in range(8):
			_skull.set("grenade_aim", boundary)
			_skull.call("_update_auto_grenades", 1.0)
			_check(float(_skull.get("_grenade_cast_left")) > 0.0, "墙边自动炮击可施放")
			_skull.call("_update_grenade_cast", 0.18)
			_check(_shots.size() == 5, "墙边重采样/回落仍产生五枚")
			for shot: Node in _shots:
				var point: Vector2 = shot.get("global_position")
				_check(bool(_skull.call("_valid_grenade_floor", point)) and point.distance_to(boundary) <= 12.01, "墙边随机无非法落点且仍在12px内")
			_skull.call("_update_grenade_cast", 0.23)
			_clear_shots()
	_skull.set("grenade_aim", Vector2(120, 104))
	_skull.call("_update_auto_grenades", 1.0)
	_check(float(_skull.get("_grenade_cast_left")) > 0.0, "倒地取消测试先开始自动朝天动作")
	_skull.call("force_down")
	_skull.call("_update_auto_grenades", 1.0)
	_skull.call("_update_grenade_cast", 1.0)
	_check(_shots.is_empty() and is_zero_approx(float(_skull.get("_grenade_cast_left"))), "抬炮中倒地取消尚未发出的天降榴弹")
	await process_frame

## 真实physics无E持续炮击，主控切换、重复强化和退出无限弹药。
func _test_auto_physics() -> void:
	_reset()
	_skull.set("is_elevated", true)
	_skull.set("grenade_aim", Vector2(120, 104))
	_skull.set("form_buff_time_left", 60.0)
	_skull.call("_physics_process", 0.0)
	_check(bool(_skull.get("_infinite_grenades")) and int(_skull.get("grenade_charges")) == -1, "真实physics进入高台强化无限弹药")
	_check(str(_skull.call("get_grenade_stock_text")) == "∞", "真实physics无限弹药文字供HUD复用")
	_check(float(_skull.get("_grenade_cast_left")) > 0.0 and _shots.is_empty(), "真实physics首轮即时抬炮但不提前生弹")
	for frame: int in range(205):
		if frame == 75:
			_skull.set("is_controlled", true)
		if frame == 150:
			_skull.set("is_controlled", false)
		if frame % 30 == 0:
			_check(not bool(_skull.call("request_grenade")), "无限炮击期间E忽略不追加轮次")
		_skull.call("_physics_process", 0.016)
	_check(_shots.size() == 20, "3.28秒真实physics不按E自动完成四轮共20枚")
	_check(int(_skull.get("grenade_charges")) == -1, "自动多轮及主控切换保持无限弹药")
	for shot: Node in _shots:
		_check(bool(shot.get("from_sky")), "真实physics持续生成的都是天降榴弹")
	_clear_shots()
	_skull.call("_update_grenade_cast", 0.5)
	var next_before: float = float(_skull.get("_auto_grenade_left"))
	_skull.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	_skull.call("_update_auto_grenades", 0.0)
	_check(is_equal_approx(float(_skull.get("_auto_grenade_left")), next_before) and is_zero_approx(float(_skull.get("_grenade_cast_left"))), "重复拾取强化不重置定时/不即时追加炮击")
	_skull.set("form_buff_time_left", 0.0)
	_skull.call("_update_auto_grenades", 0.0)
	_check(not bool(_skull.get("_infinite_grenades")) and int(_skull.get("grenade_charges")) == 3, "强化结束退出无限弹药并恢复三枚")
	_check(str(_skull.call("get_grenade_stock_text")) == "3/3" and is_zero_approx(float(_skull.get("grenade_recharge"))), "强化结束HUD恢复三枚且充能进度归零")
	_skull.call("_physics_process", 1.25)
	_check(_shots.is_empty(), "强化结束后不再自动发炮")
	_skull.set("form_buff_time_left", 60.0)
	_skull.call("_update_auto_grenades", 0.0)
	_check(int(_skull.get("grenade_charges")) == -1, "再次进入高台强化恢复无限")
	_skull.call("_update_grenade_cast", 0.4)
	_clear_shots()
	_skull.set("is_elevated", false)
	_skull.call("_update_auto_grenades", 0.0)
	_check(not bool(_skull.get("_infinite_grenades")) and int(_skull.get("grenade_charges")) == 3 and is_zero_approx(float(_skull.get("grenade_recharge"))), "下台退出无限弹药并恢复三枚/零充能进度")
	_check(str(_skull.call("get_grenade_stock_text")) == "3/3", "地面强化弹药HUD显示有限三枚")
	_skull.call("_fire_bullets", Vector2.RIGHT)
	_check(_shots.size() == 3, "下台后强化地面仍保留三枚飞行普攻榴弹")
	for shot: Node in _shots:
		_check(not bool(shot.get("from_sky")), "地面强化普攻恢复沿枪口飞行")
	_clear_shots()
	_skull.set("is_elevated", true)
	_skull.set("grenade_aim", Vector2(-1000, -1000))
	_skull.call("_update_auto_grenades", 0.0)
	for frame: int in range(100):
		_skull.call("_physics_process", 0.016)
	_check(_shots.is_empty() and str(_skull.call("get_grenade_stock_text")) == "∞", "无效准心真实physics不自动生弹但仍无限")
	_skull.set("grenade_aim", Vector2(120, 104))
	for frame: int in range(80):
		_skull.call("_physics_process", 0.016)
	_check(_shots.size() >= 5, "准心回到合法地面后自动炮击继续")
	_clear_shots()
	_skull.call("force_down")
	for frame: int in range(80):
		_skull.call("_physics_process", 0.016)
	_check(_shots.is_empty() and not bool(_skull.get("_infinite_grenades")), "倒地终止无限状态及后续自动轮次")
	await process_frame

## 榴弹实际爆炸穿甲、半径、单次结算和无友伤。
func _test_explosion() -> void:
	_reset()
	var enemy: Node2D = (load("res://resources/enemies/reunion/enemy_reunion_rioter_elite.tscn") as PackedScene).instantiate() as Node2D
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = Vector2(180, 104)
	enemy.set("current_hp", 20.0)
	_check(float(enemy.call("get_defense")) >= 1.0, "使用真实防御敌人验证穿甲")
	_skull.set("global_position", enemy.global_position)
	var hp: float = float(_skull.get("current_hp"))
	var shield: int = int(_skull.get("shield_cells"))
	var grenade: Node2D = load("res://scene/effects/skull_grenade.gd").new() as Node2D
	grenade.set("source", _skull)
	grenade.set("damage", 3.0)
	grenade.set("from_sky", true)
	_room.add_child(grenade)
	grenade.global_position = enemy.global_position
	await physics_frame
	grenade.call("_detonate")
	_check(is_equal_approx(float(enemy.get("current_hp")), 18.0), "榴弹遵守真实敌人防御：20−(3−1)=18")
	grenade.call("_detonate")
	_check(is_equal_approx(float(enemy.get("current_hp")), 18.0), "同枚榴弹只结算一次")
	enemy.set("current_hp", 20.0)
	var pierce_grenade: Node2D = load("res://scene/effects/skull_grenade.gd").new() as Node2D
	pierce_grenade.set("source", _skull)
	pierce_grenade.set("damage", 3.0)
	pierce_grenade.set("defense_scale", 0.5)
	pierce_grenade.set("from_sky", true)
	_room.add_child(pierce_grenade)
	pierce_grenade.global_position = enemy.global_position
	await physics_frame
	pierce_grenade.call("_detonate")
	_check(is_equal_approx(float(enemy.get("current_hp")), 17.5), "穿甲弹只无视一半防御：20−(3−0.5)=17.5")
	_check(float(_skull.get("current_hp")) == hp and int(_skull.get("shield_cells")) == shield, "同位置友方无生命或护盾损伤")
	pierce_grenade.queue_free()
	enemy.queue_free()
	await process_frame
	_shots.clear()

## 穿甲弹改为"无视50%防御"：不再穿透，子弹/刺刀/榴弹走同一套 defense_scale。
func _test_armor_pierce() -> void:
	_reset()
	_skull.set("bullet_pierce", 0)
	_check(is_equal_approx(float(_skull.call("get_damage_scale")), 0.5), "碎骨统一伤害倍率0.5")
	_check(is_equal_approx(float(_skull.call("get_defense_scale")), 1.0), "未持穿甲弹遵守全额防御")
	_skull.set("bullet_pierce", 3)
	_check(is_equal_approx(float(_skull.call("get_defense_scale")), 0.5), "穿甲弹无视一半防御")
	_check(is_equal_approx(float(_skull.call("get_attack_damage")), 2.5), "穿甲弹不改变面板伤害")
	_clear_shots()
	_skull.call("_fire_bullets", Vector2.RIGHT)
	_check(_shots.size() == 3, "持穿甲弹仍发射三枚枪弹")
	var marked: int = 0
	for shot: Node in _shots:
		if int(shot.get("pierce_remaining")) == 0 and is_equal_approx(float(shot.get("defense_scale")), 0.5):
			marked += 1
	_check(_shots.size() > 0 and marked == _shots.size(), "穿甲弹枪弹不再穿透但携带半防标记")
	_clear_shots()
	_skull.set("bullet_pierce", 0)

## Q环切与两人倒地仍可由第三人救援。
func _test_team() -> void:
	_reset()
	_room.call("switch_control")
	_room.call("switch_control")
	_check(bool(_skull.get("is_controlled")), "Q两次切到第三名碎骨")
	_room.call("switch_control")
	_check(bool((_members[0] as Node).get("is_controlled")), "Q三次回到W")
	(_members[0] as Node).call("force_down")
	(_members[1] as Node).call("force_down")
	_check(not bool(_room.get("failed")), "两人倒地第三人存活不失败")
	_check(bool(_skull.get("is_controlled")), "自动将主控交给碎骨")
	_skull.set("global_position", Vector2(104, 104))
	_skull.set("velocity", Vector2.ZERO)
	(_members[0] as Node).set("global_position", Vector2(96, 104))
	(_members[1] as Node).set("global_position", Vector2(128, 104))
	_room.call("_update_rescue", 3.6)
	_check(not bool((_members[0] as Node).get("is_downed")), "碎骨可救援倒地W")
	_check(is_equal_approx(float((_members[0] as Node).get("current_hp")), 1.0), "救援恢复1HP")

## 清理音乐与节点，输出可信断言数量和退出码。
func _finish() -> void:
	_clear_shots()
	if is_instance_valid(_room):
		_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.2).timeout
	print("SKULL_ACTOR_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)