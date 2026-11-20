## ===== 赏金额外掉落：单次抽签归属、实例寿命与III去除负面 =====
extends "res://_tools/tests/support/test_harness.gd"

var gs: Node ## 隔离本局，不触碰玩家档案。
var arena: Node2D ## 掉落所在真实场景。
var actor: Variant ## W击杀来源。
var enemy: Variant ## 保留正式掉落入口。

## 自动加载完成后再生成场地。
func _initialize() -> void:
	_run.call_deferred()

## 找到首个随机数处于指定概率区间的种子，不改正式入口掷骰次数。
func _seed_between(low: float, high: float) -> int:
	for candidate: int in range(1, 10000):
		seed(candidate)
		var roll: float = randf()
		if roll > low and roll < high:
			seed(candidate)
			return candidate
	_check(false, "存在可复现掉落种子")
	return 1

## 每个实例由正式Enemy入口生成，记录真实计时器与共享资源隔离。
func _drop(low: float, high: float, expected_count: int, expected_lifetime: float, label: String) -> void:
	_seed_between(low, high)
	enemy._try_drop_pickup(Vector2(1000.0, 1000.0))
	var drops: Array[Node] = get_nodes_in_group(&"pickup")
	_check(drops.size() == expected_count, label + " 数量")
	for drop: Node in drops:
		var timer: Timer = drop.get_node("LifetimeTimer") as Timer
		_check(is_equal_approx(timer.wait_time, expected_lifetime) and not timer.is_stopped(), label + " 真实寿命")
		drop.free()

## 覆盖逐级成长与自然掉落，非爆炸、非W和藏品加成隔离。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	actor = (load("res://scene/player.tscn") as PackedScene).instantiate()
	arena.add_child(actor)
	actor.set_physics_process(false)
	actor.position = Vector2(-1000.0, -1000.0)
	enemy = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.config = enemy.config.duplicate()
	enemy.config.pickup_drop_configs.assign([load("res://resources/pickups/pickup_medkit.tres")])
	enemy.config.pickup_drop_weights.clear()
	enemy.config.pickup_drop_chance = 0.2
	enemy.last_damage_source = weakref(actor)
	enemy.set_meta(&"kill_by_explosion", true)
	_check(bool(gs.call("grant_effect", "w_bounty_1")), "授予赏金I")
	_drop(0.01, 0.19, 1, 5.0, "I自然掉落不缩短")
	_drop(0.21, 0.34, 1, 2.5, "I赏金增量半寿命")
	_drop(0.36, 0.99, 0, 0.0, "I未达总掉率无掉落")
	_check(bool(gs.call("grant_effect", "w_bounty_2")), "授予赏金II")
	_drop(0.01, 0.19, 1, 5.0, "II自然掉落不缩短")
	_drop(0.36, 0.49, 1, 2.5, "II赏金增量半寿命")
	var chosen_seed: int = _seed_between(0.21, 0.49)
	randf()
	randf()
	var expected_next: float = randf()
	seed(chosen_seed)
	enemy._try_drop_pickup(Vector2(1000.0, 1000.0))
	_check(is_equal_approx(randf(), expected_next), "寿命归属未额外消耗随机数")
	for pickup: Node in get_nodes_in_group(&"pickup"):
		pickup.free()
	enemy.remove_meta(&"kill_by_explosion")
	_drop(0.21, 0.49, 0, 0.0, "非爆炸击杀无赏金增量")
	_drop(0.01, 0.19, 1, 5.0, "非爆炸自然掉落正常")
	enemy.set_meta(&"kill_by_explosion", true)
	var other: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	other.set_script(load("res://scene/actors/squad_actor.gd"))
	other.role_id = "kingslayer"
	arena.add_child(other)
	other.set_physics_process(false)
	other.position = Vector2(-1000.0, -1000.0)
	enemy.last_damage_source = weakref(other)
	_drop(0.21, 0.49, 0, 0.0, "其他角色爆炸不借用赏金")
	_drop(0.01, 0.19, 1, 5.0, "其他角色自然掉落正常")
	enemy.last_damage_source = weakref(actor)
	gs.set("collectibles", {"C003":1})
	var collectible_bonus: float = float((load("res://scene/items/collectible_catalog.gd") as Script).stat("drop_chance_bonus"))
	_check(collectible_bonus > 0.0, "藏品掉率加成有效")
	_drop(0.201, 0.2 + collectible_bonus * 0.99, 1, 5.0, "藏品加成掉落不是赏金增量")
	gs.set("collectibles", {})
	_check(bool(gs.call("grant_effect", "w_bounty_3")), "授予赏金III")
	_check(is_zero_approx(float(enemy._bounty_double_chance())), "III移除双份效果")
	_drop(0.21, 0.49, 1, 5.0, "III赏金增量恢复完整寿命")
	_drop(0.01, 0.19, 1, 5.0, "III自然掉落正常")
	var ordinary: Variant = (load("res://scene/pickup.tscn") as PackedScene).instantiate()
	ordinary.config = load("res://resources/pickups/pickup_medkit.tres")
	arena.add_child(ordinary)
	_check(is_equal_approx(ordinary.lifetime_timer.wait_time, 5.0), "其他掉落实例及共享场景保持原寿命")
	ordinary.free()
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	current_scene = null
	arena.queue_free()
	await process_frame
	await process_frame
	print("BOUNTY_LIFETIME_PASS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
