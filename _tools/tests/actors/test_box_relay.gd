## ===== W·接力 I/II 专项：主控弑君者/地面碎骨按住攻击方向定向近战点爆小丑盒子 =====
## 运行: godot --headless --path . --script res://_tools/tests/actors/test_box_relay.gd
##
## 盒子由真实 W 的 try_place_time_bomb 放置；主控输入用 Input.action_press 模拟真实按住攻击方向，
## 弑君者/碎骨按固定 delta 逐帧推进到真实命中帧。不读写正式存档。
## 注意：--script 模式先于 autoload 编译本文件，所以角色/敌人一律用 Node + get/set/call 访问。
extends SceneTree

const STEP: float = 1.0 / 60.0 ## 固定帧长
const SPOT: Vector2 = Vector2(150, 104) ## 训练场空地中的盒子位置
const DIRECTIONS: Array[String] = ["shoot_left", "shoot_right", "shoot_up", "shoot_down"]

var _checks: int = 0
var _failures: int = 0
var _gs: Node = null
var _room: Node2D = null
var _w: Node2D = null
var _ks: Node2D = null
var _skull: Node2D = null
var _members: Array = []

## autoload 就绪后载入训练场。
func _initialize() -> void:
	call_deferred("_run")

## 断言计数；失败用 push_error 让执行器识别。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("BOX_RELAY_FAIL: " + label)

## 停止房间、AI 与全部角色自动帧。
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

## 只按住一个攻击方向（空串 = 全部松开），并等两帧让"刚按下"边沿过去（弑君者的翻滚只吃新按下）。
func _hold(action: String) -> void:
	for name: String in DIRECTIONS:
		Input.action_release(name)
	if not action.is_empty():
		Input.action_press(action)
	await process_frame
	await process_frame

## 真实 W 在指定位置放一只盒子，返回新盒子。
func _place_box(point: Vector2) -> Node2D:
	_w.global_position = point
	_w.set("bomb_cells", int(_gs.call("get_skill_capacity", "w")))
	var before: Array[Node] = get_nodes_in_group(&"w_time_bomb")
	_check(bool(_w.call("try_place_time_bomb")), "W 正式放置盒子")
	_w.global_position = Vector2(-2000, -2000)
	for node: Node in get_nodes_in_group(&"w_time_bomb"):
		if not before.has(node):
			return node as Node2D
	return null

## 盒子是否已经被终结（爆炸/拆除/回收）。
func _finished(box: Node) -> bool:
	return not is_instance_valid(box) or bool(box.get("_finished"))

## 推进某个角色自身物理帧。
func _step(actor: Node2D, seconds: float) -> void:
	for frame: int in range(int(round(seconds / STEP))):
		actor.call("_physics_process", STEP)

## 让角色进入主控、清掉攻击冷却并站到盒子左侧 offset 处。
func _ready_actor(actor: Node2D, box: Node2D, offset: Vector2) -> void:
	for member: Node in _members:
		member.set("is_controlled", member == actor)
	actor.global_position = box.global_position + offset
	actor.set("_attack_cooldown", 0.0)
	actor.set("_attack_elapsed", -1.0)
	actor.set("is_invincible", false)
	actor.set("invincible_time_left", 0.0)

## 生成真实敌人（手动推进）。
func _spawn(point: Vector2, hp: float) -> Node2D:
	var enemy: Node2D = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node2D
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = point
	enemy.set("max_hp", int(maxf(hp, 1.0)))
	enemy.set("current_hp", hp)
	return enemy

## 清掉剩余盒子，下一段从干净场地开始。
func _clear_boxes() -> void:
	for node: Node in get_nodes_in_group(&"w_time_bomb"):
		node.free()

