## ===== W 小丑盒子：效果联动、引信弹道与诱饵分级 =====
## 运行: godot --headless --path . --script res://_tools/tests/actors/test_w_box.gd
## 两组用例使用独立房间和独立 reset_run；断言标注 effects / tiers。
extends "res://_tools/tests/support/test_harness.gd"

const BOX_RADIUS: float = 96.0
const SNEAK_BLAST_PATH: String = "res://scene/effects/sneak_blast.gd"
const BURST_PATH: String = "res://scene/effects/w_box_burst_fx.gd"

var gs: Node
var room: Node
var w: Node
var ks: Node
var blast_count: int = 0 ## 奇袭小爆炸计数。
var bursts: int = 0 ## 盒子爆炸回执计数。
var _sneak_blast_script: Script = null
var _burst_script: Script = null
var _case_label: String = "setup" ## 失败所属机制组。

## autoload 就绪后运行整个角色机制组。
func _initialize() -> void:
	call_deferred("_run")

## 使用公共计数，并为两组机制保留独立失败标签。
func _check(value: bool, label: String) -> void:
	super._check(value, _case_label + ": " + label)

## 效果联动用例与场景辅助。
func _free_boxes() -> void:
	for node: Node in get_nodes_in_group(&"w_time_bomb"):
		node.queue_free()


## 放一个盒子并返回它（盒子只会同时存在一个，取组里第一个）。

## 效果联动用例与场景辅助。
func _place_box() -> Node:
	_free_boxes()
	await process_frame
	w.set("bomb_cells", 5)
	var placed: bool = bool(w.call("try_place_time_bomb"))
	_check(placed, "惊喜解锁后可以放置小丑盒子")
	if not placed:
		return null
	var boxes: Array[Node] = get_nodes_in_group(&"w_time_bomb")
	return boxes[0] if not boxes.is_empty() else null

## 效果联动用例与场景辅助。
func _watch_blasts(node: Node) -> void:
	if _sneak_blast_script == null:
		_sneak_blast_script = load(SNEAK_BLAST_PATH) as Script
	if node.get_script() == _sneak_blast_script:
		blast_count += 1


## 把 W 的临时 Buff 清干净，便于断言"大奖是否真的给了一个 Buff"。

## 效果联动用例与场景辅助。
func _reset_w_buffs() -> void:
	w.set("speed_buff_time_left", 0.0)
	w.set("rapid_buff_time_left", 0.0)
	w.set("damage_buff_time_left", 0.0)
	w.set("pierce_buff_time_left", 0.0)
	w.set("form_buff_time_left", 0.0)
	w.set("shield_cells", 0.0)
	w.set("_regen_pending", 0)


## W 身上是否有任意一种掉落道具 Buff 在生效。

## 效果联动用例与场景辅助。
func _w_buff_active() -> bool:
	return float(w.get("speed_buff_time_left")) > 0.0 or float(w.get("rapid_buff_time_left")) > 0.0 \
		or float(w.get("damage_buff_time_left")) > 0.0 or float(w.get("pierce_buff_time_left")) > 0.0 \
		or float(w.get("form_buff_time_left")) > 0.0 or float(w.get("shield_cells")) > 0.0 \
		or int(w.get("_regen_pending")) > 0


## 场上的掉落道具 / 清空 / 反复掷掉落（赏金统计用）。

## 效果联动用例与场景辅助。
func _live_pickups() -> Array[Node]:
	var found: Array[Node] = []
	for node: Node in get_nodes_in_group(&"pickup"):
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			found.append(node)
	return found

## 效果联动用例与场景辅助。
func _clear_pickups() -> void:
	for node: Node in _live_pickups():
		node.queue_free()
	await process_frame

## 效果联动用例与场景辅助。
func _count_drops(enemy: Node, attempts: int) -> int:
	await _clear_pickups()
	var baseline: int = _live_pickups().size()
	for index: int in range(attempts):
		enemy.call("_try_drop_pickup")
	var produced: int = _live_pickups().size() - baseline
	await _clear_pickups()
	return produced


## 14. 赏金 I~III（W）：只有"W 的爆炸击杀"才提高掉落概率，I/II 的额外掉落寿命减半，III 恢复正常。

