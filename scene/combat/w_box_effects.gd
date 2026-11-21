## ===== W盒子联动：替身分伤、换形与破片 =====
extends RefCounted

## 只返回该W仍未终结的最近盒子，不借用其他来源的装备。
static func nearest_box(actor: Player, allow_attached: bool = true) -> Node2D:
	var nearest: Node2D = null
	var best: float = INF
	for node: Node in actor.get_tree().get_nodes_in_group(&"w_time_bomb"):
		var box: Node2D = node as Node2D
		if box == null or box.is_queued_for_deletion() or box.get("source") != actor or box.get("_finished") == true or box.get("_exploded") == true:
			continue
		if not allow_attached and box.call("attached_enemy") != null and not GameState.effect_drawbacks_removed("w_magnetic_bomb"):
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
		if GameState.effect_drawbacks_removed("w_substitute"):
			return 0.0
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
	var box: Node2D = nearest_box(actor, false)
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
	if GameState.effect_drawbacks_removed("w_magnetic_bomb"):
		box.set("_attachment", null)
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


## 同层精英沿用既有场景与兵种配置；战斗模式第三层使用混编罗德岛。
static func jackpot_enemy(floor_index: int, content_chapter: int) -> Enemy:
	var keys: Array[String] = ["enemy_bomber_elite"]
	if content_chapter == 3:
		keys = ["enemy_sarkaz_archer_elite", "enemy_sarkaz_blade_elite", "enemy_sarkaz_caster_elite", "enemy_sarkaz_greatsword_elite"]
	elif content_chapter == 2 and floor_index == 2:
		keys = ["enemy_bomber_elite", "enemy_reunion_rioter_elite", "enemy_reunion_caster_elite"]
	elif floor_index >= 3:
		var data: Chapter4ActorConfig = null
		if floor_index == 5:
			var ids: Array[String] = ["c5_rhodes_defender_elite", "c5_shelled_elite", "c5_hound_elite", "c5_armored_car_elite"]
			data = Chapter5UnitCatalog.actor_config(ids[CombatRules.rng().randi_range(0, ids.size() - 1)])
		else:
			data = Chapter4UnitCatalog.actor_config("rhodes_elite")
		var actor: Chapter4Actor = Chapter4Actor.new()
		actor.configure(data, "enemy", null, Vector2.ZERO)
		return actor
	var key: String = keys[CombatRules.rng().randi_range(0, keys.size() - 1)]
	return (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate() as Enemy

## 心眼扣除实际防御点数，保留敌人的普通伤害入口和伤害下限。
static func blast_defense_scale(source: Player, enemy: Enemy, base_scale: float = 1.0) -> float:
	if not is_instance_valid(source) or source.effect_role() != "w":
		return base_scale
	var ignore: float = GameState.get_role_series_stat("w", "minds_eye", "blast_defense_ignore")
	var defense: float = enemy.get_defense()
	return maxf(0.0, base_scale - ignore / defense) if defense > 0.0 else base_scale

## 魂灵每次爆炸对每名敌人追加一次真伤，不生成队伍攻击事件或递归命中联动。
static func soul_hit(enemy: Enemy, source: Player) -> void:
	if not is_instance_valid(source) or source.effect_role() != "w" or not is_instance_valid(enemy) or enemy.is_dead:
		return
	if not enemy.has_defense_break():
		return
	var faction: Variant = enemy.get("team")
	if faction != null and str(faction) != "enemy":
		return
	var amount: float = GameState.get_role_series_stat("w", "soul", "blast_true_damage")
	if amount <= 0.0:
		return
	CollectibleCombat.begin_suppressed()
	enemy._take_damage(amount, source, &"explosion", true)
	CollectibleCombat.end_suppressed()

## 一次爆炸达标只回复一次；后续环境伤害不计入同一批击杀。
static func reward_explosion(source: Player, kills: int) -> void:
	if not is_instance_valid(source) or source.effect_role() != "w":
		return
	var threshold: int = int(GameState.get_role_series_stat("w", "demon_arts", "explosion_kills"))
	if threshold > 0 and kills >= threshold:
		source.receive_healing(GameState.get_role_series_stat("w", "demon_arts", "explosion_heal"))

## 普通攻击和妙妙枪共用偏执与藏品命中；一发弹体至多新增一次连击。
static func hit_basic(projectile: Node, enemy: Enemy, source: Player, damage: float, kind: StringName, defense_scale: float = 1.0) -> void:
	var w_basic: bool = is_instance_valid(source) and projectile.has_meta(&"w_basic_projectile")
	var receipt: int = enemy.damage_receipt_serial
	var target: Enemy = source.w_fixation_target() if w_basic else null
	var previous_attack: int = CollectibleCombat.begin_basic_attack(source)
	if target != null and target != enemy and damage > 0.0:
		## 按正常受伤结果减半，避免0.5的保底伤害抵消偏执代价。
		var scale: float = GameState.get_role_series_stat("w", "fixation", "fixation_other_damage_scale")
		var reduced: float = enemy.resolve_received_damage(damage, kind, false, defense_scale) * scale
		if kind == &"spell":
			enemy.take_spell_damage(reduced, source, enemy.get_magic_resistance())
		else:
			enemy._take_damage(reduced, source, kind, true)
	else:
		enemy._take_damage(damage, source, kind, false, defense_scale)
	CollectibleCombat.end_basic_attack(previous_attack)
	if w_basic and enemy.damage_receipt_serial != receipt and not projectile.has_meta(&"w_fixation_counted"):
		projectile.set_meta(&"w_fixation_counted", true)
		source.record_w_fixation_hit(enemy)
		if projectile.has_meta(&"w_random_kind") and not projectile is Bullet:
			source.on_bullet_hit_enemy(enemy, enemy.global_position)
