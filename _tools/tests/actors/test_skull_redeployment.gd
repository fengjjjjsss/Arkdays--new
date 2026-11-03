## ===== 碎骨·转进 I~III 专项：下台完成后的地面攻速窗口、真实换台令牌、单枚主动E强化与命中返还 =====
## 运行: godot --headless --path . --script res://_tools/tests/actors/test_skull_redeployment.gd
##
## 用三人训练场的真实 SkullActor、两座真实高台与 request_platform_toggle / request_grenade 入口；
## 碎骨按固定 delta 逐帧推进，榴弹与敌人按真实帧结算爆炸。不读写正式存档。
## 注意：--script 模式先于 autoload 编译本文件，所以角色/敌人一律用 Node + get/set/call 访问。
extends SceneTree

const STEP: float = 1.0 / 60.0 ## 固定帧长
const PROTECTED_SOURCE: String = "extends \"res://resources/enemies/common/enemy.gd\"\n\nvar protected_now: bool = false\n\nfunc is_centurion_invulnerable() -> bool:\n\treturn protected_now\n\nfunc _take_damage(amount: float, source: Player = null, damage_kind: StringName = &\"direct\", ignore_defense: bool = false, defense_scale: float = 1.0) -> void:\n\tif protected_now:\n\t\treturn\n\tsuper._take_damage(amount, source, damage_kind, ignore_defense, defense_scale)\n"

var _checks: int = 0
var _failures: int = 0
var _gs: Node = null
var _room: Node2D = null
var _skull: Node2D = null
var _members: Array = []
var _a: Node2D = null ## 高台A
var _b: Node2D = null ## 高台B
var _protected_script: GDScript = null

## autoload 就绪后载入训练场。
func _initialize() -> void:
	call_deferred("_run")

## 断言计数；失败用 push_error 让执行器识别。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("SKULL_REDEPLOY_FAIL: " + label)

## 停止房间、AI 与全部角色自动帧；其余队员挪远。
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	for actor: Node in _members:
		actor.set_physics_process(false)
		actor.set("ai_move_input", Vector2.ZERO)
		actor.set("ai_shoot_input", Vector2.ZERO)
		actor.set("is_controlled", false)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)
	for actor: Node in _members:
		if actor != _skull:
			(actor as Node2D).global_position = Vector2(-2000, -2000)
	_skull.set("ai_allow_melee", false)

## 训练场两座高台（按与原点距离排序固定 A/B）。
func _platforms() -> Array[Node2D]:
	var result: Array[Node2D] = []
	for node: Node in _room.find_children("*", "StaticBody2D", true, false):
		if node.has_method("try_mount"):
			result.append(node as Node2D)
	result.sort_custom(func(left: Node2D, right: Node2D) -> bool: return left.global_position.length() < right.global_position.length())
	return result

## 逐帧推进碎骨自身物理帧。
func _step(seconds: float) -> void:
	for frame: int in range(int(round(seconds / STEP))):
		_skull.call("_physics_process", STEP)

## 上一枚天降的抬炮/后坐期间正式入口会拒绝上下台：先推进到动作结束。
func _finish_cast() -> void:
	var left: float = float(_skull.get("_grenade_cast_left"))
	if left > 0.0:
		_step(left + 0.05)

## 走到指定高台旁并用正式入口登台，推进到过渡完成。
func _mount(target: Node2D) -> bool:
	_finish_cast()
	_skull.set("mount_cooldown", 0.0)
	_skull.set("_transition_left", 0.0)
	_skull.global_position = target.global_position + Vector2(0, 20)
	var ok: bool = bool(_skull.call("request_platform_toggle"))
	_step(0.32)
	return ok and bool(_skull.get("is_elevated")) and _skull.get("platform") == target

## 正式入口下台；complete=false 时停在过渡中。
func _dismount(complete: bool = true) -> bool:
	_finish_cast()
	_skull.set("mount_cooldown", 0.0)
	_skull.set("_transition_left", 0.0)
	var ok: bool = bool(_skull.call("request_platform_toggle"))
	if complete:
		_step(0.22)
	return ok and not bool(_skull.get("is_elevated"))