## 效果联动用例与场景辅助。
func _test_bounty() -> void:
	_check(is_equal_approx(float(EffectCatalog.stat("w_bounty", 1, "drop_chance_bonus")), 0.15),
		"赏金I 数据（W）：+15% 掉落")
	_check(is_equal_approx(float(EffectCatalog.stat("w_bounty", 2, "drop_chance_bonus")), 0.30),
		"赏金II 数据（W）：+30% 掉落")
	_check(is_equal_approx(float(EffectCatalog.stat("w_bounty", 3, "drop_chance_bonus")), 0.30)
		and is_equal_approx(float(EffectCatalog.stat("w_bounty", 3, "bounty_lifetime_scale")), 1.0)
		and is_zero_approx(float(EffectCatalog.stat("w_bounty", 3, "double_drop_chance"))),
		"赏金III 数据（W）：+30% 且取消掉落寿命负面，无双份")
	_check(int(EffectCatalog.rarity("w_bounty", 3)) == 4, "赏金III 是 W 的 Lv4")

	## 真实路径：用盒子炸死一个 1HP 假人 → 留下"爆炸击杀"痕迹
	var box: Node = await _place_box()
	if box == null:
		return
	var victim: Node = _dummy(box.global_position + Vector2(16.0, 0.0), 1.0)
	box.call("_detonate")
	_check(bool(victim.get("is_dead")), "盒子爆炸炸死了假人")
	_check(victim.has_meta(&"kill_by_explosion"), "W 的爆炸击杀留下 kill_by_explosion 痕迹")
	_check(bool(victim.call("_bounty_eligible")), "爆炸击杀满足赏金条件")
	## 负对照：子弹击杀不留痕
	var shot_victim: Node = _dummy(box.global_position + Vector2(20.0, 24.0), 1.0)
	shot_victim.call("_take_damage", 9.0, w, &"direct")
	_check(bool(shot_victim.get("is_dead")) and not bool(shot_victim.call("_bounty_eligible")),
		"子弹击杀不算爆炸击杀，赏金不生效")
	victim.queue_free()
	shot_victim.queue_free()
	await process_frame

	## 统计：造一个"只靠赏金才会掉"的活假人（基础掉落概率 0）
	var dropper: Node = _dummy(Vector2(120.0, 140.0), 40.0)
	var config: Resource = (dropper.get("config") as Resource).duplicate()
	config.set("pickup_drop_chance", 0.0)
	dropper.set("config", config)
	dropper.set("last_damage_source", weakref(w))
	dropper.set_meta(&"kill_by_explosion", true)
	_check(bool(dropper.call("_bounty_eligible")), "爆炸击杀 + 有效来源 = 满足条件")
	_check(is_zero_approx(float(dropper.call("_bounty_drop_bonus"))), "没有赏金时掉落加成为 0")
	var before: int = _live_pickups().size()
	for index: int in range(40):
		dropper.call("_try_drop_pickup")
	_check(_live_pickups().size() == before, "基础概率 0 且没有赏金时一个都不掉")
	await _clear_pickups()

	_check(bool(gs.call("grant_effect", "w_bounty_1")), "授予赏金I")
	_check(is_equal_approx(float(dropper.call("_bounty_drop_bonus")), 0.15), "赏金I：+15%")
	var level_one: int = await _count_drops(dropper, 300)
	_check(level_one > 25 and level_one < 75, "赏金I：300 次里掉了 %d 个（期望约 45）" % level_one)

	_check(bool(gs.call("grant_effect", "w_bounty_2")), "授予赏金II")
	var level_two: int = await _count_drops(dropper, 300)
	_check(level_two > 60 and level_two < 120, "赏金II：300 次里掉了 %d 个（期望约 90）" % level_two)

	_check(bool(gs.call("grant_effect", "w_bounty_3")), "授予赏金III")
	_check(is_zero_approx(float(dropper.call("_bounty_double_chance"))), "赏金III：已移除双份效果")
	var level_three: int = await _count_drops(dropper, 300)
	_check(is_equal_approx(float(dropper.call("_bounty_drop_bonus")), 0.3), "赏金III 保持II的掉落率")
	_check(level_three > 60 and level_three < 120, "赏金III：300 次里掉了 %d 个（期望约 90）" % level_three)
	dropper.queue_free()
	await _clear_pickups()


## 9. 诱饵：盒子把附近敌人的移动目标吸引到自己身上。

## 效果联动用例与场景辅助。
func _test_decoy() -> void:
	_check(float(gs.call("get_role_series_stat", "w", "decoy", "decoy_radius")) == 0.0,
		"没有诱饵时吸引半径是 0")
	var box: Node = await _place_box()
	if box == null:
		return
	## 盒子放在 W 脚下会和"队员位置"重合，这里挪开 48px，才能区分"走向队员"与"走向盒子"
	box.set("global_position", w.global_position + Vector2(0.0, 48.0))
	var near: Node = _dummy(box.global_position + Vector2(100.0, 0.0))
	var far: Node = _dummy(box.global_position + Vector2(220.0, 0.0))
	box.call("_physics_process", 0.016)
	_check(near.get("_lure_target") == null, "没有诱饵时敌人不会被盒子吸引")
	_check(not bool(near.call("_lure_active")), "没有诱饵时吸引状态不生效")
	near.call("set_chase_player")
	var before: Vector2 = near.call("_get_nav_target_position")
	_check(before.distance_to(box.global_position) > 1.0, "没有诱饵时敌人走向的是队员而不是盒子")

	_check(bool(gs.call("grant_effect", "w_decoy")), "授予诱饵")
	box = await _place_box()
	if box == null:
		return
	box.set("global_position", w.global_position + Vector2(0.0, 48.0))
	var near2: Node = _dummy(box.global_position + Vector2(100.0, 0.0))
	var far2: Node = _dummy(box.global_position + Vector2(220.0, 0.0))
	box.call("_physics_process", 0.016)
	_check(near2.get("_lure_target") == box, "诱饵：112px 内的敌人被盒子吸引")
	_check(bool(near2.call("_lure_active")), "诱饵：吸引状态生效")
	near2.call("set_chase_player")
	var lured: Vector2 = near2.call("_get_nav_target_position")
	_check(lured.distance_to(box.global_position) < 1.0, "诱饵：敌人的移动目标变成盒子位置")
	_check(far2.get("_lure_target") == null, "诱饵：112px 外的敌人不受影响")
	## 盒子消失后吸引自动失效
	box.queue_free()
	await process_frame
	_check(not bool(near2.call("_lure_active")), "盒子没了之后吸引自动失效")
	near.queue_free()
	far.queue_free()
	near2.queue_free()
	far2.queue_free()
	await process_frame


## 10. 回收：把没炸的盒子收回来并返还一格技能储存。

## 效果联动用例与场景辅助。
func _test_recycle() -> void:
	w.set("bomb_cells", 1)
	_check(not bool(w.call("try_recycle_time_bomb")), "没有回收时收不回盒子")
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(gs.call("grant_effect", "w_recycle")), "授予回收")
	gs.set("crisis_level", CrisisLevel.default_level())
	_free_boxes()
	await process_frame
	_check(bool(w.call("try_place_time_bomb")), "回收：先手动放一个盒子（不经 _place_box，免得它改写储存）")
	var boxes: Array[Node] = get_nodes_in_group(&"w_time_bomb")
	if boxes.is_empty():
		return
	var box: Node = boxes[0]
	var capacity: int = int(gs.call("get_skill_capacity", "w"))
	_check(int(w.get("bomb_cells")) == 0, "放完盒子后储存归零")
	_check(bool(w.call("try_recycle_time_bomb")), "回收：把最近的盒子收回来")
	await process_frame
	_check(box == null or not is_instance_valid(box) or box.is_queued_for_deletion(),
		"回收：盒子被移除（没有引爆）")
	_check(int(w.get("bomb_cells")) == 1, "回收：返还一格技能储存（%d/%d）" % [int(w.get("bomb_cells")), capacity])
	## 已经引爆的盒子不能再回收
	w.set("bomb_cells", 1)
	_check(bool(w.call("try_place_time_bomb")), "回收：再放一个盒子")
	var second_boxes: Array[Node] = get_nodes_in_group(&"w_time_bomb")
	if not second_boxes.is_empty():
		second_boxes[0].call("detonate_by_fuse")
		_check(not bool(w.call("try_recycle_time_bomb")), "回收：已经引爆的盒子收不回来")
	_free_boxes()
	await process_frame


