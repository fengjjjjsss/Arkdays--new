## ===== 双人原型真实节点回归：延迟编译避免autoload预编译依赖 =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node = null
var _w: Node = null
var _k: Node = null

## autoload进入树后加载场景。
func _initialize() -> void:
	call_deferred("_run")

## 记录实际断言，失败不会被进程退出码掩盖。
func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("SQUAD_CHECK_FAIL: " + message)

## 冻结独立AI与角色，允许精确推进状态而保留真实物理世界。
func _freeze() -> void:
	for member: Node in _room.get("members"):
		member.set_physics_process(false)
	for node: Node in _room.get("_ais"):
		node.set_physics_process(false)
	_w.set("ai_move_input", Vector2.ZERO)
	_k.set("ai_move_input", Vector2.ZERO)
	_w.set("ai_shoot_input", Vector2.ZERO)
	_k.set("ai_shoot_input", Vector2.ZERO)

## 恢复两名角色状态，清除所有输入与战斗。
func _reset() -> void:
	_room.call("reset_room")
	_freeze()
	_room.set_process(false)
	_room.set_physics_process(false)

## 运行真实角色的切换、逐格储能、伤害保护与救援。
func _run() -> void:
	await process_frame
	var packed: PackedScene = load("res://scene/squad_test.tscn") as PackedScene
	if packed == null:
		_check(false, "测试场景可载入")
		await _finish()
		return
	_room = packed.instantiate()
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	var members: Array = _room.get("members")
	_check(members.size() == 2, "存在两名成员")
	if members.size() != 2:
		await _finish()
		return
	_w = members[0]
	_k = members[1]
	_reset()
	_check(_w.get("role_id") == "w" and _k.get("role_id") == "kingslayer", "W与弑君者角色身份")
	_check(_w.get("current_hp") == 3 and _k.get("current_hp") == 4, "分别3与4点生命")
	_w.set("current_hp", 2)
	_k.set("current_hp", 3)
	_room.call("switch_control")
	_check(not _w.get("is_controlled") and _k.get("is_controlled"), "切换只保留一个主控")
	_check(_w.get("current_hp") == 2 and _k.get("current_hp") == 3, "切换保留各自生命")
	_check(_room.call("get_partner", _w) == _k, "队友查询返回另一成员")
	_check(not _w.call("request_dodge", Vector2.RIGHT), "W方向键仍为射击")
	_check(is_equal_approx(float(_k.get("melee_range")), 36.0), "普通匕首半径36px")
	_check(is_equal_approx(float(_k.get("sprint_range")), 51.2), "强化匕首半径51.2px")
	_test_animation_resources()
	_test_animation_continuity()
	await _test_dodge()
	await _test_melee()
	await _test_down_and_rescue()
	_test_rescue_retention()
	await _test_live_ai()
	await _test_ai_spacing_and_threat()
	await _test_telegraph_avoidance()
	await _finish()

## 实际角色引用的每组动画均有可用128px透明帧（64px本体），倒地最终为静态。
func _test_animation_resources() -> void:
	var frames: SpriteFrames = (_k.get_node("BodySprite") as AnimatedSprite2D).sprite_frames
	for prefix: String in ["normal", "attack", "dodge", "sprint", "sprint_dodge"]:
		for facing: String in ["up", "down", "left", "right"]:
			var animation: StringName = StringName("%s_%s" % [prefix, facing])
			_check(frames.has_animation(animation) and frames.get_frame_count(animation) >= 4, "弑君者动作完整：" + animation)
			if frames.has_animation(animation):
				for index: int in range(frames.get_frame_count(animation)):
					var texture: Texture2D = frames.get_frame_texture(animation, index)
					_check(texture != null and texture.get_width() == 128 and texture.get_height() == 128, "动作引用真实128px格：" + animation)
	for member: Node in [_w, _k]:
		var body_frames: SpriteFrames = (member.get_node("BodySprite") as AnimatedSprite2D).sprite_frames
		_check(body_frames.has_animation(&"down") and body_frames.get_frame_count(&"down") >= 4 and not body_frames.get_animation_loop(&"down"), "%s倒地过渡为完整非循环动画" % member.get("display_name"))
		_check(body_frames.has_animation(&"downed") and body_frames.get_frame_count(&"downed") == 1 and not body_frames.get_animation_loop(&"downed"), "%s倒地贴图为单帧静态" % member.get("display_name"))

