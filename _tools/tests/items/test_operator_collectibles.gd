## ===== 干员Boss专属藏品专项：C067 快速扩容弹夹、C068 先锋光剑、C069 火山灰、C070 轻飘飘信封 =====
## 运行: godot --headless --path . --script res://_tools/tests/items/test_operator_collectibles.gd
##
## 用真实第三章三人房（MainlineSquad）的切人、普攻出手与敌人受击入口；
## 敌人用真实 enemy_basic，停用物理后显式推进。概率在内存目录里临时改为0或1，结束时恢复。
## 不读写正式存档，结束时 reset_run 清空。
extends SceneTree

const ROOM_PATH: String = "res://scene/chapter3/chapter3_watchtower.tscn"
const NEW_IDS: Array[String] = ["C067", "C068", "C069", "C070"]
const BOSS_IDS: Array[String] = ["exusiai", "texas", "eyjafjalla", "angelina"]
const DT: float = 1.0 / 60.0

var _checks: int = 0
var _failures: int = 0
var _gs: Node = null
var _room: Node = null
var _manager: Node = null
var _members: Array = []
var _saved_chances: Dictionary = {} ## 藏品ID → 原始概率，结束时写回内存目录。

## autoload 初始化完成后再进入正式场景。
func _initialize() -> void:
	call_deferred("_run")

## 断言计数；失败用 push_error 让执行器识别。
func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("OPERATOR_COLLECTIBLES_FAIL: " + message)

## 运行时再加载依赖 GameState 的脚本，autoload 就绪前不能静态引用。
func _script(path: String) -> Script:
	return load(path) as Script

## 藏品联动脚本。
func _combat() -> Script:
	return _script("res://scene/items/collectible_combat.gd")

## 停止房间、波次、队伍与 AI 的自动推进，只保留测试显式调用的状态变化。
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	var spawner: Node = _room.get_node_or_null("WaveSpawner")
	if spawner != null:
		spawner.set_process(false)
	_manager.set_process(false)
	_manager.set_physics_process(false)
	_manager.set("cinematic", false)
	for member: Node in _members:
		member.set_physics_process(false)
		member.set("velocity", Vector2.ZERO)
	for ai: Node in _manager.get("_ais"):
		ai.set_physics_process(false)

## 只持有指定藏品，W 为主控，计数与状态清零。
func _reset(owned: Array[String]) -> void:
	_gs.set("collectibles", {})
	_gs.set("collectible_run_state", {})
	for id: String in owned:
		_gs.get("collectibles")[id] = 1
	_combat().call("reset_transient")
	_manager.call("_select_member", 0)
	for member: Node in _members:
		member.set("current_hp", float(member.call("get_max_health")))

## 在内存目录里改写触发概率（不写文件）。
func _set_chance(id: String, value: float) -> void:
	var parameters: Dictionary = CollectibleCatalog.row(id).get("effect_parameters", {})
	if not _saved_chances.has(id):
		_saved_chances[id] = parameters.get("chance", 0.0)
	parameters["chance"] = value

## 生成一名停用物理的高血量真实敌人。
func _spawn_enemy(point: Vector2) -> Node2D:
	var enemy: Node2D = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node2D
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = point
	enemy.set("max_hp", 999)
	enemy.set("current_hp", 999.0)
	return enemy

## 房间内指定脚本的节点。
func _nodes_of(path: String) -> Array[Node]:
	var result: Array[Node] = []
	for node: Node in _room.find_children("*", "Node2D", true, false):
		var script: Script = node.get_script() as Script
		if script != null and script.resource_path == path and not node.is_queued_for_deletion():
			result.append(node)
	return result

## 目录、Boss掉落配置、永久解锁与图标。
func _catalog_case() -> void:
	var drops: Dictionary = (CollectibleCatalog.config().get("boss_drops", {}) as Dictionary).get("bosses", {})
	var general_ids: Array[String] = []
	for row: Dictionary in CollectibleCatalog.reward_rows("general", 5):
		general_ids.append(str(row["collectible_id"]))
	for index: int in range(NEW_IDS.size()):
		var id: String = NEW_IDS[index]
		var row: Dictionary = CollectibleCatalog.row(id)
		_check(bool(row.get("enabled", false)) and bool(row.get("unique", false)) and str(row.get("acquisition_pool", "")) == "boss", id + " 启用、唯一、Boss专属")
		_check(str(row.get("boss_id", "")) == BOSS_IDS[index], id + " 绑定 " + BOSS_IDS[index])
		_check(load(str(row.get("icon_path", ""))) is Texture2D, id + " 图标可加载")
		_check(((drops.get(BOSS_IDS[index], {}) as Dictionary).get("collectible_ids", []) as Array).has(id), id + " 进入该Boss掉落表")
		_check(not general_ids.has(id), id + " 不进入通用奖励池")
		var unlock_found: bool = false
		for entry: Dictionary in PermanentUnlocks.entries():
			if str(entry.get("target", "")) == id and str(entry.get("stat", "")) == "boss_" + BOSS_IDS[index]:
				unlock_found = true
		_check(unlock_found, id + " 首次击败对应干员永久解锁")

