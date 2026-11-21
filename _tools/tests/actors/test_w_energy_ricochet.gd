## ===== W满储、清单与子弹弹射回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var arena: Node2D ## 独立场地，不读取玩家存档。
var actor: Variant ## 真实W角色。
var gs: Node ## 本局成长容器。

## 等自动加载完成后运行。
func _initialize() -> void:
	_run.call_deferred()

## 覆盖式逐级授予正式效果。
func _grant(series: String, level: int) -> void:
	for index: int in range(int(gs.call("get_effect_level", "w", series)) + 1, level + 1):
		_check(bool(gs.call("grant_effect", series + "_" + str(index))), "授予" + series + str(index))

## 无接触与掉落的真实敌人。
func _enemy(point: Vector2) -> Variant:
	var enemy: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	enemy.position = point
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.config = enemy.config.duplicate()
	enemy.config.defense = 0.0
	enemy.config.pickup_drop_chance = 0.0
	enemy.max_hp = 1000
	enemy.current_hp = 1000.0
	return enemy

## 在真实弹体入树时快照弹射数量与伤害。
func _bullet(point: Vector2) -> Variant:
	var bullet: Variant = (load("res://scene/bullet.tscn") as PackedScene).instantiate()
	bullet.set_damage_source(actor)
	bullet.set_meta(&"w_basic_projectile", true)
	bullet.damage = 2.0
	bullet.position = point
	arena.add_child(bullet)
	bullet.set_physics_process(false)
	return bullet

## 找到弹射系列是否出现在正式资格过滤结果中。
func _offers(owned: Dictionary) -> bool:
	var rows: Array = EffectPoolEngine._build_candidates("final", "build", {"w":true}, {"w":owned}, true, 5, 0, true)
	for row: Dictionary in rows:
		if str(row.get("series_id", "")) == "w_ricochet" or str(row.get("effect_id", "")).begins_with("w_ricochet_"):
			return true
	return false

