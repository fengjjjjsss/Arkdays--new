## ===== W盒子联动：替身分伤、换形与破片 =====
extends RefCounted

## 只返回该W仍未终结的最近盒子，不借用其他来源的装备。
static func nearest_box(actor: Player) -> Node2D:
	var nearest: Node2D = null
	var best: float = INF
	for node: Node in actor.get_tree().get_nodes_in_group(&"w_time_bomb"):
		var box: Node2D = node as Node2D
		if box == null or box.is_queued_for_deletion() or box.get("source") != actor or box.get("_finished") == true or box.get("_exploded") == true:
			continue
		var gap: float = actor.global_position.distance_squared_to(box.global_position)
		if gap < best:
			best = gap
			nearest = box
	return nearest

## 防御后、护盾前分担一次伤害；致命替身优先且必定损坏盒子。
static func redirect(actor: Player, amount: float) -> float:
	if actor.effect_role() != "w" or GameState.get_effect_level("w", "w_substitute") <= 0:
		return amount
	var box: Node2D = nearest_box(actor)
	if box == null:
		return amount
	var lethal: bool = amount >= actor.current_hp + actor.shield_cells
	if lethal and GameState.get_role_series_stat("w", "substitute", "substitute_lethal") > 0.0:
		box.call("absorb_substitute_damage", amount, true)
		return 0.0
	var chance: float = GameState.get_role_series_stat("w", "substitute", "substitute_chance")
	if CombatRules.rng().randf() >= chance:
		return amount
	var shared: float = amount * GameState.get_role_series_stat("w", "substitute", "substitute_share")
	box.call("absorb_substitute_damage", shared, false)
	return maxf(0.0, amount - shared)

## R换形失败不移动、不耗冷却；台上W先原子释放占位，再落到盒子处。
static func swap(actor: Player) -> bool:
	if actor.effect_role() != "w" or GameState.get_effect_level("w", "w_shapeshift") <= 0 or GameState.has_effect("w", "recycle"):
		return false
	if actor.current_hp <= 0.0 or actor.get("is_downed") == true or actor.status.is_stunned() or actor.centurion_stun_left > 0.0 or actor.get_tree().paused or actor._box_swap_left > 0.0:
		return false
	if actor.get("_transition_left") != null and float(actor.get("_transition_left")) > 0.0:
		return false
	var scene: Node = actor.get_tree().current_scene
	var squad: Node = scene.get_node_or_null("MainlineSquad") if scene != null else null
	if squad != null and squad.get("cinematic") == true:
		return false
	var box: Node2D = nearest_box(actor)
	if box == null:
		return false
	var destination: Vector2 = box.global_position
	var platform_ref: WeakRef = box.get_meta(&"swap_platform") as WeakRef if box.has_meta(&"swap_platform") else null
	var target_platform: TacticalPlatform = platform_ref.get_ref() as TacticalPlatform if platform_ref != null else null
	if target_platform != null and (target_platform.destroyed or not target_platform.global_position.is_equal_approx(destination)):
		target_platform = null
	if target_platform != null and (not actor.has_method("can_mount_platform") or not bool(actor.call("can_mount_platform")) or (target_platform.occupant != null and is_instance_valid(target_platform.occupant.get_ref()))):
		return false
	if actor.has_method("_valid_drop_floor") and not bool(actor.call("_valid_drop_floor", destination)):
		return false
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	var body: CollisionShape2D = actor.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if body != null and body.shape != null:
		query.shape = body.shape
		query.transform = body.global_transform
		query.transform.origin += destination - actor.global_position
		query.collision_mask = 1 | 16
		var excluded: Array[RID] = [actor.get_rid()]
		if target_platform != null:
			excluded.append(target_platform.get_rid())
		query.exclude = excluded
		if not actor.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
			return false
	var origin: Vector2 = actor.global_position
	var source_platform: TacticalPlatform = actor.get("platform") as TacticalPlatform if actor.get("is_elevated") == true else null
	if actor.get("is_elevated") == true:
		var stand: Node = actor.get("platform") as Node
		if not is_instance_valid(stand):
			return false
		stand.call("release", actor)
		actor.call("_w_exit_platform")
	actor.global_position = destination
	if target_platform != null:
		if not target_platform.try_mount(actor):
			actor.global_position = origin
			if source_platform != null and source_platform.try_mount(actor):
				actor.call("_w_enter_platform", source_platform)
				actor.set("_transition_left", 0.0)
			return false
		target_platform.set("_entry_point", origin)
		actor.call("_w_enter_platform", target_platform)
		actor.set("_transition_left", 0.0)
	if source_platform != null:
		box.set_meta(&"swap_platform", weakref(source_platform))
	else:
		box.remove_meta(&"swap_platform")
	actor.velocity = Vector2.ZERO
	box.global_position = origin
	actor._box_swap_left = GameState.get_role_series_stat("w", "shapeshift", "swap_cooldown")
	return true

## 爆炸环射采用真实友方普通子弹，归因W且不触发妙妙枪二次抽取。
static func shrapnel(box: Node2D) -> void:
	var owner: Player = box.get("source") as Player
	var count: int = int(box.get("shrapnel_count"))
	if not is_instance_valid(owner) or count <= 0:
		return
	for index: int in range(count):
		var direction: Vector2 = Vector2.RIGHT.rotated(TAU * float(index) / float(count))
		var bullet: Bullet = (load("res://scene/bullet.tscn") as PackedScene).instantiate() as Bullet
		bullet.set_damage_source(owner)
		bullet.damage = 1.0 + GameState.get_damage_bonus("w")
		bullet.setup(direction)
		box.get_parent().add_child(bullet)
		bullet.launch_from(box.global_position, box.global_position + direction * 8.0)