## 11. 引信：W 的子弹累计命中同一盒子达到阈值（引信I = 5 发）才提前引爆。
## 分级、遮挡、竞争细节在本组后半段验证。

## 效果联动用例与场景辅助。
func _test_fuse() -> void:
	var box: Node = await _place_box()
	if box == null:
		return
	var bullet: Node = _bullet(box.global_position + Vector2(-20.0, 0.0))
	bullet.call("_physics_process", 0.1)
	_check(box.get("_exploded") != true and int(box.get("fuse_hit_count")) == 0, "没有引信时子弹不会计数或引爆盒子")
	bullet.queue_free()
	_check(bool(gs.call("grant_effect", "w_fuse")), "授予引信I")
	box = await _place_box()
	if box == null:
		return
	var fuse_bullet: Node = _bullet(box.global_position + Vector2(-20.0, 0.0))
	fuse_bullet.call("_physics_process", 0.1)
	_check(box.get("_exploded") != true and int(box.get("fuse_hit_count")) == 1, "引信I：第1发只计数不引爆")
	_check(fuse_bullet.is_queued_for_deletion(), "引信：命中盒子的子弹被消耗")
	for index: int in range(4):
		var extra: Node = _bullet(box.global_position + Vector2(-20.0, 0.0))
		extra.call("_physics_process", 0.1)
	_check(box.get("_exploded") == true, "引信I：累计第5发提前引爆")
	_free_boxes()
	await process_frame


## 12. 奇袭：隐匿状态下 W 的子弹命中敌人时按概率产生小爆炸。

## 效果联动用例与场景辅助。
func _test_sneak_shot() -> void:
	var victim: Node = _dummy(Vector2(120.0, 96.0), 400.0)
	var point: Vector2 = victim.global_position
	## 负对照一：没有奇袭（有隐匿）不产生爆炸
	w.call("apply_stealth", 5.0)
	blast_count = 0
	for index: int in range(200):
		w.call("on_bullet_hit_enemy", victim, point)
	_check(blast_count == 0, "没有奇袭时隐匿射击不产生爆炸")
	## 负对照二：有奇袭但不在隐匿状态同样不产生爆炸
	_check(bool(gs.call("grant_effect", "w_sneak_shot_1")), "授予奇袭I")
	w.call("apply_stealth", 0.0)
	(w.get("status") as ActorStatus).break_stealth()
	blast_count = 0
	for index: int in range(200):
		w.call("on_bullet_hit_enemy", victim, point)
	_check(blast_count == 0, "没有隐匿时奇袭不触发")
	## 正例：隐匿 + 奇袭I（15%），统计断言
	w.call("apply_stealth", 60.0)
	blast_count = 0
	for index: int in range(300):
		w.call("on_bullet_hit_enemy", victim, point)
	var level_one: int = blast_count
	_check(level_one > 25 and level_one < 75, "奇袭I：300 次命中产生 %d 次爆炸（期望约 45）" % level_one)
	## 奇袭II（30%）
	_check(bool(gs.call("grant_effect", "w_sneak_shot_2")), "授予奇袭II")
	w.call("apply_stealth", 60.0)
	blast_count = 0
	for index: int in range(300):
		w.call("on_bullet_hit_enemy", victim, point)
	var level_two: int = blast_count
	_check(level_two > level_one, "奇袭II 的概率更高（%d vs %d）" % [level_two, level_one])
	_check(level_two > 65 and level_two < 115, "奇袭II：300 次命中产生 %d 次爆炸（期望约 90）" % level_two)
	## 爆炸本身的参数与真实伤害
	var hp_before: float = float(victim.get("current_hp"))
	w.call("_spawn_sneak_blast", point)
	await process_frame
	_check(float(victim.get("current_hp")) < hp_before, "奇袭小爆炸造成真实伤害（%.1f → %.1f）"
		% [hp_before, float(victim.get("current_hp"))])
	_check(blast_count >= 1, "爆炸节点确实被创建（%d）" % blast_count)
	victim.queue_free()
	await process_frame


## 13. 大奖（W，Lv3）：盒子爆炸后随机获得一种道具 Buff。

## 效果联动用例与场景辅助。
func _test_jackpot() -> void:
	_check(int(EffectCatalog.rarity("w_jackpot", 1)) == 3, "大奖现在是 Lv3")
	_check(EffectCatalog.pool_enabled("w_jackpot", 1), "Lv3 的大奖可以正常投放")
	_reset_w_buffs()
	_check(int(w.call("jackpot_pool_size")) == 0, "没有大奖时奖励池为空")
	w.call("on_clown_box_detonated", 0)
	_check(not _w_buff_active(), "没有大奖时爆炸不会白给 Buff")
	_check(bool(gs.call("grant_effect", "w_jackpot")), "授予大奖")
	_check(int(w.call("jackpot_pool_size")) >= 4, "大奖：奖励池里有 %d 种道具" % int(w.call("jackpot_pool_size")))
	_reset_w_buffs()
	var before: int = get_nodes_in_group(&"pickup").size() + get_nodes_in_group(&"enemy").size()
	## 奖励生成在远离队员的爆点，等待延迟生成时不会先被接触拾取。
	w.call("on_clown_box_detonated", 0, Vector2(2000, 2000))
	await process_frame
	_check(get_nodes_in_group(&"pickup").size() + get_nodes_in_group(&"enemy").size() == before + 1, "大奖：爆炸后生成一件道具或一名精英")
	var seen: Dictionary = {}
	for index: int in range(200):
		var config: PickupConfig = w.call("_roll_jackpot_config")
		if config != null:
			seen[config.resource_path] = true
	_check(seen.size() >= 4, "大奖：200 次抽取覆盖 %d 种道具（真的在随机）" % seen.size())
	_reset_w_buffs()

## 分级、弹道与终结竞争用例。
func _watch(node: Node) -> void:
	if _burst_script == null:
		_burst_script = load(BURST_PATH) as Script
	if node.get_script() == _burst_script:
		bursts += 1

## 清掉场上所有盒子。