## C067：攻速加成只给当前主控，切人随身份转移。
func _attack_speed_case() -> void:
	_reset(["C067"])
	_check(is_equal_approx(float(_gs.call("collectible_stat", "attack_speed_bonus", "w")), 0.25), "C067 主控W攻速+25%")
	_check(is_equal_approx(float(_gs.call("collectible_stat", "attack_speed_bonus", "kingslayer")), 0.0), "C067 非主控不加")
	_manager.call("_select_member", 1)
	_check(is_equal_approx(float(_gs.call("collectible_stat", "attack_speed_bonus", "kingslayer")), 0.25) and is_equal_approx(float(_gs.call("collectible_stat", "attack_speed_bonus", "w")), 0.0), "C067 切人后转给新主控")

## C068：主控命中后追加1点法伤并晕眩0.5秒；非主控与概率0不触发。
func _vanguard_case() -> void:
	var w: Node2D = _members[0] as Node2D
	var ks: Node2D = _members[1] as Node2D
	_reset(["C068"])
	_set_chance("C068", 0.0)
	var plain: Node2D = _spawn_enemy(w.global_position + Vector2(40.0, 0.0))
	plain.call("_take_damage", 1.0, w, &"direct")
	var plain_loss: float = 999.0 - float(plain.get("current_hp"))
	_check(not bool(plain.call("is_stunned")), "C068 概率0不晕眩")
	_set_chance("C068", 1.0)
	var enemy: Node2D = _spawn_enemy(w.global_position + Vector2(40.0, 20.0))
	var expected_spell: float = 999.0
	var probe: Node2D = _spawn_enemy(w.global_position + Vector2(40.0, -20.0))
	probe.call("take_spell_damage", 1.0, null)
	expected_spell -= float(probe.get("current_hp"))
	enemy.call("_take_damage", 1.0, w, &"direct")
	_check(is_equal_approx(999.0 - float(enemy.get("current_hp")), plain_loss + expected_spell), "C068 追加1点法术伤害（经法抗）")
	var status: ActorStatus = enemy.get("status") as ActorStatus
	_check(bool(enemy.call("is_stunned")) and is_equal_approx(status.stun_time_left, 0.5), "C068 晕眩0.5秒")
	var other: Node2D = _spawn_enemy(w.global_position + Vector2(40.0, 40.0))
	other.call("_take_damage", 1.0, ks, &"direct")
	_check(not bool(other.call("is_stunned")), "C068 非主控命中不触发")
	var boss_like: Node2D = _spawn_enemy(w.global_position + Vector2(40.0, 60.0))
	(boss_like.get("status") as ActorStatus).is_boss = true
	boss_like.call("_take_damage", 1.0, w, &"direct")
	_check(is_equal_approx((boss_like.get("status") as ActorStatus).stun_time_left, 0.5 * ActorStatus.BOSS_STUN_SCALE), "C068 对Boss晕眩按既有衰减")
	for node: Node2D in [plain, enemy, probe, other, boss_like]:
		node.queue_free()