## 普通和强化储能、伤害保护、位移时间与实际墙截停。
func _test_dodge() -> void:
	_reset()
	_k.set("global_position", Vector2(112, 104))
	_check(_k.call("request_dodge", Vector2.RIGHT), "普通闪避消耗第一格")
	_check(_k.get("dodge_charges") == 1, "第一格消耗")
	_check(is_equal_approx(float(_k.get("dodge_time_left")), 0.4), "普通闪避位移0.4秒")
	_k.call("take_damage", 1)
	_check(_k.get("current_hp") == 4, "普通闪避免疫伤害")
	_k.set("dodge_time_left", 0.0)
	_check(_k.call("request_dodge", Vector2.LEFT), "第二格可使用")
	_k.set("dodge_time_left", 0.0)
	_check(not _k.call("request_dodge", Vector2.RIGHT), "空储能不能闪避")
	_k.call("_update_recharge", 1.99)
	_check(_k.get("dodge_charges") == 0, "第一格不提前充好")
	_k.call("_update_recharge", 0.02)
	_check(_k.get("dodge_charges") == 1, "2秒仅补一格")
	_k.call("_update_recharge", 2.0)
	_check(_k.get("dodge_charges") == 2, "4秒补满两格")
	_k.call("reset_member")
	_k.call("activate_sprint", 6.0)
	_check(_k.call("request_dodge", Vector2.UP), "强化闪避")
	_check(is_equal_approx(float(_k.get("dodge_time_left")), 0.25), "强化为短位移")
	_check(is_equal_approx(float(_k.get("dodge_protection_left")), 0.8), "强化保护0.8秒")
	_k.call("_physics_process", 0.3)
	_check(float(_k.get("dodge_time_left")) == 0.0 and float(_k.get("dodge_protection_left")) > 0.0, "短位移后余雾仍保护")
	_k.call("take_damage", 1)
	_check(_k.get("current_hp") == 4, "余雾免疫伤害")
	_k.call("_update_recharge", 0.71)
	_check(_k.get("dodge_charges") == 2, "强化1秒补一格")
	_k.call("reset_member")
	_k.set("global_position", Vector2(24, 24))
	await physics_frame
	_k.call("request_dodge", Vector2.LEFT)
	for frame: int in range(25):
		await physics_frame
		_k.call("_physics_process", 1.0 / 60.0)
	_check(_k.get("global_position").x >= 20.0, "实际外墙截停闪避")
	_check(_k.get("global_position").x < 24.0, "顶墙前确实产生位移")
	_k.call("reset_member")
	_k.set("global_position", Vector2(80, 24))
	await physics_frame
	_k.call("request_dodge", Vector2.RIGHT)
	for frame: int in range(25):
		await physics_frame
		_k.call("_physics_process", 1.0 / 60.0)
	_check(absf(_k.get("global_position").x - 128.0) <= 1.0, "空旷走廊普通闪避总距离48px")
	_k.call("reset_member")
	_k.set("global_position", Vector2(112, 104))
	var config: Resource = load("res://resources/pickups/pickup_spiral.tres")
	_check(_k.call("apply_pickup", config), "弑君者接收螺旋道具")
	_check(float(_k.get("sprint_time_left")) > 0.0, "螺旋触发冲刺形态")
	_k.call("_physics_process", 6.1)
	_check(float(_k.get("sprint_time_left")) == 0.0, "冲刺形态按时结束")

