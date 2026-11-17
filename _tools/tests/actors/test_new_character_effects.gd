## ===== 新角色效果真实战斗回归：替身、换形、破片、荫蔽、疾走、荆棘 =====
extends "res://_tools/tests/support/test_harness.gd"

var gs: Node
var room: Node2D
var w: Variant
var ks: Variant

## 自动加载就绪后构造真实角色。
func _initialize() -> void:
	call_deferred("_run")

## 沿正式角色脚本创建冻结AI的测试队员。
func _actor(role: String, point: Vector2) -> Variant:
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor.set_script(load("res://scene/actors/squad_actor.gd"))
	actor.role_id = role
	actor.position = point
	room.add_child(actor)
	actor.set_physics_process(false)
	actor.ai_enabled = false
	actor.is_controlled = true
	return actor

## 盒子走部署入口，冻结倒计时避免断言受运行速度影响。
func _box() -> Variant:
	w.bomb_cells = 5
	_check(w.try_place_time_bomb(), "部署真实盒子")
	var box: Variant = load("res://scene/combat/w_box_effects.gd").nearest_box(w)
	box.set_physics_process(false)
	return box

## 随机分担使用可重放种子，致命替身无须掷骰。
func _substitute() -> void:
	gs.grant_effect("w_surprise_1")
	gs.grant_effect("w_substitute_1")
	w.current_hp = 3.0
	w.shield_cells = 0.0
	var box: Variant = _box()
	box.current_hp = 10.0
	box.shield_cells = 0.0
	var seed_value: int = 0
	var rules: Variant = load("res://scene/combat/combat_rules.gd")
	while true:
		rules.set_seed(seed_value)
		if rules.rng().randf() < 0.25:
			break
		seed_value += 1
	rules.set_seed(seed_value)
	w.take_damage(2.0, &"direct")
	_check(is_equal_approx(w.current_hp, 2.0) and is_equal_approx(box.current_hp, 9.0), "替身I分担一半已结算伤害，诱饵未解锁亦可生效")
	box.free()
	gs.grant_effect("w_substitute_2")
	w.is_invincible = false
	w.current_hp = 1.0
	w.shield_cells = 1.0
	box = _box()
	w.take_damage(10.0, &"direct")
	_check(w.current_hp == 1.0 and w.shield_cells == 1.0 and not w.is_downed, "替身II承受整个致命攻击，W血盾不扣")
	_check(box.is_queued_for_deletion() and box._finished and not box._exploded, "致命盒损坏不触发爆炸或奖励")
	await process_frame
	w.is_invincible = false
	w.take_damage(10.0, &"direct")
	_check(w.is_downed, "没有可用盒子时致命伤正常倒地")