## 阈值、使用技能即失效、击杀归属、门槛与真实弹体伤害。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	actor = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor.position = Vector2(-500.0, -500.0)
	arena.add_child(actor)
	actor.set_physics_process(false)
	_grant("w_vigor", 1)
	actor.bomb_cells = gs.call("get_skill_capacity", "w")
	actor._update_w_vigor(9.99)
	_check(not actor.w_vigor_active(), "满储未满10秒不生效")
	actor._update_w_vigor(0.01)
	_check(is_equal_approx(actor.w_vigor_fire_bonus(), 0.15), "精神抖擞I攻速15%")
	var normal_interval: float = actor.fire_interval / actor._get_effective_fire_rate_mutiplier()
	_check(is_equal_approx(actor._get_effective_fire_interval(), normal_interval / 1.15), "射击间隔接入满储加速")
	_grant("w_vigor", 2)
	_check(is_equal_approx(actor.w_vigor_fire_bonus(), 0.3) and is_zero_approx(actor.w_vigor_basic_damage()), "II攻速30%，没有III伤害")
	_grant("w_vigor", 3)
	_check(is_equal_approx(actor.w_vigor_fire_bonus(), 0.5) and is_equal_approx(actor.w_vigor_basic_damage(), 1.0), "III攻速50%且普攻加1")
	actor._spawn_bullet(Vector2.RIGHT)
	var spawned: Variant = arena.get_child(arena.get_child_count() - 1)
	_check(is_equal_approx(spawned.damage, 2.0), "实际普通子弹获得III伤害")
	spawned.free()
	_grant("w_surprise", 1)
	_check(actor.try_place_time_bomb(), "真实技能成功放置")
	_check(is_zero_approx(actor.w_vigor_elapsed) and not actor.w_vigor_active(), "成功技能立即失去满储效果")
	actor.bomb_cells = gs.call("get_skill_capacity", "w")
	actor._update_w_vigor(9.0)
	_check(not actor.w_vigor_active(), "重新补满需要重新计时")
	actor._update_w_vigor(1.0)
	_check(actor.w_vigor_active(), "重新满储10秒再次获得效果")
	actor.bomb_cells -= 1
	_check(not actor.w_vigor_active(), "实时储存不满即使同帧也无增益")
	actor._update_w_vigor(0.0)
	_check(is_zero_approx(actor.w_vigor_elapsed), "储存不满清计时")
	_grant("w_checklist", 1)
	var victim: Variant = _enemy(Vector2.ZERO)
	actor.record_w_room_kill(victim, null)
	_check(is_zero_approx(actor.w_room_kill_bonus()), "非本人击杀不累计")
	actor.record_w_room_kill(victim, actor)
	actor.record_w_room_kill(victim, actor)
	_check(is_equal_approx(actor.w_room_kill_bonus(), 0.01), "本人同敌人只计一次")
	for index: int in range(18):
		var target: Variant = _enemy(Vector2(1000.0 + index * 10.0, 1000.0))
		actor.record_w_room_kill(target, actor)
	_check(actor.w_room_kills == 15 and is_equal_approx(actor.w_room_kill_bonus(), 0.15), "清单15层封顶")
	var carried: Dictionary = actor.capture_role_state()
	actor.restore_role_state(carried)
	_check(actor.w_room_kills == 0, "清单不携带到下一房间")
	_check(not _offers({}), "攻击1时弹射不出现")
	_check(not _offers({"w_attack":1}), "攻击1.5时弹射不出现")
	_check(_offers({"w_attack":2}), "攻击2时弹射出现")
	_check(_offers({"w_attack":2,"w_ricochet":1}), "升级弹射不被自身减伤锁死")
	for node: Node in get_nodes_in_group(&"enemy"):
		node.free()
	_grant("w_attack", 2)
	_grant("w_ricochet", 1)
	var first: Variant = _enemy(Vector2.ZERO)
	var second: Variant = _enemy(Vector2(50.0, 0.0))
	var third: Variant = _enemy(Vector2(100.0, 0.0))
	var bullet: Variant = _bullet(Vector2(-20.0, 0.0))
	_check(bullet.ricochet_remaining == 1 and is_equal_approx(bullet.damage, 1.0), "I快照弹射1次和伤害减1")
	bullet.hit_enemy(first)
	_check(not bullet._has_hit and bullet.ricochet_remaining == 0 and is_equal_approx(first.current_hp, 999.0), "首击弹射后仍存活")
	bullet.hit_enemy(first)
	_check(is_equal_approx(first.current_hp, 999.0), "同敌人不重复伤害")
	bullet.hit_enemy(second)
	_check(bullet._has_hit and is_equal_approx(second.current_hp, 999.0), "I第二目标后结束")
	_grant("w_ricochet", 2)
	bullet = _bullet(Vector2(-20.0, 0.0))
	bullet.hit_enemy(first)
	bullet.hit_enemy(second)
	_check(not bullet._has_hit and bullet.ricochet_remaining == 0, "II两次弹射后仍能命中第三个")
	bullet.hit_enemy(third)
	_check(bullet._has_hit and third.kill_credit() == actor, "第三次伤害归因原W并结束")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(8.0, 40.0)
	shape.shape = rectangle
	wall.add_child(shape)
	wall.position = Vector2(25.0, 0.0)
	arena.add_child(wall)
	await physics_frame
	bullet = _bullet(Vector2(-20.0, 0.0))
	bullet.hit_enemy(first)
	var hp_before_wall: float = second.current_hp
	_check(bullet._sweep_segment(Vector2(1.0, 0.0), Vector2(45.0, 0.0)) and bullet._has_hit, "弹射飞行仍被实际墙壁阻挡")
	_check(is_equal_approx(second.current_hp, hp_before_wall), "墙后目标不会因弹射穿墙受伤")
	await create_timer(1.0).timeout
	arena.queue_free()
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	await create_timer(0.15, true, false, true).timeout
	await process_frame
	print("W_ENERGY_RICOCHET checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