## 在当前高台附近找一个合法地面落点作为准心。
func _aim_valid() -> bool:
	for radius: float in [40.0, 56.0, 72.0, 90.0]:
		for index: int in range(16):
			var point: Vector2 = _skull.global_position + Vector2.RIGHT.rotated(TAU * float(index) / 16.0) * radius
			if bool(_skull.call("_valid_grenade_floor", point)):
				_skull.set("grenade_aim", point)
				return true
	return false

## 当前场上的碎骨榴弹。
func _grenades() -> Array[Node]:
	return get_nodes_in_group(&"skull_grenade")

## 主动E：起手→推进到天降发射，返回新出现的榴弹。
func _cast_e() -> Node:
	var before: Array[Node] = _grenades()
	if not bool(_skull.call("request_grenade")):
		return null
	_step(0.2)
	for grenade: Node in _grenades():
		if not before.has(grenade):
			return grenade
	return null

## 生成真实敌人（手动推进，不自行移动）。
func _spawn(point: Vector2, protected: bool = false) -> Node2D:
	var enemy: Node2D = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node2D
	if protected:
		var config: Resource = enemy.get("config") as Resource
		enemy.set_script(_protected_script)
		enemy.set("config", config)
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = point
	enemy.set("max_hp", 999)
	enemy.set("current_hp", 999.0)
	return enemy

## 等榴弹真实落地爆炸。
func _wait_explosion(grenade: Node) -> void:
	var waited: float = 0.0
	while is_instance_valid(grenade) and not grenade.is_queued_for_deletion() and waited < 2.0:
		await physics_frame
		waited += STEP
	await physics_frame