## 互斥直接发放、交换位置及失败事务均走真实入口。
func _swap() -> void:
	gs.reset_run()
	gs.grant_effect("w_surprise_1")
	gs.grant_effect("w_shapeshift_1")
	_check(not gs.grant_effect("w_recycle_1"), "换形先获得后拒绝回收")
	w.is_downed = false
	w.current_hp = 3.0
	w.is_invincible = false
	w.global_position = Vector2.ZERO
	var box: Variant = _box()
	box.global_position = Vector2(80.0, 0.0)
	_check(w.try_swap_time_bomb(), "R换形交换有效盒子")
	_check(w.global_position == Vector2(80.0,0.0) and box.global_position == Vector2.ZERO, "身体与盒位置完整互换")
	_check(is_equal_approx(w._box_swap_left,5.0) and not w.try_swap_time_bomb(), "5秒冷却阻止连续交换")
	w._update_time_bombs(5.0)
	_check(is_zero_approx(w._box_swap_left) and w.try_swap_time_bomb(), "游戏时间5秒后可再次换形")
	w._box_swap_left = 0.0
	var wall: StaticBody2D = StaticBody2D.new()
	var collider: CollisionShape2D = CollisionShape2D.new()
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = Vector2(24.0,24.0)
	collider.shape = shape
	wall.add_child(collider)
	room.add_child(wall)
	wall.global_position = box.global_position + Vector2(0.0,6.0)
	await physics_frame
	var before: Vector2 = w.global_position
	_check(not w.try_swap_time_bomb() and w.global_position == before and w._box_swap_left == 0.0, "换形拒绝身体碰撞的墙体落点且不耗冷却")
	wall.free()
	box.free()
	w._box_swap_left = 0.0
	_check(not w.try_swap_time_bomb() and w._box_swap_left == 0.0, "无盒换形不消费冷却")
	gs.grant_effect("w_rooftop_1")
	var stand: Variant = load("res://scene/world/tactical_platform.gd").new()
	stand.position = Vector2(300.0,0.0)
	room.add_child(stand)
	w.global_position = Vector2(280.0,0.0)
	_check(stand.try_mount(w), "换形测试W正式登台")
	w._w_enter_platform(stand)
	w._transition_left = 0.0
	box = _box()
	box.global_position = Vector2(400.0,0.0)
	w._box_swap_left = 0.0
	await physics_frame
	_check(w.try_swap_time_bomb() and not w.is_elevated and stand.occupant == null, "从高台换出正确释放占位")
	_check(box.global_position == stand.global_position, "台上换形盒子保留原高台位置")
	w._box_swap_left = 0.0
	_check(w.try_swap_time_bomb() and w.is_elevated and stand.occupant.get_ref() == w, "可换回高台盒且恢复真实登台占位")
	_check(box.global_position == Vector2(400.0,0.0), "换回高台仍为原子位置互换")
	stand.release(w)
	w._w_exit_platform()
	w.global_position = Vector2.ZERO
	box.free()
	stand.free()
	gs.reset_run()
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	gs.grant_effect("w_recycle_1")
	gs.set("crisis_level", CrisisLevel.default_level())
	_check(not gs.grant_effect("w_shapeshift_1"), "回收先获得后拒绝换形")

## 破片数量以及妙妙枪盒上限，拒绝部署不耗格。
func _shrapnel_and_limit() -> void:
	gs.reset_run()
	gs.grant_effect("w_surprise_1")
	gs.grant_effect("w_shrapnel_1")
	var box: Variant = _box()
	_check(box.shrapnel_count == 8, "破片I快照8发")
	var before: int = room.get_child_count()
	box._spawn_shrapnel()
	_check(room.get_child_count() == before + 8, "破片生成真实8发子弹")
	box.free()
	gs.grant_effect("w_shrapnel_2")
	box = _box()
	_check(box.shrapnel_count == 16, "破片II快照16发")
	box.free()
	gs.grant_effect("w_wacky_gun_1")
	box = _box()
	var cells: int = w.bomb_cells
	_check(not w.try_place_time_bomb() and w.bomb_cells == cells, "妙妙枪限制一个有效盒且不扣失败格数")
	box.try_recycle()
	_check(w.try_place_time_bomb(), "盒子终结后可补放")
	for node: Node in get_nodes_in_group(&"w_time_bomb"):
		node.queue_free()
	await process_frame