## C070：主控命中使敌人浮空2.5秒：不能移动、地面近战打不到、强化突刺可打；Boss按晕眩衰减；到时解除。
func _airborne_case() -> void:
	var w: Node2D = _members[0] as Node2D
	var ks: Node2D = _members[1] as Node2D
	var fields: Script = _script("res://scene/chapter5/operator_field_effects.gd")
	_reset(["C070"])
	_set_chance("C070", 1.0)
	var enemy: Node2D = _spawn_enemy(w.global_position + Vector2(40.0, 0.0))
	_check(bool(enemy.call("can_receive_melee", ks, false)), "浮空前近战可命中")
	enemy.call("_take_damage", 1.0, w, &"direct")
	_check(bool(fields.call("airborne", enemy)), "C070 主控命中后敌人浮空")
	var node: Node = enemy.get_node_or_null("OperatorAfflictions")
	_check(node != null and is_equal_approx(float(node.get("airborne_left")), 2.5), "C070 浮空2.5秒")
	_check(is_equal_approx(float(enemy.call("_get_speed")), 0.0), "C070 浮空敌人不能移动")
	_check(not bool(enemy.call("can_receive_melee", ks, false)) and not bool(ks.call("can_attack_enemy", enemy)), "C070 地面近战打不到浮空敌人")
	_check(bool(enemy.call("can_receive_melee", ks, true)), "C070 强化突刺仍可命中")
	var other: Node2D = _spawn_enemy(w.global_position + Vector2(40.0, 30.0))
	other.call("_take_damage", 1.0, ks, &"direct")
	_check(not bool(fields.call("airborne", other)), "C070 非主控命中不触发")
	var boss_like: Node2D = _spawn_enemy(w.global_position + Vector2(40.0, 60.0))
	(boss_like.get("status") as ActorStatus).is_boss = true
	boss_like.call("_take_damage", 1.0, w, &"direct")
	var boss_node: Node = boss_like.get_node_or_null("OperatorAfflictions")
	_check(boss_node != null and is_equal_approx(float(boss_node.get("airborne_left")), 2.5 * ActorStatus.BOSS_STUN_SCALE), "C070 Boss浮空按晕眩衰减比例缩短")
	if node != null:
		node.call("_physics_process", 2.5)
	_check(not bool(fields.call("airborne", enemy)) and bool(enemy.call("can_receive_melee", ks, false)) and float(enemy.call("_get_speed")) > 0.0, "C070 浮空结束后恢复移动与近战")
	for unit: Node2D in [enemy, other, boss_like]:
		unit.queue_free()

## C069：主控普攻出手计数（切人保留、非主控不计），满10次发射只伤敌方的大火球并留下燃烧领域。
func _volcano_case() -> void:
	var w: Node2D = _members[0] as Node2D
	var ks: Node2D = _members[1] as Node2D
	var fireball_path: String = "res://scene/chapter5/operator_big_fireball.gd"
	var burn_path: String = "res://scene/chapter5/operator_burn_field.gd"
	_reset(["C069"])
	for index: int in range(8):
		(w.get("shooting_timer") as Timer).stop()
		w.call("_try_shoot", Vector2.RIGHT)
	_check(_nodes_of(fireball_path).is_empty(), "C069 W出手8次尚未发射")
	_manager.call("_select_member", 1)
	_combat().call("on_basic_attack", w, Vector2.RIGHT)
	_check(_nodes_of(fireball_path).is_empty(), "C069 非主控出手不计数")
	ks.call("_begin_attack", Vector2.RIGHT)
	_check(_nodes_of(fireball_path).is_empty(), "C069 切到弑君者后第9次仍未发射")
	ks.set("_attack_elapsed", -1.0)
	ks.set("_attack_cooldown", 0.0)
	ks.call("_begin_attack", Vector2.RIGHT)
	var balls: Array[Node] = _nodes_of(fireball_path)
	_check(balls.size() == 1, "C069 W 8次+弑君者2次后发射一枚大火球（实际 %d）" % balls.size())
	_combat().call("reset_transient")
	for ball: Node in balls:
		ball.queue_free()
	await process_frame
	## 真实飞行与爆炸：敌人在出手方向正前方，队员不受伤。
	_manager.call("_select_member", 0)
	_reset(["C069"])
	var enemy: Node2D = _spawn_enemy(w.global_position + Vector2(36.0, 0.0))
	var bystander: Node2D = _spawn_enemy(w.global_position + Vector2(36.0, 120.0))
	var hp_before: Array[float] = []
	for member: Node in _members:
		hp_before.append(float(member.get("current_hp")))
	var ball: Node2D = _combat().call("spawn_volcano_fireball", w, Vector2.RIGHT) as Node2D
	_check(ball != null and str(ball.get("target_team")) == "enemy" and is_equal_approx(float(ball.get("damage")), 2.5) and is_equal_approx(float(ball.get("blast_radius")), 28.0), "C069 大火球数值同艾雅法拉")
	for frame: int in range(120):
		if ball == null or not is_instance_valid(ball) or bool(ball.get("exploded")):
			break
		ball.call("_physics_process", DT)
	_check(is_instance_valid(ball) and bool(ball.get("exploded")) and int(ball.get("hits")) == 1, "C069 靠近敌人引爆，只命中范围内敌人")
	_check(float(enemy.get("current_hp")) < 999.0 and is_equal_approx(float(bystander.get("current_hp")), 999.0), "C069 爆炸伤害只落在范围内")
	_check(enemy.has_meta(&"operator_resist_down") and is_equal_approx(float(enemy.get_meta(&"operator_resist_down")), 0.5), "C069 敌人法抗-0.5")
	var unhurt: bool = true
	for index: int in range(_members.size()):
		unhurt = unhurt and is_equal_approx(float(_members[index].get("current_hp")), hp_before[index])
	_check(unhurt, "C069 大火球不伤我方队员")
	var burns: Array[Node] = _nodes_of(burn_path)
	_check(burns.size() == 1 and str(burns[0].get("target_team")) == "enemy", "C069 留下只烧敌方的燃烧领域")
	if burns.size() == 1:
		var hp_mid: float = float(enemy.get("current_hp"))
		for frame: int in range(61):
			burns[0].call("_physics_process", DT)
		_check(int(burns[0].get("tick_hits")) == 1 and float(enemy.get("current_hp")) < hp_mid, "C069 燃烧领域每秒一跳灼烧敌人")
		burns[0].queue_free()
	enemy.queue_free()
	bystander.queue_free()

