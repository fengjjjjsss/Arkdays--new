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