## 分级、弹道与终结竞争用例。
func _clear_boxes() -> void:
	for node: Node in get_nodes_in_group(&"w_time_bomb"):
		node.queue_free()
	await process_frame

## 通过 W 的正式入口放一个盒子并挪到 point；自然倒计时拉长，避免测试等待帧时自然爆炸干扰。

## 分级、弹道与终结竞争用例。
func _deploy(point: Vector2) -> Node2D:
	w.set("bomb_cells", 5)
	var before: Array[Node] = get_nodes_in_group(&"w_time_bomb")
	_check(bool(w.call("try_place_time_bomb")), "正式入口放置盒子")
	for node: Node in get_nodes_in_group(&"w_time_bomb"):
		if not before.has(node):
			var box: Node2D = node as Node2D
			box.global_position = point
			box.set("fuse", 30.0)
			return box
	return null

## 一发真实子弹（不自动飞行），按测试手动推进一段弹道。

## 分级、弹道与终结竞争用例。
func _bullet(position: Vector2, direction: Vector2 = Vector2.RIGHT, source: Node = null) -> Node:
	var bullet: Node = (load("res://scene/bullet.tscn") as PackedScene).instantiate()
	room.add_child(bullet)
	bullet.set_physics_process(false)
	bullet.call("set_damage_source", w if source == null else source)
	bullet.set("damage", 1.0)
	bullet.call("setup", direction)
	bullet.global_position = position
	return bullet

## 从盒子左侧 20px 处向右飞 32px（穿过盒子命中圈）的一发子弹。

## 分级、弹道与终结竞争用例。
func _shoot_into(box: Node2D, source: Node = null) -> Node:
	var bullet: Node = _bullet(box.global_position + Vector2(-20.0, 0.0), Vector2.RIGHT, source)
	bullet.call("_physics_process", 0.1)
	return bullet

## 静止假人敌人（受击区域在敌人层，可挡子弹）。

## 分级、弹道与终结竞争用例。
func _dummy(position: Vector2, hp: float = 99.0) -> Node2D:
	var enemy: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = position
	enemy.set("max_hp", int(hp))
	enemy.set("current_hp", hp)
	return enemy

## 运行时墙体：世界层（layer 1）的小方块。

## 分级、弹道与终结竞争用例。
func _wall(position: Vector2) -> StaticBody2D:
	var body: StaticBody2D = StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(4, 24)
	shape.shape = rect
	body.add_child(shape)
	room.add_child(body)
	body.global_position = position
	return body

## 数据层：系列、等级、稀有度、参数与前置。

## 分级、弹道与终结竞争用例。
func _data() -> void:
	_check(EffectCatalog.levels_of("w_fuse") == [1, 2] and EffectCatalog.levels_of("w_decoy") == [1, 2], "引信/诱饵都是两级系列，内部 id 不变")
	_check(int(EffectCatalog.rarity("w_fuse", 1)) == 1 and int(EffectCatalog.rarity("w_fuse", 2)) == 2, "引信I 稀有度1、II 稀有度2")
	_check(int(EffectCatalog.rarity("w_decoy", 1)) == 2 and int(EffectCatalog.rarity("w_decoy", 2)) == 3, "诱饵I 稀有度2、II 稀有度3")
	_check(is_equal_approx(EffectCatalog.stat("w_fuse", 1, "fuse_hits_required"), 5.0) and is_equal_approx(EffectCatalog.stat("w_fuse", 2, "fuse_hits_required"), 2.0), "引信阈值 5 / 2")
	_check(is_equal_approx(EffectCatalog.stat("w_fuse", 1, "fuse_bullet_radius"), EffectCatalog.stat("w_fuse", 2, "fuse_bullet_radius")), "引信II 命中半径同I")
	_check(is_equal_approx(EffectCatalog.stat("w_decoy", 1, "decoy_radius"), 112.0) and is_equal_approx(EffectCatalog.stat("w_decoy", 2, "decoy_radius"), 240.0), "诱饵半径 112 / 240（II 独立覆盖I）")
	_check(is_equal_approx(EffectCatalog.stat("w_decoy", 1, "decoy_hit_interval"), 0.75) and is_equal_approx(EffectCatalog.stat("w_decoy", 2, "decoy_hit_interval"), 0.375), "诱饵拆除间隔 0.75 / 0.375")
	_check(is_equal_approx(EffectCatalog.stat("w_decoy", 2, "decoy_seconds"), EffectCatalog.stat("w_decoy", 1, "decoy_seconds")), "诱饵II 未列明参数保持原值")
	_check(str(EffectCatalog.level_row("w_fuse", 1).get("display", "")) == "引信I" and str(EffectCatalog.level_row("w_decoy", 2).get("display", "")) == "诱饵II", "正式名称带等级")
	_check((EffectCatalog.series_row("w_fuse").get("requires", {}) as Dictionary).get("w_surprise", 0) == 1, "引信前置：需要小丑盒子（惊喜I）")
	_check((EffectCatalog.series_row("w_decoy").get("requires", {}) as Dictionary).get("w_surprise", 0) == 1, "诱饵前置：需要小丑盒子（惊喜I）")

## 候选资格：没有盒子不出引信；有盒子才出 I；II 必须已有 I。

## 分级、弹道与终结竞争用例。
func _eligibility() -> void:
	var base: Dictionary = {"stage": "late", "chapter": 3, "pool_type": "build", "unlocked": {"w": true, "kingslayer": false, "skull": false}}
	var none: Dictionary = base.duplicate(true)
	none["role_effects"] = {"w": {}}
	var ids: Array[String] = _candidate_ids(none)
	_check(not ids.has("w_fuse_1") and not ids.has("w_fuse_2"), "没有惊喜I 时候选里没有引信")
	_check(not ids.has("w_decoy_1") and not ids.has("w_decoy_2") and ids.has("w_surprise_1"), "没有惊喜I 时诱饵不出，由惊喜I 代替")
	var boxed: Dictionary = base.duplicate(true)
	boxed["role_effects"] = {"w": {"w_surprise": 1}}
	ids = _candidate_ids(boxed)
	_check(ids.has("w_fuse_1") and not ids.has("w_fuse_2"), "有盒子后可出引信I，II 需先有 I")
	var owned: Dictionary = base.duplicate(true)
	owned["role_effects"] = {"w": {"w_surprise": 1, "w_fuse": 1, "w_decoy": 1}}
	ids = _candidate_ids(owned)
	_check(ids.has("w_fuse_2") and not ids.has("w_fuse_1"), "已有引信I：只出 II（覆盖式）")
	_check(ids.has("w_decoy_2"), "已有诱饵I：后期可出 II")