## 荆棘只反击真正施害者，物理/法术边界与II反伤。
func _thorns() -> void:
	gs.reset_run()
	gs.grant_effect("ks_defense_1")
	gs.grant_effect("ks_defense_2")
	gs.grant_effect("ks_thorns_1")
	var attacker: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	room.add_child(attacker)
	attacker.set_physics_process(false)
	attacker.current_hp = 10.0
	attacker.config = attacker.config.duplicate()
	attacker.config.magic_resistance = 0.0
	ks.current_hp = 4.0
	ks.shield_cells = 0.0
	ks.is_invincible = false
	ks.receive_attack(0.5, &"melee", attacker)
	_check(ks.current_hp == 4.0 and attacker.current_hp == 9.5, "荆棘I免疫低于防御物理攻击并法术反伤0.5")
	ks.take_damage(0.5, &"spell")
	_check(ks.current_hp == 3.5, "荆棘I不免疫法术")
	gs.grant_effect("ks_thorns_2")
	ks.is_invincible = false
	ks.receive_attack(0.5, &"spell", attacker)
	_check(ks.current_hp == 3.5 and attacker.current_hp == 8.5, "荆棘II低额法伤也免疫并反1法伤")
	ks.is_invincible = false
	ks.receive_attack(ks.get_defense(), &"melee", attacker)
	_check(ks.current_hp < 3.5 and attacker.current_hp == 8.5, "等于防御仍受伤，不触发荆棘")
	ks.is_invincible = false
	var shot: Variant = (load("res://scene/ranged_bullet.tscn") as PackedScene).instantiate()
	shot.hostile_source_ref = weakref(attacker)
	shot.damage = 0.5
	room.add_child(shot)
	shot.set_physics_process(false)
	shot._on_body_entered(ks)
	_check(attacker.current_hp == 7.5, "真实敌弹命中反伤回到发射者")
	shot.free()
	attacker.free()
	gs.grant_effect("ks_defense_3")
	var bear: Variant = (load(EnemyPaths.scene_path("enemy_hoshiguma")) as PackedScene).instantiate()
	room.add_child(bear)
	bear.set_physics_process(false)
	bear.thorns_left = 6.0
	bear.current_hp = 100.0
	ks.is_invincible = false
	var hp_before: float = ks.current_hp
	ks.receive_attack(0.5, &"melee", bear)
	_check(ks.current_hp == hp_before and not ks._thorns_reflecting, "与星熊荆棘互反有限终止，免伤仍生效")
	bear.free()

## 支援享受队友同款隐匿与中心晕眩，敌方专属余波不传给支援。
func _shelter() -> void:
	gs.reset_run()
	gs.grant_effect("w_surprise_1")
	gs.grant_effect("w_shelter_1")
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	gs.grant_effect("w_support_alpha_1")
	gs.set("crisis_level", CrisisLevel.default_level())
	var support: Variant = load("res://resources/enemies/common/chapter4_actor.gd").new()
	var config: Variant = load("res://resources/config/support_soldier.tres")
	support.configure(config, "support", null, Vector2.ZERO)
	room.add_child(support)
	support.set_physics_process(false)
	support.position = Vector2(2.0,0.0)
	w.on_clown_box_detonated(0,Vector2.ZERO,96.0)
	_check(support.is_stealthed() and support.status.is_stunned(), "荫蔽向支援扩展隐匿与中心负面晕眩")
	var field: Variant = load("res://scene/effects/slow_field.gd").new()
	field.slow_multiplier = 0.6
	field.attack_rate_multiplier = 0.75
	room.add_child(field)
	field.set_physics_process(false)
	field._apply_to_enemies()
	_check(is_equal_approx(support.external_slow_multiplier, 1.0), "荫蔽不把敌方专属余波减速传给支援")
	support.free()
	field.free()

## 疾走的真实速度入口按最高等级覆盖，而非叠加三档。
func _sprint() -> void:
	gs.reset_run()
	for role: String in ["w","kingslayer","skull"]:
		var prefix: String = "w" if role == "w" else "ks" if role == "kingslayer" else "sk"
		for level: int in range(1,4):
			_check(gs.grant_effect(prefix + "_sprint_" + str(level)), "三角色授予疾走%d" % level)
			var expected: float = [0.05,0.1,0.2][level-1]
			_check(is_equal_approx(gs.get_speed_bonus(role),expected), "三角色疾走移速按最高级覆盖")

## 造不会自行行动的真实敌人，保留命中、死亡和击杀事件。
func _target(point: Vector2, hp: float, defense: float = 0.0) -> Variant:
	var enemy: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	enemy.config = enemy.config.duplicate()
	enemy.config.defense = defense
	enemy.position = point
	room.add_child(enemy)
	enemy.current_hp = hp
	enemy.set_physics_process(false)
	return enemy