## 候选 effect_id。
func _ids(request: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for row: Variant in EffectPoolEngine.candidate_weights(request):
		result.append(str((row as Dictionary)["effect_id"]))
	return result

## 数据与资格。
func _data() -> void:
	_check(EffectCatalog.levels_of("sk_redeployment") == [1, 2, 3], "转进三级系列 sk_redeployment")
	_check(int(EffectCatalog.rarity("sk_redeployment", 1)) == 1 and int(EffectCatalog.rarity("sk_redeployment", 2)) == 2 and int(EffectCatalog.rarity("sk_redeployment", 3)) == 3, "稀有度 1 / 2 / 3")
	_check(is_equal_approx(EffectCatalog.stat("sk_redeployment", 3, "redeploy_fire_bonus"), 0.2) and is_equal_approx(EffectCatalog.stat("sk_redeployment", 3, "redeploy_grenade_radius_scale"), 1.25) and is_equal_approx(EffectCatalog.stat("sk_redeployment", 3, "redeploy_grenade_refund"), 1.0), "III 继承 I/II")
	var request: Dictionary = {"stage": "final", "chapter": 2, "pool_type": "build", "unlocked": {"w": false, "kingslayer": false, "skull": true}, "role_effects": {"skull": {}}}
	_check(_ids(request).has("sk_redeployment_1") and not _ids(request).has("sk_redeployment_2"), "I 不要求机动/迷彩；II 需 I")

## 转进I：下台完成才开窗口、只强化地面普通枪弹、台上照常流逝、重复刷新不叠。
func _level_one() -> void:
	_check(bool(_gs.call("grant_effect", "sk_redeployment_1")), "授予转进I")
	_check(_mount(_a), "登上高台A")
	_check(_dismount(false), "按下下台")
	_check(is_zero_approx(float(_skull.get("redeploy_fire_left"))), "下台起手时不开始计时")
	_step(0.22)
	_check(float(_skull.get("redeploy_fire_left")) > 3.9, "下台完成后开启4秒窗口")
	var boosted: float = float(_skull.call("_get_effective_fire_interval"))
	var left: float = float(_skull.get("redeploy_fire_left"))
	_skull.set("redeploy_fire_left", 0.0)
	var plain: float = float(_skull.call("_get_effective_fire_interval"))
	_skull.set("redeploy_fire_left", left)
	_check(is_equal_approx(plain / boosted, 1.2), "地面普通射击间隔除以1.2（%.3f→%.3f）" % [plain, boosted])
	## 真实开枪：本轮之后的冷却按强化间隔
	_skull.set("ai_shoot_input", Vector2.RIGHT)
	(_skull.get("shooting_timer") as Timer).stop()
	_step(STEP)
	_skull.set("ai_shoot_input", Vector2.ZERO)
	_check(is_equal_approx(float((_skull.get("shooting_timer") as Timer).wait_time), boosted), "真实开枪的冷却使用强化间隔")
	## 形态强化的地面飞行榴弹不吃
	_skull.set("form_buff_time_left", 5.0)
	_check(is_equal_approx(float(_skull.call("_redeploy_fire_bonus")), 0.0), "形态强化期间不强化")
	_skull.set("form_buff_time_left", 0.0)
	## 台上无收益、窗口照常流逝
	_check(_mount(_b), "登上高台B")
	left = float(_skull.get("redeploy_fire_left"))
	_check(is_equal_approx(float(_skull.call("_redeploy_fire_bonus")), 0.0), "高台上无收益")
	_step(1.0)
	_check(is_equal_approx(float(_skull.get("redeploy_fire_left")), left - 1.0), "站台期间窗口照常减少，不能存住")
	## 重复下台刷新到4秒、强度不叠；与架枪I下台充能并存
	_gs.call("grant_effect", "sk_mount_gun_1")
	_check(_dismount(), "再次下台")
	_check(float(_skull.get("redeploy_fire_left")) > 3.9 and is_equal_approx(float(_skull.call("_redeploy_fire_bonus")), 0.2), "刷新到4秒，强度仍为+20%")
	_check(float(_skull.get("_dismount_recharge_left")) > 0.0, "架枪I下台充能窗口照常生效")
	_step(4.1)
	_check(is_zero_approx(float(_skull.get("redeploy_fire_left"))) and is_zero_approx(float(_skull.call("_redeploy_fire_bonus"))), "4秒后窗口结束")
	_gs.set("role_effect_levels", {"skull": {"sk_redeployment": 1}})

## 转进II：首次登台/同台不算，换台给一次不叠加的机会，只被实际发射的主动E消费。
func _level_two() -> void:
	_check(bool(_gs.call("grant_effect", "sk_redeployment_2")), "授予转进II")
	_skull.call("reset_member")
	_skull.set("ai_allow_melee", false)
	_check(_mount(_a) and not bool(_skull.get("redeploy_grenade_token")), "首次登台不发机会")
	_dismount()
	_check(_mount(_a) and not bool(_skull.get("redeploy_grenade_token")), "A→地→A 不算换台")
	_dismount()
	var granted: int = int(_skull.get("redeploy_tokens_granted"))
	_check(_mount(_b) and bool(_skull.get("redeploy_grenade_token")) and int(_skull.get("redeploy_tokens_granted")) == granted + 1, "A→地→B 获得换台机会")
	_check(_aim_valid(), "找到合法天降落点")
	var capacity: int = int(_gs.call("get_skill_capacity", "skull"))
	_skull.set("grenade_charges", capacity)
	## 起手被晕眩打断：不吞机会
	_skull.call("request_grenade")
	(_skull.get("status") as RefCounted).call("apply_stun", 0.5)
	_step(0.3)
	_check(bool(_skull.get("redeploy_grenade_token")), "起手被打断、未发射：不消耗机会")
	(_skull.get("status") as RefCounted).set("stun_time_left", 0.0)
	_step(0.5)
	## 高台强化的自动五榴弹不消费
	_skull.set("form_buff_time_left", 1.5)
	var before: int = _grenades().size()
	_step(0.4)
	var autos: Array[Node] = _grenades()
	_check(autos.size() >= before + 5 and bool(_skull.get("redeploy_grenade_token")), "自动五榴弹不消费机会")
	var auto_ok: bool = true
	for grenade: Node in autos:
		auto_ok = auto_ok and is_equal_approx(float(grenade.get("blast_radius")), 32.0)
	_check(auto_ok, "自动五榴弹保持原半径")
	_skull.set("form_buff_time_left", 0.0)
	_step(1.2)
	## 主动E：只强化这一枚，原半径×1.25
	_skull.set("grenade_charges", capacity)
	var strong: Node = _cast_e()
	_check(strong != null and is_equal_approx(float(strong.get("blast_radius")), 40.0), "主动E半径 32×1.25=40")
	_check(not bool(_skull.get("redeploy_grenade_token")), "发射后机会已消费")
	_step(0.5)
	var plain: Node = _cast_e()
	_check(plain != null and is_equal_approx(float(plain.get("blast_radius")), 32.0), "下一枚主动E恢复原半径")
	## 离开当前高台清机会
	_dismount()
	_check(_mount(_a) and bool(_skull.get("redeploy_grenade_token")), "B→地→A 再次获得")
	_dismount()
	_check(not bool(_skull.get("redeploy_grenade_token")), "离开高台作废未用机会")
	## 熔弹范围代价先按原链计算，转进只再乘一次
	_gs.call("grant_effect", "sk_molten_grenade_1")
	_check(_mount(_b) and bool(_skull.get("redeploy_grenade_token")), "A→地→B 获得")
	_aim_valid()
	_step(0.5)
	_skull.set("grenade_charges", capacity)
	var molten: Node = _cast_e()
	_check(molten != null and is_equal_approx(float(molten.get("blast_radius")), 32.0 * 0.85 * 1.25), "熔弹-15%后再×1.25，只应用一次")
	_gs.set("role_effect_levels", {"skull": {"sk_redeployment": 2}})
	## 机动贝塔钩爪 A→B 成功也算换台
	_gs.call("grant_effect", "sk_mobility_beta_1")
	_dismount()
	_check(_mount(_a), "回到A")
	_dismount()
	_skull.global_position = (_a.global_position + _b.global_position) * 0.5
	_skull.set("grenade_aim", _b.global_position)
	_skull.set("mount_cooldown", 0.0)
	_check(bool(_skull.call("request_platform_toggle")) and float(_skull.get("_hook_left")) > 0.0, "远离高台时用钩爪")
	_step(0.55)
	_check(_skull.get("platform") == _b and bool(_skull.get("redeploy_grenade_token")), "钩爪 A→B 到位后获得机会")
	_gs.set("role_effect_levels", {"skull": {"sk_redeployment": 2}})
	_dismount()
	## 回归（P3验收）：A下台→登B→在B倒地→复活→重登B，不能拿旧的A比较而误发机会
	_check(_mount(_a), "登A")
	_dismount()
	_check(_mount(_b) and bool(_skull.get("redeploy_grenade_token")), "A→B 正常获得")
	_skull.call("force_down")
	_check(not bool(_skull.get("redeploy_grenade_token")), "倒地离台作废机会")
	_skull.call("revive")
	var grants: int = int(_skull.get("redeploy_tokens_granted"))
	_check(_mount(_b) and not bool(_skull.get("redeploy_grenade_token")) and int(_skull.get("redeploy_tokens_granted")) == grants, "复活后重登同一座B：不算换台")
	## 高台强制下台（单位/系统调用 force_dismount）同样更新离开记录
	_check(bool(_b.call("force_dismount", _skull)) and not bool(_skull.get("is_elevated")), "B 强制下台")
	_check(_mount(_b) and not bool(_skull.get("redeploy_grenade_token")), "强制下台后重登B：不算换台")
	_skull.set("redeploy_fire_left", 0.0)
	_check(bool(_b.call("force_dismount", _skull)), "再次强制下台")
	_step(0.3)
	_check(is_zero_approx(float(_skull.get("redeploy_fire_left"))), "被迫离台不开转进I窗口")
	_check(_mount(_a) and bool(_skull.get("redeploy_grenade_token")), "强制离开B后登A：真实换台照常获得")
	_dismount()

## 转进III：强化那一枚命中敌人返还1格（多人也1格）；空炸、无敌、倒地、满格不返。
func _level_three() -> void:
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	_gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(_gs.call("grant_effect", "sk_redeployment_3")), "授予转进III")
	_gs.set("crisis_level", CrisisLevel.default_level())
	for stale: Node in _grenades():
		stale.free() ## 第二段留下的未爆榴弹不参与本段回执
	var capacity: int = int(_gs.call("get_skill_capacity", "skull"))
	## 命中多人只返1格
	_mount(_a)
	_dismount()
	_check(_mount(_b) and bool(_skull.get("redeploy_grenade_token")), "换台获得机会")
	_aim_valid()
	var aim: Vector2 = _skull.get("grenade_aim")
	var targets: Array[Node2D] = [_spawn(aim), _spawn(aim + Vector2(6, 0)), _spawn(aim + Vector2(-6, 0))]
	_skull.set("grenade_charges", capacity - 1)
	var refunds: int = int(_skull.get("redeploy_refunds"))
	var grenade: Node = _cast_e()
	_check(int(_skull.get("grenade_charges")) == capacity - 2, "发射消耗一格")
	await _wait_explosion(grenade)
	_check(int(_skull.get("grenade_charges")) == capacity - 1 and int(_skull.get("redeploy_refunds")) == refunds + 1, "命中三名敌人只返还1格")
	for target: Node2D in targets:
		target.free()
	## 空炸不返
	_dismount()
	_mount(_a)
	_aim_valid()
	_skull.set("grenade_charges", capacity - 1)
	grenade = _cast_e()
	await _wait_explosion(grenade)
	_check(int(_skull.get("grenade_charges")) == capacity - 2, "空炸不返还")
	## 普通（非强化）主动E命中也不返
	var dummy: Node2D = _spawn(_skull.get("grenade_aim"))
	_step(0.5)
	_skull.set("grenade_charges", capacity - 1)
	grenade = _cast_e()
	await _wait_explosion(grenade)
	_check(int(_skull.get("grenade_charges")) == capacity - 2 and int(dummy.get("damage_receipt_serial")) > 0, "未强化的主动E命中不返还")
	dummy.free()
	## 无敌目标拒绝伤害不返
	_dismount()
	_mount(_b)
	_aim_valid()
	var guarded: Node2D = _spawn(_skull.get("grenade_aim"), true)
	guarded.set("protected_now", true)
	_skull.set("grenade_charges", capacity - 1)
	grenade = _cast_e()
	await _wait_explosion(grenade)
	_check(int(_skull.get("grenade_charges")) == capacity - 2, "目标无敌拒绝伤害：不返还")
	guarded.free()
	## 爆炸前倒地：不补也不记欠账
	_dismount()
	_mount(_a)
	_aim_valid()
	var late: Node2D = _spawn(_skull.get("grenade_aim"))
	_skull.set("grenade_charges", capacity - 1)
	grenade = _cast_e()
	_skull.call("force_down")
	await _wait_explosion(grenade)
	_check(int(late.get("damage_receipt_serial")) > 0 and int(_skull.get("redeploy_refunds")) == refunds + 1, "命中时碎骨已倒地：不返还")
	_skull.call("revive")
	late.free()
	## 满格封顶
	_mount(_b)
	_aim_valid()
	var full: Node2D = _spawn(_skull.get("grenade_aim"))
	_skull.set("grenade_charges", capacity)
	grenade = _cast_e()
	_skull.set("grenade_charges", capacity)
	await _wait_explosion(grenade)
	_check(int(_skull.get("grenade_charges")) == capacity, "满格不超上限")
	full.free()
	## 跨房只保存等级：房内状态不进快照
	var saved: Dictionary = _skull.call("capture_role_state")
	_check(not saved.has("redeploy_fire_left") and not saved.has("redeploy_grenade_token"), "窗口/令牌不进跨房快照")
	_skull.call("reset_member")
	_check(is_zero_approx(float(_skull.get("redeploy_fire_left"))) and not bool(_skull.get("redeploy_grenade_token")) and _skull.get("_redeploy_left_platform") == null, "重置成员清空房内状态")

## 主流程。
func _run() -> void:
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	_protected_script = GDScript.new()
	_protected_script.source_code = PROTECTED_SOURCE
	_protected_script.reload()
	var packed: PackedScene = load("res://scene/skull_squad_test.tscn") as PackedScene
	_room = packed.instantiate() as Node2D
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_members = _room.get("members")
	for actor: Node in _members:
		if actor.get("role_id") == "skullshatterer":
			_skull = actor as Node2D
	var platforms: Array[Node2D] = _platforms()
	_check(_skull != null and platforms.size() >= 2, "训练场有碎骨与两座高台")
	if _skull == null or platforms.size() < 2:
		await _finish()
		return
	_a = platforms[0]
	_b = platforms[1]
	_skull.set("max_hp", 99)
	_skull.set("current_hp", 99.0)
	_freeze()
	_data()
	_level_one()
	_level_two()
	await _level_three()
	await _finish()

## 清理并退出。
func _finish() -> void:
	if _gs != null:
		_gs.call("reset_run")
	if is_instance_valid(_room):
		_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.2).timeout
	print("SKULL_REDEPLOY checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