## 候选 effect_id 列表（只读引擎，不改权重）。

## 分级、弹道与终结竞争用例。
func _candidate_ids(request: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for row: Variant in EffectPoolEngine.candidate_weights(request):
		result.append(str((row as Dictionary)["effect_id"]))
	return result

## 引信I/II：计数、阈值、隔离、快照、来源。

## 分级、弹道与终结竞争用例。
func _fuse_counts() -> void:
	await _clear_boxes()
	var plain: Node2D = _deploy(w.global_position + Vector2(0, 48))
	var through: Node = _shoot_into(plain)
	_check(int(plain.get("fuse_hits_required")) == 0 and int(plain.get("fuse_hit_count")) == 0 and not through.is_queued_for_deletion(), "未持有引信：子弹不计数、照常飞过")
	through.queue_free()
	_check(bool(gs.call("grant_effect", "w_fuse_1")), "授予引信I")
	var first: Node2D = _deploy(w.global_position + Vector2(0, 48))
	var second: Node2D = _deploy(w.global_position + Vector2(0, 96))
	_check(int(first.get("fuse_hits_required")) == 5 and int(second.get("fuse_hits_required")) == 5, "部署时快照阈值 5")
	var fuse_before: float = float(first.get("fuse"))
	for index: int in range(4):
		var bullet: Node = _shoot_into(first)
		_check(bullet.is_queued_for_deletion() and int(first.get("fuse_hit_count")) == index + 1, "引信I 第%d发：子弹被消耗、计数 %d" % [index + 1, index + 1])
		_check(first.get("_exploded") != true, "引信I 第%d发不引爆" % (index + 1))
	_check(float(first.get("fuse")) <= fuse_before, "命中不重置/延长自然倒计时")
	_check(int(second.get("fuse_hit_count")) == 0, "多个盒子计数隔离")
	## 同一颗子弹重复回调不重复计数
	_check(bool(first.call("receive_fuse_hit", 777)) and not bool(first.call("receive_fuse_hit", 777)), "同一子弹 id 第二次回调被拒")
	_check(first.get("_exploded") == true and int(first.get("fuse_hit_count")) == 5, "第5次命中提前引爆")
	_check(bursts == 1, "提前引爆只产生一次爆炸回执（%d）" % bursts)
	_check(not bool(first.call("receive_fuse_hit", 778)) and not bool(first.call("detonate_by_fuse")), "引爆后不再计数、不再二次引爆")
	## 非 W 来源不计数；切主控不改变在飞 W 子弹身份
	var foreign: Node = _shoot_into(second, ks)
	_check(int(second.get("fuse_hit_count")) == 0 and not foreign.is_queued_for_deletion(), "弑君者来源的子弹不计数")
	foreign.queue_free()
	var previous_role: String = str(gs.get("squad_controlled_role"))
	gs.set("squad_controlled_role", "kingslayer")
	_shoot_into(second)
	_check(int(second.get("fuse_hit_count")) == 1, "切主控后 W 子弹仍计数（来源不随主控改变）")
	gs.set("squad_controlled_role", previous_role)
	## 房内升级：旧盒子保持旧阈值，新盒子用新阈值
	_check(bool(gs.call("grant_effect", "w_fuse_2")), "授予引信II")
	_check(int(second.get("fuse_hits_required")) == 5, "旧盒子保持部署时阈值 5，不会因升级自动触发")
	_shoot_into(second)
	_check(second.get("_exploded") != true and int(second.get("fuse_hit_count")) == 2, "旧盒子第2发不爆")
	var fast: Node2D = _deploy(w.global_position + Vector2(-80, 48))
	_check(int(fast.get("fuse_hits_required")) == 2, "新盒子阈值 2")
	_shoot_into(fast)
	_check(fast.get("_exploded") != true, "引信II 第1发不爆")
	_shoot_into(fast)
	_check(fast.get("_exploded") == true, "引信II 第2发引爆")
	await _clear_boxes()

## 找一条左右各 140px 都没有墙/敌人的水平通道中心，避免地图自带墙体干扰遮挡用例。

## 分级、弹道与终结竞争用例。
func _open_lane() -> Vector2:
	var space: PhysicsDirectSpaceState2D = (room as Node2D).get_world_2d().direct_space_state if room is Node2D else w.get_world_2d().direct_space_state
	for dy: int in [64, 96, 128, 32, -32, -64, 160, 192]:
		for dx: int in [0, 64, -64, 128, -128]:
			var center: Vector2 = w.global_position + Vector2(dx, dy)
			var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(center + Vector2(-140, 0), center + Vector2(140, 0), 1 | 8)
			query.collide_with_areas = true
			query.collide_with_bodies = true
			query.hit_from_inside = true
			if space.intersect_ray(query).is_empty():
				return center
	_check(false, "找不到无遮挡的测试通道")
	return w.global_position + Vector2(0, 64)

## 弹道：墙/更近敌人遮挡、穿透弹、高速越盒、枪口起始段、圈内出发。

## 分级、弹道与终结竞争用例。
func _fuse_paths() -> void:
	bursts = 0
	var origin: Vector2 = _open_lane()
	var box: Node2D = _deploy(origin)
	var wall: StaticBody2D = _wall(origin + Vector2(-14, 0))
	await physics_frame
	await physics_frame
	var blocked: Node = _bullet(origin + Vector2(-30, 0))
	blocked.call("_physics_process", 0.1)
	_check(int(box.get("fuse_hit_count")) == 0 and blocked.is_queued_for_deletion(), "墙挡在盒子前：不计数，子弹撞墙消失")
	wall.queue_free()
	await physics_frame
	await physics_frame
	var shield: Node2D = _dummy(origin + Vector2(-16, 0))
	await physics_frame
	await physics_frame
	var hp_before: float = float(shield.get("current_hp"))
	var stopped: Node = _bullet(origin + Vector2(-40, 0))
	stopped.call("_physics_process", 0.15)
	_check(int(box.get("fuse_hit_count")) == 0 and float(shield.get("current_hp")) < hp_before, "更近的敌人先挨打，盒子不计数（计数%d 敌血%.1f→%.1f）" % [int(box.get("fuse_hit_count")), hp_before, float(shield.get("current_hp"))])
	var piercing: Node = _bullet(origin + Vector2(-40, 0))
	piercing.set("pierce_remaining", 2)
	piercing.call("_physics_process", 0.15)
	_check(int(box.get("fuse_hit_count")) == 1 and piercing.is_queued_for_deletion(), "穿透弹打穿前方敌人后在盒子处终结并计一次（计数%d）" % int(box.get("fuse_hit_count")))
	shield.queue_free()
	box.queue_free()
	await physics_frame
	await physics_frame
	var crossed: Node2D = _deploy(origin)
	var fast: Node = _bullet(origin + Vector2(-100, 0))
	fast.call("_physics_process", 0.5)
	_check(int(crossed.get("fuse_hit_count")) == 1 and fast.is_queued_for_deletion(), "高速一帧越过盒子仍计数（计数%d）" % int(crossed.get("fuse_hit_count")))
	crossed.queue_free()
	await process_frame
	## 枪口起始段：W 中心在圈外 14px，中心→枪口一段穿过盒子
	var muzzled: Node2D = _deploy(origin)
	var muzzle: Node = _bullet(origin + Vector2(-14, 0))
	muzzle.call("launch_from", origin + Vector2(-14, 0), origin + Vector2(4, 0))
	_check(int(muzzled.get("fuse_hit_count")) == 1 and muzzle.is_queued_for_deletion(), "枪口起始段穿过盒子即计数")
	_check(bursts == 0, "未达阈值没有任何爆炸回执（%d）" % bursts)
	muzzled.queue_free()
	await process_frame
	## W 站在盒子上开枪：从圈内出发是在离开盒子
	var standing: Node2D = _deploy(origin + Vector2(0, 40))
	var leaving: Node = _bullet(standing.global_position)
	leaving.call("launch_from", standing.global_position, standing.global_position + Vector2(18, 0))
	_check(int(standing.get("fuse_hit_count")) == 0 and not leaving.is_queued_for_deletion(), "从盒子圈内出发不计数")
	leaving.queue_free()
	await _clear_boxes()

## 终结竞争：自然爆/引信爆/回收/被拆只取第一个结果。

## 分级、弹道与终结竞争用例。
func _races() -> void:
	bursts = 0
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(gs.call("grant_effect", "w_recycle")), "授予回收")
	gs.set("crisis_level", CrisisLevel.default_level())
	var natural: Node2D = _deploy(w.global_position + Vector2(0, 40))
	natural.set("fuse", 0.001)
	natural.call("_physics_process", 0.01)
	_check(natural.get("_exploded") == true and bursts == 1, "自然倒计时到期照常爆炸")
	_check(not bool(natural.call("receive_fuse_hit", 900)) and not bool(natural.call("detonate_by_fuse")) and not bool(natural.call("try_recycle")), "自然爆后引信/回收全部失效")
	natural.call("take_damage", 9.0, &"melee")
	_check(bursts == 1, "自然爆后不重复回执")
	await _clear_boxes()
	var recycled: Node2D = _deploy(w.global_position)
	var cells: int = int(w.get("bomb_cells"))
	_check(bool(w.call("try_recycle_time_bomb")), "回收未爆盒子")
	_check(not bool(recycled.call("receive_fuse_hit", 901)) and not bool(recycled.call("detonate_by_fuse")), "同帧回收后引信不能再引爆")
	recycled.set("fuse", 0.0)
	recycled.call("_physics_process", 0.01)
	_check(recycled.get("_exploded") != true and bursts == 1, "回收后自然倒计时也不再爆炸")
	_check(not bool(w.call("try_recycle_time_bomb")) and int(w.get("bomb_cells")) <= cells + 1, "回收不重复返还充能")
	await _clear_boxes()