## 同一炸弹验证磁吸跟随、宿主倍率与死亡竞争，温压通过真实状态到期结算。
func _magnetic_and_thermobaric() -> void:
	gs.reset_run()
	for id: String in ["w_surprise_1", "w_magnetic_bomb_1", "w_thermobaric_1", "w_thermobaric_2", "w_minds_eye_1", "w_minds_eye_2"]:
		_check(gs.grant_effect(id), "授予 " + id)
	w.current_hp = 2.0
	ks.global_position = Vector2(30, 0)
	w.global_position = Vector2.ZERO
	var host: Variant = _target(Vector2(10.0, 0.0), 20.0, 1.0)
	var other: Variant = _target(Vector2(60.0, 0.0), 20.0, 1.0)
	var box: Variant = _box()
	_check(box.attached_enemy() == host, "磁吸选择最近敌人")
	host.global_position = Vector2(22.0, 0.0)
	box._physics_process(0.01)
	_check(box.global_position == host.global_position, "盒子持续跟随宿主")
	_check(box.detonate_by_fuse(), "磁吸盒可提前引爆")
	_check(is_equal_approx(host.current_hp, 20.0 - 3.0 * 1.35), "宿主承受1.35倍伤害，心眼II穿透1点防御")
	_check(is_equal_approx(other.current_hp, 17.0), "其他目标受到正常伤害并吃到心眼")
	_check(other.has_meta(&"operator_airborne") and ks.has_meta(&"operator_airborne"), "温压将敌人与爆心队友浮空")
	var affliction: Node = other.get_node("OperatorAfflictions")
	affliction.call("_physics_process", 1.90)
	_check(is_equal_approx(other.current_hp, 17.0), "浮空期间没有落地伤害")
	affliction.call("_physics_process", 0.11)
	_check(is_equal_approx(other.current_hp, 16.5) and not other.has_meta(&"operator_airborne"), "温压II落地时结算一次W攻击力伤害")
	box = _box()
	host._take_damage(99.0, w)
	_check(not box.detonate_by_fuse() and box.is_queued_for_deletion(), "宿主先死，同帧引信不能引爆")
	host.queue_free()
	other.queue_free()
	await process_frame

## 偏执通过真实射击命中累积，套娃概率用固定随机入口，魔族技艺只统计当次爆炸。
func _fixation_and_nested() -> void:
	gs.reset_run()
	for id: String in ["w_surprise_1", "w_fixation_1", "w_fixation_2", "w_fixation_3", "w_demon_arts_1", "w_nested_box_1", "w_nested_box_2", "w_nested_box_3"]:
		_check(gs.grant_effect(id), "授予 " + id)
	w.current_hp = 2.0
	w.global_position = Vector2.ZERO
	var focus: Variant = _target(Vector2(22, 0), 100.0)
	var neighbor: Variant = _target(Vector2(38, 0), 100.0)
	var base_interval: float = w._get_effective_fire_interval()
	for index: int in range(6):
		_check(w._spawn_bullet(Vector2.LEFT), "发射偏执测试弹")
		var bullet: Variant = room.get_child(-1)
		bullet.hit_enemy(focus if index < 5 else neighbor)
	_check(w.w_fixation_target() == focus and is_equal_approx(w._get_effective_fire_interval(), base_interval / 1.3), "连续五次命中锁定并提高攻速")
	_check(is_equal_approx(neighbor.current_hp, 99.5), "未标记目标的普攻伤害减半，剩余生命%.2f" % neighbor.current_hp)
	var box: Variant = _box()
	_check(box.detonate_by_fuse(), "偏执III的盒子引爆")
	_check(is_equal_approx(focus.current_hp, 89.0) and is_equal_approx(neighbor.current_hp, 99.5), "爆炸伤害转移，标记与邻近目标剩余生命%.2f / %.2f" % [focus.current_hp, neighbor.current_hp])
	focus._take_damage(200.0, w)
	_check(w.w_fixation_target() == null, "标记目标死亡立即解除锁定")
	focus.queue_free()
	neighbor.queue_free()
	await process_frame
	for index: int in range(5):
		_target(Vector2(33.0, index * 4.0), 1.0)
	box = _box()
	var rules: Script = load("res://scene/combat/combat_rules.gd")
	var seed_value: int = 0
	while true:
		rules.set_seed(seed_value)
		if rules.rng().randf() < 0.12 and rules.rng().randf() < 0.25:
			break
		seed_value += 1
	box.detonate_by_fuse()
	_check(is_equal_approx(w.current_hp, 2.5), "单次爆炸正好五杀才回复0.5点")
	rules.set_seed(seed_value)
	await process_frame
	var count: int = 0
	for child: Node in get_nodes_in_group(&"w_time_bomb"):
		if child.get("source") == w and not child.get("_finished"):
			count += 1
			_check(child.global_position == box.global_position, "套娃盒生成于原地")
			child.queue_free()
	_check(count == 2, "套娃III命中双盒分支")
	await process_frame