## 使用真实Enemy验证一刀只命中一次、扇形、穿墙与取消。
func _test_melee() -> void:
	_reset()
	_k.set("global_position", Vector2(112, 104))
	var enemy_scene: PackedScene = load("res://resources/enemies/common/enemy.tscn") as PackedScene
	var targets: Array[Node] = []
	for point: Vector2 in [Vector2(128, 104), Vector2(112, 124), Vector2(88, 104)]:
		var enemy: Node = enemy_scene.instantiate()
		enemy.set("config", load("res://resources/enemies/common/enemy_fast.tres"))
		_room.add_child(enemy)
		enemy.set("global_position", point)
		enemy.set_physics_process(false)
		enemy.set("current_hp", 20)
		enemy.set("max_hp", 20)
		enemy.get_node("ToachDamageArea").set("monitoring", false)
		targets.append(enemy)
	await physics_frame
	_k.set("_attack_dir", Vector2.RIGHT)
	_k.set("_attack_elapsed", 0.0)
	_k.set("_attack_hit", false)
	_k.call("_update_melee", 0.15)
	_check(targets[0].get("current_hp") == 18, "正面匕首伤害2")
	_check(targets[1].get("current_hp") == 20, "100度扇形不命中侧面")
	_check(targets[2].get("current_hp") == 20, "背面不被命中")
	_k.call("_update_melee", 0.1)
	_check(targets[0].get("current_hp") == 18, "同一刀不重复命中")
	_k.set("ai_move_input", Vector2.LEFT)
	var before_move: Vector2 = _k.get("global_position")
	await physics_frame
	_k.call("_physics_process", 0.05)
	_check(_k.get("global_position").distance_to(before_move) > 0.1, "挥刀动画中仍然可以移动")
	_k.set("ai_move_input", Vector2.ZERO)
	_k.set("_attack_elapsed", 0.0)
	_k.set("_attack_hit", false)
	_k.call("request_dodge", Vector2.UP)
	_check(float(_k.get("_attack_elapsed")) < 0.0, "闪避取消待结算挥刀")
	_k.call("_physics_process", 0.05)
	_check(targets[0].get("current_hp") == 18, "闪避过程中不挥刀")
	_k.set("global_position", Vector2(40, 72))
	targets[0].set("global_position", Vector2(72, 72))
	await physics_frame
	_check(not _k.call("_has_line_to", Vector2(72, 72)), "真实地图内墙挡住匕首射线")
	_k.set("dodge_time_left", 0.0)
	_k.set("_attack_elapsed", -1.0)
	_k.set("_attack_cooldown", 0.0)
	targets[0].set("current_hp", 20)
	_k.call("_update_melee", 0.0)
	_check(float(_k.get("_attack_elapsed")) >= 0.0, "真实内墙后敌人也触发自动起刀")
	_k.call("_update_melee", 0.15)
	_check(targets[0].get("current_hp") == 18, "普通匕首实际穿墙命中")
	_k.call("activate_sprint")
	_k.set("_attack_dir", Vector2.RIGHT)
	_k.call("_resolve_slash")
	_check(targets[0].get("current_hp") == 15, "强化匕首实际穿墙命中")
	_k.set("sprint_time_left", 0.0)
	_k.set("attack_override", 1)
	targets[0].set("current_hp", 20)
	_k.call("_resolve_slash")
	_check(targets[0].get("current_hp") == 18, "360度刀圈实际穿墙命中")
	_k.set("attack_override", 2)
	targets[0].set("global_position", Vector2(104, 72))
	targets[0].set("current_hp", 20)
	_k.call("_resolve_slash")
	_check(targets[0].get("current_hp") == 17, "双倍突刺实际穿墙命中")
	_k.set("attack_override", 0)
	var effects: Node = _k.get("_effects")
	_check((effects.call("_slash_point", Vector2.RIGHT, 36.0) as Vector2).is_equal_approx(Vector2(36, 0)), "刀光完整长度不再被真实内墙截断")
	var overlay: Node2D = effects.get_node("SlashOverlay") as Node2D
	_check(overlay.z_index == PixelFxLayer.STRIKE_Z and overlay.z_index < 7 and not overlay.z_as_relative and (effects as Node2D).z_index == 0, "仅独立刀光层在障碍上方，黑雾残影留在原层")
	_k.set("global_position", Vector2(96, 104))
	_k.set("sprint_time_left", 0.0)
	## 弑君者按敌人身体圆判定：刀长之外再放宽身体半径与擦中容差。
	var reach: float = float(_k.call("_melee_body_reach", targets[1]))
	_check(reach > 4.0, "弑君者刀扇计入敌人身体半径：%.1fpx" % reach)
	targets[0].set("global_position", Vector2(131.9 + reach, 104))
	targets[1].set("global_position", Vector2(132.1 + reach, 104))
	targets[0].set("current_hp", 20)
	targets[1].set("current_hp", 20)
	await physics_frame
	_k.set("_attack_dir", Vector2.RIGHT)
	_k.call("_resolve_slash")
	_check(targets[0].get("current_hp") == 18, "普通刀长外身体边缘仍命中")
	_check(targets[1].get("current_hp") == 20, "普通身体完全在刀长外不命中")
	_k.call("activate_sprint")
	targets[0].set("global_position", Vector2(147.1 + reach, 104))
	targets[1].set("global_position", Vector2(147.3 + reach, 104))
	targets[0].set("current_hp", 20)
	targets[1].set("current_hp", 20)
	await physics_frame
	_k.call("_resolve_slash")
	_check(targets[0].get("current_hp") == 17, "强化刀长外身体边缘伤害3")
	_check(targets[1].get("current_hp") == 20, "强化身体完全在刀长外不命中")
	for enemy: Node in targets:
		enemy.queue_free()
	await process_frame