## 诱饵I/II：半径、拆除间隔、半心伤害、法抗、被拆结果、引用释放。

## 分级、弹道与终结竞争用例。
func _decoy() -> void:
	bursts = 0
	_check(bool(gs.call("grant_effect", "w_decoy_1")), "授予诱饵I")
	var center: Vector2 = w.global_position + Vector2(0, 48)
	var box: Node2D = _deploy(center)
	_check(is_equal_approx(float(box.get("decoy_radius")), 112.0) and is_equal_approx(float(box.get("decoy_hit_interval")), 0.75), "诱饵I：112px / 0.75 秒")
	var inside: Node2D = _dummy(center + Vector2(110, 0))
	var outside: Node2D = _dummy(center + Vector2(170, 0))
	box.call("_update_decoy")
	_check(inside.get("_lure_target") == box and outside.get("_lure_target") == null, "诱饵I：110px 吸引、170px 不吸引")
	var extras: Array[Node2D] = []
	for index: int in range(15):
		extras.append(_dummy(center + Vector2(30 + index * 4, 0)))
	box.call("_update_decoy")
	var lured: int = 0
	for enemy: Node2D in extras:
		if enemy.get("_lure_target") == box:
			lured += 1
	_check(lured == 4, "诱饵I共占用5个名额，已受诱的敌人继续保留名额")
	for enemy: Node2D in extras:
		enemy.queue_free()
	var hits_one: int = _count_hits(box)
	await _clear_boxes()
	inside.queue_free()
	outside.queue_free()
	_check(bool(gs.call("grant_effect", "w_decoy_2")), "授予诱饵II")
	gs.get("collectibles")["C026"] = 1
	box = _deploy(center)
	_check(is_equal_approx(float(box.get("decoy_radius")), 240.0) and is_equal_approx(float(box.get("decoy_hit_interval")), 0.375), "诱饵II：240px / 0.375 秒")
	_check(float(box.get("radius")) > 96.0 * 0.6 + 0.01 and is_equal_approx(float(box.get("decoy_radius")), 240.0), "C026 只扩大爆炸半径（%.1f），不扩大吸引半径" % float(box.get("radius")))
	gs.get("collectibles").erase("C026")
	inside = _dummy(center + Vector2(230, 0))
	outside = _dummy(center + Vector2(250, 0))
	box.call("_update_decoy")
	_check(inside.get("_lure_target") == box and outside.get("_lure_target") == null, "诱饵II：230px 吸引、250px 不吸引")
	_check(is_equal_approx(float(box.get("current_hp")), float(w.get("current_hp")) + 0.5), "诱饵II盒子生命+0.5")
	extras.clear()
	for index: int in range(15):
		extras.append(_dummy(center + Vector2(30 + index * 4, 0)))
	box.call("_update_decoy")
	lured = 0
	for enemy: Node2D in extras:
		if enemy.get("_lure_target") == box:
			lured += 1
		enemy.queue_free()
	_check(lured == 11, "诱饵II共占用12个名额")
	var hits_two: int = _count_hits(box)
	_check(hits_one == 2 and hits_two == 4, "同样 1.5 秒连续攻击：I 被打 %d 次、II 被打 %d 次（II 更易拆）" % [hits_one, hits_two])
	## 半心伤害与法抗：0.5 物理伤害扣 0.5；法伤被抗到0不扣
	box.set("_decoy_hit_left", 0.0)
	box.set("current_hp", 3.0)
	box.set("shield_cells", 0.0)
	box.set("defense", 0.0)
	box.set("magic_resistance", 1.0)
	box.call("take_damage", 0.5, &"melee")
	_check(is_equal_approx(float(box.get("current_hp")), 2.5), "半心物理伤害按 0.5 结算")
	box.set("_decoy_hit_left", 0.0)
	box.call("take_damage", 1.0, &"spell")
	_check(is_equal_approx(float(box.get("current_hp")), 2.5) and is_equal_approx(float(box.get("shield_cells")), 0.0), "法伤被法抗抵到 0 不扣生命/护盾")
	## 引信命中不是拆除，不扣盒子生命
	if int(box.get("fuse_hits_required")) > 0:
		box.call("receive_fuse_hit", 950)
		_check(is_equal_approx(float(box.get("current_hp")), 2.5), "引信命中不扣盒子生命")
	## 被拆：不爆炸、不回执、不回收充能、W 不掉血
	var w_hp: float = float(w.get("current_hp"))
	var w_cells: int = int(w.get("bomb_cells"))
	box.set("_decoy_hit_left", 0.0)
	box.set("current_hp", 0.5)
	box.call("take_damage", 2.0, &"melee")
	_check(box.is_queued_for_deletion() and box.get("_exploded") != true and bursts == 0, "被拆移除盒子，不触发爆炸回执")
	_check(not bool(box.call("detonate_by_fuse")) and not bool(box.call("try_recycle")), "被拆后不能再引爆或回收")
	_check(is_equal_approx(float(w.get("current_hp")), w_hp) and int(w.get("bomb_cells")) == w_cells, "W 不掉血、不返还充能")
	await process_frame
	_check(not bool(inside.call("_lure_active")) and inside.get("_lure_target") == null, "盒子消失后敌人恢复正常目标、无悬空引用")
	inside.queue_free()
	outside.queue_free()
	await _clear_boxes()