## Boss掉落：干员Boss激活后计时，被击败时按自身用时结算专属藏品（每局一次）。
func _boss_drop_case() -> void:
	_reset([])
	var w: Node2D = _members[0] as Node2D
	var boss: Node2D = (load(EnemyPaths.scene_path("enemy_exusiai")) as PackedScene).instantiate() as Node2D
	_room.add_child(boss)
	boss.set_physics_process(false)
	boss.global_position = w.global_position + Vector2(160.0, 0.0)
	boss.call("_physics_process", DT)
	_check(bool(boss.get_meta(&"collectible_boss_started", false)), "干员Boss激活后开始掉落计时")
	boss.set("current_hp", 0.0)
	boss.call("_die")
	var claims: Dictionary = _gs.get("collectible_boss_claims")
	_check(claims.has("exusiai"), "击败能天使结算专属掉落")
	if claims.has("exusiai"):
		var claim: Dictionary = claims["exusiai"]
		var drops: Script = _script("res://scene/items/collectible_boss_drops.gd")
		_check(is_equal_approx(float(claim.get("chance", 0.0)), float(drops.call("chance", "exusiai", float(claim.get("seconds", 0.0))))), "掉率按能天使自身用时")
		_check(str(claim.get("collectible_id", "")) == ("C067" if bool(claim.get("granted", false)) else ""), "掉落只会是快速扩容弹夹")
		## 有搜刮页的房间（本测试房）挂起到搜刮页，第五层与战斗模式房间没有搜刮页时直接入手。
		_check(not bool(claim.get("granted", false)) or bool(claim.get("pending_loot", false)) or CollectibleCatalog.has_owned("C067"), "掉落入手或挂到本房搜刮页")

## 主流程。
func _run() -> void:
	await process_frame
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	_gs.set("kingslayer_unlocked", true)
	_gs.set("skullshatterer_unlocked", true)
	change_scene_to_file(ROOM_PATH)
	await scene_changed
	for index: int in range(14):
		await process_frame
		await physics_frame
	_room = current_scene
	_manager = _room.get_node_or_null("MainlineSquad")
	_check(_manager != null, "第三章房间有 MainlineSquad")
	if _manager == null:
		await _finish()
		return
	_members = _manager.get("members")
	_check(_members.size() == 3, "三名队员在场（实际 %d）" % _members.size())
	if _members.size() != 3:
		await _finish()
		return
	_freeze()
	_catalog_case()
	_attack_speed_case()
	_vanguard_case()
	_airborne_case()
	await _volcano_case()
	_boss_drop_case()
	await _finish()

## 恢复内存目录、清理并退出。
func _finish() -> void:
	for id: Variant in _saved_chances.keys():
		(CollectibleCatalog.row(str(id)).get("effect_parameters", {}) as Dictionary)["chance"] = _saved_chances[id]
	paused = false
	if _gs != null:
		_gs.call("reset_run")
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	if current_scene != null:
		current_scene.queue_free()
	await process_frame
	await process_frame
	await create_timer(3.7).timeout
	var audio_manager: Node = root.get_node_or_null("AudioManager")
	if audio_manager != null:
		audio_manager.call("stop_bgm")
	await create_timer(0.1).timeout
	print("OPERATOR_COLLECTIBLES checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