## 候选 effect_id。
func _ids(request: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for row: Variant in EffectPoolEngine.candidate_weights(request):
		result.append(str((row as Dictionary)["effect_id"]))
	return result

## 数据与资格：接力要求W已获得小丑盒子。
func _data() -> void:
	_check(EffectCatalog.levels_of("w_relay") == [1, 2], "接力两级系列 w_relay")
	_check(int(EffectCatalog.rarity("w_relay", 1)) == 2 and int(EffectCatalog.rarity("w_relay", 2)) == 3, "稀有度 2 / 3")
	_check(is_equal_approx(EffectCatalog.stat("w_relay", 1, "relay_kingslayer"), 1.0) and is_zero_approx(EffectCatalog.stat("w_relay", 1, "relay_skull")), "I 只给弑君者")
	_check(is_equal_approx(EffectCatalog.stat("w_relay", 2, "relay_skull"), 1.0) and is_equal_approx(EffectCatalog.stat("w_relay", 2, "relay_recharge_scale"), 0.5) and is_equal_approx(EffectCatalog.stat("w_relay", 2, "relay_protection_seconds"), 1.0), "II 加碎骨与一格充能减半，保护继承")
	var request: Dictionary = {"stage": "final", "chapter": 2, "pool_type": "build", "unlocked": {"w": true, "kingslayer": false, "skull": false}, "role_effects": {"w": {}}}
	_check(not _ids(request).has("w_relay_1"), "W 没有小丑盒子时不出接力")
	request["role_effects"] = {"w": {"w_surprise": 1}}
	_check(_ids(request).has("w_relay_1") and not _ids(request).has("w_relay_2"), "有惊喜I可出接力I；II 需 I")

## 接力I：弑君者定向点爆、保护、W归因与各种不点爆情形。
func _kingslayer() -> void:
	_check(bool(_gs.call("grant_effect", "w_surprise_1")), "授予惊喜I（盒子能力）")
	var box: Node2D = _place_box(SPOT)
	_check(box != null, "盒子出现在场上")
	_ready_actor(_ks, box, Vector2(-20, 0))
	_ks.set("dodge_charges", 0)
	await _hold("shoot_right")
	_step(_ks, 0.5)
	_check(not _finished(box) and int(_ks.get("relay_detonations")) == 0, "未持有接力：按住方向也不点爆")
	_check(bool(_gs.call("grant_effect", "w_relay_1")), "授予接力I")
	var victim: Node2D = _spawn(box.global_position + Vector2(30, -30), 0.5) ## 在爆炸半径内、弑君者刀扇外
	var bystander: Node2D = _spawn(box.global_position + Vector2(-10, 30), 999.0)
	_ready_actor(_ks, box, Vector2(-20, 0))
	_step(_ks, 0.3)
	_check(_finished(box) and bool(box.get("_exploded")) and int(_ks.get("relay_detonations")) == 1, "主控弑君者按住右方向：真实命中帧点爆盒子")
	_check(bool(_ks.get("is_invincible")) and float(_ks.get("invincible_time_left")) > 0.8, "引爆者获得约1秒无敌")
	_check(bool(victim.get("is_dead")) and victim.call("kill_credit") == _w, "盒子伤害与击杀仍归W")
	_check(int(box.get("fuse_hit_count")) == 0, "接力不累计引信命中数")
	var once: float = 999.0 - float(bystander.get("current_hp"))
	_check(once > 0.0 and is_equal_approx(once, float(bystander.call("resolve_received_damage", float(box.get("damage")), &"explosion"))), "原爆炸只结算一次")
	victim.free()
	bystander.free()
	_clear_boxes()
	## 无敌取较大者，不缩短旧保护
	box = _place_box(SPOT)
	_ready_actor(_ks, box, Vector2(-20, 0))
	_ks.set("is_invincible", true)
	_ks.set("invincible_time_left", 3.0)
	_step(_ks, 0.3)
	_check(_finished(box) and float(_ks.get("invincible_time_left")) > 2.6 and float(_ks.get("invincible_time_left")) < 3.0, "已有更长保护时取剩余最大值，不缩短也不累加")
	_clear_boxes()
	## 不点爆：没有方向、方向偏离±22.5°、超出近战半径、AI、刀圈、切走主控、同帧被引信抢先
	box = _place_box(SPOT)
	_ready_actor(_ks, box, Vector2(-20, 0))
	await _hold("")
	_step(_ks, 0.5)
	_check(not _finished(box), "没有攻击方向输入：自动近战不点爆盒子")
	_ready_actor(_ks, box, Vector2(-14, -14))
	await _hold("shoot_right")
	_step(_ks, 0.5)
	_check(not _finished(box), "盒子在输入方向45°外：不点爆")
	_ready_actor(_ks, box, Vector2(-44, 0))
	_step(_ks, 0.5)
	_check(not _finished(box), "盒子超出实际近战半径：不点爆")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(4, 40)
	shape.shape = rect
	wall.add_child(shape)
	_room.add_child(wall)
	wall.global_position = box.global_position + Vector2(-10, 0)
	await physics_frame
	await physics_frame
	_ready_actor(_ks, box, Vector2(-20, 0))
	_step(_ks, 0.5)
	_check(not _finished(box), "墙体遮挡：不点爆")
	wall.free()
	await physics_frame
	_ready_actor(_ks, box, Vector2(-20, 0))
	_ks.set("is_controlled", false)
	_step(_ks, 0.5)
	_check(not _finished(box), "AI 弑君者不点爆盒子")
	_ready_actor(_ks, box, Vector2(-20, 0))
	_ks.set("attack_override", 1)
	_ks.set("attack_override_left", 2.0)
	_step(_ks, 0.5)
	_check(not _finished(box), "刀圈被动扫过不点爆")
	_ks.set("attack_override", 0)
	_ks.set("attack_override_left", 0.0)
	var count: int = int(_ks.get("relay_detonations"))
	_ready_actor(_ks, box, Vector2(-20, 0))
	_step(_ks, 0.05)
	_check(float(_ks.get("_attack_elapsed")) >= 0.0 and _ks.get("_relay_box_ref") != null, "朝盒子起手并锁定目标")
	_ks.set("is_controlled", false)
	_step(_ks, 0.3)
	_check(not _finished(box) and int(_ks.get("relay_detonations")) == count, "起手后切走主控：命中帧复核失败，不点爆不发收益")
	_ready_actor(_ks, box, Vector2(-20, 0))
	_step(_ks, 0.05)
	_check(bool(box.call("detonate_by_fuse")), "同帧引信先取得终结权")
	_step(_ks, 0.3)
	_check(int(_ks.get("relay_detonations")) == count and not bool(_ks.get("is_invincible")), "终结权已被抢走：接力不发奖励")
	_clear_boxes()

## 接力II：碎骨地面刺刀也能点爆；两名引爆者当前一格剩余充能减半，满格不发。
func _level_two() -> void:
	var box: Node2D = _place_box(SPOT)
	_ready_actor(_skull, box, Vector2(-18, 0))
	_skull.set("ai_allow_melee", true)
	await _hold("shoot_right")
	_skull.set("visual_facing", &"right")
	_check(bool(_skull.call("request_ground_slash")), "接力I仍可主动斩击")
	_step(_skull, 0.5)
	_check(not _finished(box), "接力I：碎骨刺刀不能点爆")
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	_gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(_gs.call("grant_effect", "w_relay_2")), "授予接力II")
	_gs.set("crisis_level", CrisisLevel.default_level())
	var capacity: int = int(_gs.call("get_skill_capacity", "skull"))
	_skull.set("grenade_charges", capacity - 1)
	var interval: float = float(_skull.call("_grenade_recharge_interval"))
	_skull.set("grenade_recharge", interval - 2.0)
	_ready_actor(_skull, box, Vector2(-18, 0))
	_check(bool(_skull.call("request_ground_slash")), "接力II主动E斩击起手")
	var before: float = 0.0
	var after: float = 0.0
	for frame: int in range(40):
		before = interval - float(_skull.get("grenade_recharge"))
		_skull.call("_physics_process", STEP)
		if _finished(box):
			after = interval - float(_skull.get("grenade_recharge"))
			break
	_check(_finished(box) and int(_skull.get("relay_detonations")) == 1, "接力II：主控地面碎骨刺刀点爆")
	_check(is_equal_approx(after, (before - STEP) * 0.5), "碎骨当前一格剩余时间减半（%.3f→%.3f）" % [before - STEP, after])
	_check(bool(_skull.get("is_invincible")) and float(_skull.get("invincible_time_left")) > 0.8, "碎骨引爆者同样获得1秒无敌")
	_clear_boxes()
	## 满格起手：E先消费一格，再由接力减半新一格的充能
	box = _place_box(SPOT)
	_skull.set("grenade_charges", capacity)
	_skull.set("grenade_recharge", 0.0)
	_ready_actor(_skull, box, Vector2(-18, 0))
	_check(bool(_skull.call("request_ground_slash")), "满格E主动消费技能")
	_step(_skull, 0.5)
	_check(_finished(box) and int(_skull.get("grenade_charges")) == capacity - 1 and float(_skull.get("grenade_recharge")) > interval * 0.5, "满格E点爆消费一格并减半新充能剩余时间")
	_clear_boxes()
	## 高台碎骨不能借枪弹/榴弹点爆
	box = _place_box(SPOT)
	_skull.set("is_elevated", true)
	_ready_actor(_skull, box, Vector2(-18, 0))
	_step(_skull, 0.5)
	_check(not _finished(box), "高台碎骨不点爆盒子")
	_skull.set("is_elevated", false)
	_clear_boxes()
	## 弑君者II：当前一格剩余时间减半
	box = _place_box(SPOT)
	_ks.set("dodge_charges", 0)
	var duration: float = float(_ks.call("get_dodge_recharge_duration"))
	_ks.set("recharge_elapsed", duration - 1.6)
	_ready_actor(_ks, box, Vector2(-20, 0))
	for frame: int in range(40):
		before = duration - float(_ks.get("recharge_elapsed"))
		_ks.call("_physics_process", STEP)
		if _finished(box):
			after = duration - float(_ks.get("recharge_elapsed"))
			break
	_check(_finished(box) and is_equal_approx(after, (before - STEP) * 0.5), "弑君者当前一格翻滚剩余时间减半（%.3f→%.3f）" % [before - STEP, after])
	_check(int(_ks.get("dodge_charges")) == 0, "不越过当前这一格递推")
	_clear_boxes()
	box = _place_box(SPOT)
	_ks.set("dodge_charges", int(_gs.call("get_skill_capacity", "kingslayer")))
	_ks.set("recharge_elapsed", 0.0)
	_ready_actor(_ks, box, Vector2(-20, 0))
	_step(_ks, 0.3)
	_check(_finished(box) and is_zero_approx(float(_ks.get("recharge_elapsed"))), "满格弑君者不发充能收益")
	_clear_boxes()
	await _hold("")

## 主流程。
func _run() -> void:
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	CombatRules.set_crit_disabled(true)
	var packed: PackedScene = load("res://scene/skull_squad_test.tscn") as PackedScene
	_room = packed.instantiate() as Node2D
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_members = _room.get("members")
	for actor: Node in _members:
		var role: String = str(actor.get("role_id"))
		if role == "w":
			_w = actor as Node2D
		elif role == "kingslayer":
			_ks = actor as Node2D
		elif role == "skullshatterer":
			_skull = actor as Node2D
	_check(_w != null and _ks != null and _skull != null, "训练场有三名角色")
	if _w == null or _ks == null or _skull == null:
		await _finish()
		return
	_freeze()
	_data()
	await _kingslayer()
	await _level_two()
	await _finish()

## 清理并退出。
func _finish() -> void:
	for name: String in DIRECTIONS:
		Input.action_release(name)
	CombatRules.set_crit_disabled(false)
	if _gs != null:
		_gs.call("reset_run")
	if is_instance_valid(_room):
		_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.2).timeout
	print("BOX_RELAY checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