## 1.5 秒内以 0.125 秒步长连续攻击，统计盒子实际受伤次数（全局受击间隔）。

## 分级、弹道与终结竞争用例。
func _count_hits(box: Node2D) -> int:
	box.set("current_hp", 99.0)
	box.set("shield_cells", 0.0)
	box.set("defense", 0.0)
	box.set("_decoy_hit_left", 0.0)
	var hits: int = 0
	var step: float = 0.125
	for index: int in range(12):
		var before: float = float(box.get("current_hp"))
		box.call("take_damage", 1.0, &"melee")
		if float(box.get("current_hp")) < before:
			hits += 1
		box.set("_decoy_hit_left", maxf(0.0, float(box.get("_decoy_hit_left")) - step))
	return hits

## 惊喜IV 仍在盒子存在时禁射；引信不授权额外射击。

## 分级、弹道与终结竞争用例。
func _surprise_four_gate() -> void:
	_check(bool(gs.call("grant_effect", "w_surprise_2")) and bool(gs.call("grant_effect", "w_surprise_3")) and bool(gs.call("grant_effect", "w_surprise_4")), "授予惊喜IV")
	var box: Node2D = _deploy(w.global_position + Vector2(0, 48))
	_check(not bool(w.call("_fire_bullets", Vector2.RIGHT)), "惊喜IV：盒子存在时 W 仍不能射击（引信不改此代价）")
	box.queue_free()
	await process_frame

## 主流程。

## 创建真实奖励房与两名队员，供每个机制组独立使用。
func _setup_room() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	change_scene_to_file("res://scene/floor1/floor1_reward.tscn")
	await scene_changed
	room = current_scene
	for index: int in range(8):
		await process_frame
	var squad: Node = room.get_node_or_null("MainlineSquad")
	if squad != null:
		squad.set_process(false)
		squad.set_physics_process(false)
		var dialogue: Node = squad.get("_dialogue")
		if dialogue != null:
			dialogue.set_process(false)
			for index: int in range(12):
				if not bool(dialogue.call("is_playing")):
					break
				dialogue.call("_process", 30.0)
		squad.set("cinematic", false)
		var party: Array = squad.get("members")
		if party.size() >= 2:
			ks = party[1]
	## 奖励房遗物列在搜刮页并暂停场景树：等搜刮展开后关闭，避免暂停挡住投放。
	var flow: Node = room.get_node_or_null("EarlyFloorFlow")
	var loot_ui: Node = flow.get("loot_ui") as Node if flow != null else null
	for index: int in range(30):
		if loot_ui == null or str(loot_ui.get("phase")) != "closed":
			break
		await process_frame
	if loot_ui != null and str(loot_ui.get("phase")) != "closed":
		loot_ui.call("close_loot")
	w = room.get_node("Player")
	w.set_physics_process(false)
	w.set("bomb_cells", 5)
	_check(ks != null, "本房有弑君者作为支援或非W来源")


## 释放用例房间，再清空本局状态，避免效果跨组污染。
func _cleanup_room() -> void:
	if node_added.is_connected(_watch_blasts):
		node_added.disconnect(_watch_blasts)
	if node_added.is_connected(_watch):
		node_added.disconnect(_watch)
	room.queue_free()
	await process_frame
	gs.call("reset_run")
	w = null
	ks = null
	room = null
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	await create_timer(0.3).timeout