## 倒地过滤、自动切主控、静止救援与清房恢复。
func _test_down_and_rescue() -> void:
	_reset()
	_k.call("force_down")
	_k.call("take_damage", 100)
	_check(_k.get("current_hp") == 0 and _k.get("is_downed"), "倒地不再受到伤害")
	_check(not _k.call("request_dodge", Vector2.RIGHT), "倒地不能闪避")
	_check(not _k.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres")), "倒地不能拾取形态道具")
	_k.call("revive")
	_check(_k.get("current_hp") == 1 and not _k.get("is_downed"), "复活只有1滴血")
	_check(_k.get("is_invincible"), "复活短暂保护")
	_reset()
	_room.call("switch_control")
	_k.call("force_down")
	_check(_w.get("is_controlled") and not _k.get("is_controlled"), "主控倒地自动切幸存者")
	_w.set("global_position", Vector2(112, 104))
	_k.set("global_position", Vector2(128, 104))
	_w.set("velocity", Vector2.ZERO)
	_room.call("_update_rescue", 0.7)
	_check(float(_room.get("rescue_progress")) > 0.0, "救援开始积累进度")
	_w.set("velocity", Vector2(12, 0))
	_w.set("dodge_time_left", 0.2)
	_room.call("_update_rescue", 0.1)
	_check(is_equal_approx(float(_room.get("rescue_progress")), 0.8), "移动与翻滚中仍持续救援")
	_w.set("dodge_time_left", 0.0)
	_w.set("velocity", Vector2.ZERO)
	_room.set_process(true)
	_room.set_physics_process(true)
	await create_timer(3.0).timeout
	_room.set_process(false)
	_room.set_physics_process(false)
	_check(not _k.get("is_downed") and _k.get("current_hp") == 1, "续接进度累计3.5秒完成1HP救援")
	_reset()
	_room.call("spawn_encounter")
	_k.call("force_down")
	_room.call("clear_encounter")
	await process_frame
	await physics_frame
	_room.set_process(true)
	_room.set_physics_process(true)
	await create_timer(0.1).timeout
	_check(not _k.get("is_downed") and _k.get("current_hp") == 1, "清房自动1HP复活")
	_check((_room.get("_rescue_states") as Dictionary).is_empty(), "清房复活清理救援状态")
	_room.set_process(false)
	_room.set_physics_process(false)
	_reset()
	_w.call("force_down")
	_k.call("force_down")
	_check(_w.get("is_downed") and _k.get("is_downed"), "双方倒地状态保留")
	_check(_room.get("failed"), "双倒触发队伍失败")
	_check(not _w.get("is_controlled") and not _k.get("is_controlled"), "双倒没有虚假主控")

## 多帧宽限、阈值穿越和返回续救按实际manager时钟计算。
func _test_rescue_retention() -> void:
	_reset()
	_k.call("force_down")
	_w.set("global_position", Vector2(112, 104))
	_k.set("global_position", Vector2(128, 104))
	_w.set("velocity", Vector2.ZERO)
	_room.call("_update_rescue", 1.4)
	_check(is_equal_approx(float(_room.get("rescue_progress")), 1.4), "首次救援按秒累计")
	_w.set("global_position", Vector2(40, 104))
	for step: int in range(10):
		_room.call("_update_rescue", 0.199)
	_check(is_equal_approx(float(_room.get("rescue_progress")), 1.4), "中断1.99秒跨帧完整保留")
	_room.call("_update_rescue", 0.02)
	_check(absf(float(_room.get("rescue_progress")) - 1.393) < 0.0001, "跨过2秒阈值只衰减多出的0.01秒")
	for step: int in range(5):
		_room.call("_update_rescue", 0.1)
	_check(absf(float(_room.get("rescue_progress")) - 1.043) < 0.0001, "宽限后按最大进度20%每秒连续衰减")
	_w.set("global_position", Vector2(112, 104))
	_room.call("_update_rescue", 0.8)
	_check(absf(float(_room.get("rescue_progress")) - 1.843) < 0.0001, "返回继续已有进度并填满第一段")
	_w.set("global_position", Vector2(40, 104))
	_room.call("_update_rescue", 1.8)
	_check(absf(float(_room.get("rescue_progress")) - 1.843) < 0.0001, "返回救援重置离开宽限计时")
	_room.call("_update_rescue", 0.4)
	_check(absf(float(_room.get("rescue_progress")) - 1.75) < 0.0001, "衰减止于已完成第一段末端")
	_room.call("_update_rescue", 10.0)
	_check(absf(float(_room.get("rescue_progress")) - 1.75) < 0.0001, "已完成段不会被长时间离开扣回")
	_w.set("global_position", Vector2(112, 104))
	_room.call("_update_rescue", 1.0)
	_k.call("revive")
	_w.call("force_down")
	_k.set("velocity", Vector2.ZERO)
	_room.call("_update_rescue", 0.2)
	_check(absf(float(_room.get("rescue_progress")) - 0.2) < 0.0001, "另一成员倒地使用独立进度")
	_w.call("revive")
	_k.call("force_down")
	_w.set("velocity", Vector2.ZERO)
	_room.call("_update_rescue", 0.1)
	_check(absf(float(_room.get("rescue_progress")) - 0.1) < 0.0001, "新一轮倒地不继承上次救援")
	_test_rescue_bar()
	_reset()
	_check(float(_room.get("rescue_progress")) == 0.0, "重置清理救援进度")
	_check((_room.get("_rescue_states") as Dictionary).is_empty(), "重置清理每名队员的进度和离开计时")

## 比较实际倒地图alpha范围与共用读条几何，不只检查硬编码常量。
func _test_rescue_bar() -> void:
	_check(_room.has_method("_rescue_bar_rect"), "读条绘制与检测共用实际几何")
	if not _room.has_method("_rescue_bar_rect"):
		return
	for member: Node in [_w, _k]:
		var sprite: AnimatedSprite2D = member.get_node("BodySprite") as AnimatedSprite2D
		var image: Image = sprite.sprite_frames.get_frame_texture(&"downed", 0).get_image()
		var left: int = image.get_width()
		var right: int = 0
		var bottom: int = 0
		for y: int in range(image.get_height()):
			for x: int in range(image.get_width()):
				if image.get_pixel(x, y).a > 0.1:
					left = mini(left, x)
					right = maxi(right, x + 1)
					bottom = maxi(bottom, y + 1)
		var actor: Node2D = member as Node2D
		var bar: Rect2 = _room.call("_rescue_bar_rect", member)
		var visible_width: float = (right - left) * absf(sprite.scale.x)
		var visible_bottom: float = actor.position.y + sprite.position.y + (bottom - image.get_height() * 0.5 + sprite.offset.y) * sprite.scale.y
		_check(bar.size.x > visible_width, "%s救援条宽于可见身体" % member.get("display_name"))
		_check(bar.position.y > visible_bottom, "%s救援条位于身体下方" % member.get("display_name"))

## 不手动推进角色，真实AI穿过地图墙间通路救援、近战清敌和拾取。
func _test_live_ai() -> void:
	_reset()
	var ais: Array = _room.get("_ais")
	_w.set("global_position", Vector2(112, 104))
	_k.set("global_position", Vector2(200, 24))
	_w.call("force_down")
	_k.set("is_controlled", false)
	_k.set_physics_process(true)
	(ais[1] as Node).set_physics_process(true)
	_room.set_physics_process(true)
	var elapsed: float = 0.0
	while bool(_w.get("is_downed")) and elapsed < 12.0:
		await physics_frame
		elapsed += 1.0 / 60.0
	_check(not _w.get("is_downed") and _w.get("current_hp") == 1, "实际AI从外环绕墙完成救援")
	print("SQUAD_AI_RESCUE: elapsed=%.2fs helper=%s" % [elapsed, _k.get("global_position")])
	_reset()
	_k.set("global_position", Vector2(128, 104))
	var enemy: Node = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate()
	var config: Resource = enemy.get("config").duplicate()
	config.set("pickup_drop_chance", 0.0)
	enemy.set("config", config)
	_room.add_child(enemy)
	enemy.set("global_position", Vector2(144, 104))
	enemy.set_physics_process(false)
	enemy.get_node("ToachDamageArea").set("monitoring", false)
	_k.set_physics_process(true)
	(ais[1] as Node).set_physics_process(true)
	elapsed = 0.0
	while is_instance_valid(enemy) and not bool(enemy.get("is_dead")) and elapsed < 3.0:
		await physics_frame
		elapsed += 1.0 / 60.0
	_check(not is_instance_valid(enemy) or bool(enemy.get("is_dead")), "实际AI接近并自动挥刀清敌")
	_reset()
	await process_frame
	_room.call("switch_control")
	_room.call("spawn_spiral")
	var pickups: Array[Node] = get_nodes_in_group(&"pickup")
	_check(pickups.size() == 1, "训练按钮生成真实螺旋道具")
	_k.set("global_position", Vector2(80, 104))
	_k.set("is_controlled", false)
	if not pickups.is_empty():
		(pickups[0] as Node2D).global_position = Vector2(144, 136)
	_k.set_physics_process(true)
	(ais[1] as Node).set_physics_process(true)
	elapsed = 0.0
	while float(_k.get("sprint_time_left")) <= 0.0 and elapsed < 3.0:
		await physics_frame
		elapsed += 1.0 / 60.0
	_check(float(_k.get("sprint_time_left")) > 0.0, "实际AI接近并拾取状态强化道具")
	_check("状态强化" in str(load("res://resources/pickups/pickup_spiral.tres").get("display_name")), "兼容螺旋配置使用状态强化新显示名")
	_reset()

## 使用真实敌人、AI与子弹观察站位、空场克制及闪避后接刀。
func _test_ai_spacing_and_threat() -> void:
	_reset()
	await process_frame
	var ais: Array = _room.get("_ais")
	var ai: Node = ais[1] as Node
	_check(ai.get_script().resource_path.ends_with("kingslayer_ai.gd"), "弑君者使用独立近战AI组件")
	_k.set("global_position", Vector2(112, 104))
	_k.set_physics_process(true)
	ai.set_physics_process(true)
	var least_charge: int = 2
	for frame: int in range(65):
		await physics_frame
		least_charge = mini(least_charge, int(_k.get("dodge_charges")))
	_check(least_charge == 2, "空场无威胁不消耗闪避")
	_reset()
	await process_frame
	_k.set("global_position", Vector2(104, 104))
	var enemy: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	var config: Resource = enemy.get("config").duplicate()
	config.set("pickup_drop_chance", 0.0)
	enemy.set("config", config)
	_room.add_child(enemy)
	enemy.position = Vector2(144, 104)
	enemy.set("current_hp", 200)
	enemy.set("max_hp", 200)
	enemy.set_physics_process(false)
	enemy.get_node("ToachDamageArea").set("monitoring", false)
	_k.set_physics_process(true)
	ai.set_physics_process(true)
	var minimum_distance: float = INF
	for frame: int in range(100):
		await physics_frame
		minimum_distance = minf(minimum_distance, (_k as Node2D).global_position.distance_to(enemy.global_position))
	var final_distance: float = (_k as Node2D).global_position.distance_to(enemy.global_position)
	_check(minimum_distance >= 20.0, "真实AI保持刀距，不冲撞敌人身体")
	_check(final_distance <= 36.5 and final_distance >= 20.0, "AI稳定在可攻击边缘")
	_check(int(enemy.get("current_hp")) < 200, "边缘站位实际匕首命中")
	print("SQUAD_AI_SPACING: minimum=%.2f final=%.2f hp=%d" % [minimum_distance, final_distance, enemy.get("current_hp")])
	enemy.queue_free()
	await process_frame
	_reset()
	await process_frame
	_k.set("global_position", Vector2(72, 104))
	enemy = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	enemy.set("config", config)
	_room.add_child(enemy)
	enemy.position = Vector2(152, 104)
	enemy.set("current_hp", 200)
	enemy.set("max_hp", 200)
	enemy.set_physics_process(false)
	enemy.get_node("ToachDamageArea").set("monitoring", false)
	_k.set_physics_process(true)
	ai.set_physics_process(true)
	var dash_count: int = 0
	var previously_dodging: bool = false
	for frame: int in range(80):
		await physics_frame
		var currently_dodging: bool = float(_k.get("dodge_time_left")) > 0.0
		if currently_dodging and not previously_dodging:
			dash_count += 1
		previously_dodging = currently_dodging
	_check(dash_count == 1, "AI从圈外仅突进一次，不连续空闪")
	_check(int(enemy.get("current_hp")) < 200, "AI突进落点能够接上真实挥刀")
	print("SQUAD_AI_OFFENSE: dashes=%d distance=%.2f hp=%d" % [dash_count, (_k as Node2D).global_position.distance_to(enemy.global_position), enemy.get("current_hp")])
	enemy.queue_free()
	await process_frame
	_reset()
	await process_frame
	_k.set("global_position", Vector2(112, 104))
	var bullet: Node2D = (load("res://scene/ranged_bullet.tscn") as PackedScene).instantiate() as Node2D
	bullet.set("direction", Vector2.LEFT)
	bullet.set("speed", 90.0)
	bullet.set("max_lifetime", 2.0)
	bullet.position = Vector2(144, 104)
	_room.add_child(bullet)
	_k.set_physics_process(true)
	ai.set_physics_process(true)
	var dodged: bool = false
	for frame: int in range(35):
		await physics_frame
		if int(_k.get("dodge_charges")) < 2:
			dodged = true
	_check(dodged, "真实来袭子弹促使AI闪避")
	_check(int(_k.get("current_hp")) == 4, "AI闪避避开子弹伤害")
	if is_instance_valid(bullet):
		bullet.queue_free()
	await process_frame
	_reset()

## 真实第二层预警的伤害、施法者存活和剩余时间决定最后一格避险。
func _test_telegraph_avoidance() -> void:
	var scenarios: Array[Dictionary] = [
		{"damage": 2, "source_dead": false, "expect_dodge": true},
		{"damage": 0, "source_dead": false, "expect_dodge": false},
		{"damage": 2, "source_dead": true, "expect_dodge": false},
	]
	for scenario: Dictionary in scenarios:
		_reset()
		await process_frame
		_k.set("global_position", Vector2(112, 104))
		_k.set("dodge_charges", 1)
		var source: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
		source.set("config", source.get("config").duplicate())
		_room.add_child(source)
		source.position = Vector2(200, 24)
		source.set("current_hp", 200)
		source.set("is_dead", scenario["source_dead"])
		source.set_physics_process(false)
		source.get_node("ToachDamageArea").set("monitoring", false)
		var hazard: Node2D = load("res://scene/floor2/floor2_telegraph.gd").new() as Node2D
		hazard.set("source", source)
		hazard.set("damage", scenario["damage"])
		hazard.set("blast_radius", 20.0)
		hazard.position = _k.get("global_position")
		_room.add_child(hazard)
		hazard.set("_remaining", 0.15)
		hazard.set_physics_process(false)
		var ai: Node = (_room.get("_ais") as Array)[1] as Node
		var landing_danger: float = float(ai.call("_position_danger", _k.get("global_position")))
		_check((landing_danger > 1.0) == bool(scenario["expect_dodge"]), "预警危险落点仅计有伤害且施法者存活：" + str(scenario))
		ai.set_physics_process(true)
		await physics_frame
		await process_frame
		ai.set_physics_process(false)
		var did_dodge: bool = int(_k.get("dodge_charges")) == 0 and float(_k.get("dodge_time_left")) > 0.0
		_check(did_dodge == bool(scenario["expect_dodge"]), "实际预警AI最后一格避险决策：" + str(scenario))
		_check(int(_k.get("current_hp")) == 4, "冻结预警时钟没有意外结算伤害")
		hazard.queue_free()
		source.queue_free()
		await process_frame
	_reset()

## 释放角色、停止音乐后退出；汇总必须包含真实断言数量。
func _finish() -> void:
	if is_instance_valid(_room):
		_room.queue_free()
	await process_frame
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	await create_timer(0.1).timeout
	print("SQUAD_PROTOTYPE_%s: checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)
## 真实SpriteFrames方向切换保留步相，显示防抖不修改8向实际攻击方向。
func _test_animation_continuity() -> void:
	for member: Node in [_w, _k]:
		var sprite: AnimatedSprite2D = member.get_node("BodySprite") as AnimatedSprite2D
		sprite.play(&"normal_right")
		sprite.set_frame_and_progress(1, 0.37)
		var original_count: int = sprite.sprite_frames.get_frame_count(&"normal_right")
		var original_phase: float = (float(sprite.frame) + sprite.frame_progress) / float(original_count)
		member.call("_sync_pose", &"normal_up", -1.0)
		var new_count: int = sprite.sprite_frames.get_frame_count(&"normal_up")
		var new_phase: float = (float(sprite.frame) + sprite.frame_progress) / float(new_count)
		_check(is_equal_approx(original_phase, new_phase), "%s方向切换保留真实帧和帧内步相" % member.get("display_name"))
		member.set("visual_facing", &"right")
		member.call("_update_visual_facing", 0.0, &"right", true)
		for frame: int in range(8):
			member.call("_update_visual_facing", 0.02, &"up" if frame % 2 == 0 else &"right", false)
		_check(member.get("visual_facing") == &"right", "%sAI跑步短时方向抖动不反复重启朝向" % member.get("display_name"))
		member.call("_update_visual_facing", 0.13, &"up", false)
		_check(member.get("visual_facing") == &"up", "%s持续新方向能及时转身" % member.get("display_name"))
		member.call("_update_visual_facing", 0.001, &"left", true)
		_check(member.get("visual_facing") == &"left", "%s真人和技能方向立即显示" % member.get("display_name"))
	_k.set("_attack_dir", Vector2(0.7071, -0.7071))
	_k.call("_update_visual_facing", 0.02, &"down", false)
	_check((_k.get("_attack_dir") as Vector2).is_equal_approx(Vector2(0.7071, -0.7071)), "显示朝向防抖不改变8方向攻击判定")