## 弑君者的真实击杀总线与碎骨的真实斩击、榴弹共享各自角色累计。
func _kill_rewards_and_roll() -> void:
	gs.reset_run()
	for id: String in ["ks_bloodthirst_1", "ks_bloodthirst_2", "ks_quickstep_1", "ks_quickstep_2", "sk_field_repair_1", "sk_field_repair_2"]:
		_check(gs.grant_effect(id), "授予 " + id)
	ks.current_hp = 2.0
	var airborne: Node = ks.get_node_or_null("OperatorAfflictions")
	if airborne != null:
		airborne.call("_physics_process", 2.1)
	ks.dodge_charges = 1
	_check(ks.request_dodge(Vector2.RIGHT) and is_equal_approx(ks._dodge_duration, 0.32) and is_equal_approx(ks._quickstep_distance_scale, 1.25), "闪身II提速且增加位移")
	for index: int in range(5):
		var target: Variant = _target(Vector2(400, index * 10), 1.0)
		target._take_damage(5.0, ks)
		ks._mark_crit_kill(target)
	await process_frame
	_check(is_equal_approx(ks.current_hp, 3.0), "噬血II经击杀事件累计五次暴击击杀")
	var body: Node = (load("res://scene/player.tscn") as PackedScene).instantiate()
	body.set_script(load("res://scene/actors/skull_actor.gd"))
	var skull: Variant = body
	room.add_child(skull)
	skull.set_physics_process(false)
	skull.shield_cells = 0.0
	for index: int in range(2):
		skull.call("_attack_enemy", _target(Vector2(800, index * 10), 0.5))
	var progress: Dictionary = skull.capture_role_state()
	skull.restore_role_state(progress)
	_check(int(progress.get("field_repair_kills", 0)) == 2, "经验修补保留跨房余数")
	_target(Vector2(990, 0), 0.5)
	_target(Vector2(1010, 0), 0.5)
	var grenade: Node2D = load("res://scene/effects/skull_grenade.gd").new()
	grenade.set("source", skull)
	grenade.position = Vector2(1000, 0)
	room.add_child(grenade)
	grenade.call("_detonate")
	_check(is_equal_approx(skull.shield_cells, 1.0), "经验修补的两次斩击与两次榴弹击杀合计回复1护盾")

## 汇总并清理真实音频与角色资源，失败不伪装完成。
func _run() -> void:
	gs = root.get_node("GameState")
	gs.reset_run()
	room = Node2D.new()
	root.add_child(room)
	current_scene = room
	w = _actor("w",Vector2.ZERO)
	ks = _actor("kingslayer",Vector2(30.0,0.0))
	await _substitute()
	await _swap()
	await _shrapnel_and_limit()
	_thorns()
	_shelter()
	_sprint()
	await _magnetic_and_thermobaric()
	await _fixation_and_nested()
	await _kill_rewards_and_roll()
	room.queue_free()
	await process_frame
	gs.reset_run()
	for child: Node in root.get_node("AudioManager").get_children():
		if child is AudioStreamPlayer:
			child.stop()
			child.stream = null
	await process_frame
	await create_timer(0.15).timeout
	print("NEW_CHARACTER_EFFECTS checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