## 效果联动：解锁、爆炸、隐匿、回收、赏金与大奖。
func _effects_case() -> void:

	# 1. 没有惊喜就没有盒子
	_check(not bool(gs.get("w_bomb_unlocked")), "未获得惊喜I 时盒子不可用")
	_check(not bool(w.call("try_place_time_bomb")), "未获得惊喜I 时不能放盒子")

	# 2. 惊喜I：解锁 + 半径只有 60%
	_check(bool(gs.call("grant_effect", "w_surprise")), "授予惊喜I")
	_check(bool(gs.get("w_bomb_unlocked")), "惊喜I 解锁盒子")
	var box: Node = await _place_box()
	if box != null:
		_check(is_equal_approx(float(box.get("radius")), BOX_RADIUS * 0.6),
			"惊喜I 半径 = 60%%（实际 %.1f）" % float(box.get("radius")))
		_check(int(box.get("hits")) == 1 and int(box.get("break_levels")) == 0, "惊喜I 单段、不破防")
		_check(is_equal_approx(float(box.get("damage")), 3.0), "惊喜I 伤害 3.0（实际 %.1f）" % float(box.get("damage")))

	# 3. 惊喜II：半径回满 + 伤害 +1
	_check(bool(gs.call("grant_effect", "w_surprise_2")), "授予惊喜II")
	box = await _place_box()
	if box != null:
		_check(is_equal_approx(float(box.get("radius")), BOX_RADIUS), "惊喜II 半径回满 96")
		_check(is_equal_approx(float(box.get("damage")), 4.0), "惊喜II 伤害 4.0")

	# 4. 惊喜III：再扩 30% + 爆炸施加破防
	_check(bool(gs.call("grant_effect", "w_surprise_3")), "授予惊喜III")
	box = await _place_box()
	if box != null:
		_check(is_equal_approx(float(box.get("radius")), BOX_RADIUS * 1.17), "惊喜III 半径 117%%")
		_check(int(box.get("break_levels")) == 1, "惊喜III 爆炸施加 1 级破防")

	# 5. 惊喜IV：伤害再 +1、连续 3 段
	_check(bool(gs.call("grant_effect", "w_surprise_4")), "授予惊喜IV")
	box = await _place_box()
	if box != null:
		_check(is_equal_approx(float(box.get("damage")), 5.0), "惊喜IV 伤害 5.0（累计 +2）")
		_check(int(box.get("hits")) == 3, "惊喜IV 连续 3 段")

	# 6. 震荡：爆炸晕眩 + 余波：爆炸后减速区
	## 注意：震荡的 max_direct_drop_level = 2，所以按系列 id 授予会直接给 II（追赶区）；
	## 想要 I 必须明确授予 w_shock_1。
	_check(bool(gs.call("grant_effect", "w_shock_1")), "授予震荡I")
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(gs.call("grant_effect", "w_aftermath")), "授予余波")
	gs.set("crisis_level", CrisisLevel.default_level())
	box = await _place_box()
	if box != null:
		_check(is_equal_approx(float(box.get("stun_seconds")), 0.5), "震荡I = 晕眩 0.5 秒")
		_check(is_equal_approx(float(box.get("slow_seconds")), 3.0), "余波 = 3 秒减速区")
		var dummy: Node = _dummy(box.global_position + Vector2(20.0, 0.0))
		box.call("_detonate")
		_check(bool(dummy.call("is_stunned")), "爆炸把敌人晕眩")
		_check(int(dummy.call("defense_break_level")) >= 1, "爆炸同时施加破防")
		_check(float(dummy.get("current_hp")) < 99.0, "爆炸造成伤害")
		_check(not get_nodes_in_group(&"slow_field").is_empty(), "余波留下减速力场")
		dummy.queue_free()

	# 7. 烟尘：一次炸到多个敌人 → W 隐匿
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(gs.call("grant_effect", "w_smoke")), "授予烟尘")
	gs.set("crisis_level", CrisisLevel.default_level())
	box = await _place_box()
	if box != null:
		var first: Node = _dummy(box.global_position + Vector2(16.0, 0.0))
		var second: Node = _dummy(box.global_position + Vector2(-16.0, 0.0))
		box.call("_detonate")
		_check(bool(w.call("is_stealthed")), "炸到 2 名敌人后 W 获得隐匿")
		first.queue_free()
		second.queue_free()

	# 8. 支援阿尔法：W 与弑君者一起隐匿
	w.call("apply_stealth", 0.0)
	w.set("status", w.get("status"))
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(gs.call("grant_effect", "w_support_alpha")), "授予支援阿尔法")
	gs.set("crisis_level", CrisisLevel.default_level())
	box = await _place_box()
	if box != null:
		var dummy_a: Node = _dummy(box.global_position + Vector2(16.0, 0.0))
		box.call("_detonate")
		_check(bool(w.call("is_stealthed")), "支援阿尔法：W 隐匿")
		_check(ks != null and bool(ks.call("is_stealthed")), "支援阿尔法：弑君者也隐匿")
		dummy_a.queue_free()

	# 9~13. W 剩下的五个效果：诱饵 / 回收 / 引信 / 奇袭 / 大奖
	await _test_decoy()
	await _test_recycle()
	await _test_fuse()
	await _test_sneak_shot()
	await _test_bounty()
	await _test_jackpot()


## 分级机制：资格、阈值快照、弹道遮挡与终结竞争。
func _tiers_case() -> void:
	_data()
	_eligibility()
	_check(bool(gs.call("grant_effect", "w_surprise")), "授予惊喜I（获得小丑盒子）")
	await _fuse_counts()
	await _fuse_paths()
	await _races()
	await _decoy()
	await _surprise_four_gate()

## 在同一入口依次运行独立房间，汇总所有真实断言。
func _run() -> void:
	_case_label = "effects"
	await _setup_room()
	node_added.connect(_watch_blasts)
	await _effects_case()
	await _cleanup_room()
	_case_label = "tiers"
	await _setup_room()
	node_added.connect(_watch)
	await _tiers_case()
	await _cleanup_room()
	print("W_BOX_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
