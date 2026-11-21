## ===== W clown box: stationary fuse, enemy-only white shockwave =====
extends Node2D

const BOX_EFFECTS: Script = preload("res://scene/combat/w_box_effects.gd")
const AFFLICTIONS: Script = preload("res://scene/chapter5/operator_afflictions.gd")

const BOX_TEXTURE_PATH: String = "res://resources/texture/floor3/w_bomb.png"
const BURST_SCRIPT: Script = preload("res://scene/effects/w_box_burst_fx.gd")
var shrapnel_count: int = 0 ## 破片部署快照，8或16发环射。
var source: Player ## Real damage attribution remains W.
var damage: float = 3.0 ## Base damage plus run upgrade at deployment.
var fuse: float = 3.0 ## Preparation before the box opens.
var radius: float = 96.0 ## Enemy damage and shockwave radius.
var break_levels: int = 0 ## 惊喜III：爆炸施加破防等级；已破防的敌人改为等级 +1。
var hits: int = 1 ## 惊喜IV：连续造成 N 次伤害（同一批敌人各结算 N 次）。
var stun_seconds: float = 0.0 ## 震荡：爆炸使敌人晕眩（Boss 由 ActorStatus 自动衰减）
var slow_seconds: float = 0.0 ## 余波：爆炸后留下减速力场
var slow_multiplier: float = 0.6 ## 余波的减速倍率
var decoy_radius: float = 0.0 ## 诱饵：吸引敌人的半径（0 = 没有该效果）
var decoy_limit: int = 0 ## 诱饵同时吸引的上限。
var decoy_hp_bonus: float = 0.0 ## 诱饵II额外生命。
var magnetic: bool = false ## 主动放置时可吸附。
var _attachment: WeakRef = null ## 磁吸宿主与盒子独立释放。
var decoy_seconds: float = 0.0 ## 诱饵：每次刷新给敌人的吸引时长
var decoy_hit_interval: float = 0.75 ## 诱饵：盒子全局受击保护间隔（I 0.75 / II 0.375 秒，越短越容易被拆）
var fuse_hits_required: int = 0 ## 引信：部署时快照的提前引爆所需命中数（I 5 / II 2；0 = 没有引信，子弹不计数）
var fuse_hit_radius: float = 10.0 ## 引信：子弹弹道进入该半径即算命中盒子（部署时快照）
var fuse_hit_count: int = 0 ## 引信：本盒已累计的W子弹命中数（盒子实体状态，不进存档）
var arts_level: int = 0 ## 技艺灌注等级。
var center_stealth: bool = false ## 惊喜III中心隐匿。
var afterwave_attack_scale: float = 1.0
var current_hp: float = 0.0 ## 诱饵继承布置时W生存属性。
var shield_cells: float = 0.0
var defense: float = 0.0
var magic_resistance: float = 0.0
var _exploded: bool = false ## Damage resolves only once.
var _finished: bool = false ## 唯一终结结果（自然爆/引信爆/被拆/回收）已发生；之后所有终结入口失效。
var _counted_bullets: Dictionary = {} ## 引信：已计过数的子弹实例 id，同一颗子弹重复回调不重复计数。
var _box: Sprite2D ## Four-frame authored pixel box, never replaced by an orange blast.
var _frame_count: int = 4 ## Either horizontal or vertical strip is supported.

## Mark AI-visible equipment and load the authored box when its import is ready.
func _ready() -> void:
	radius *= CollectibleCatalog.explosion_radius_scale() ## C026：伤害、冲击波、余波与回执共用同一半径
	z_index = 2
	add_to_group(&"w_time_bomb")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if is_instance_valid(source):
		current_hp = source.current_hp + decoy_hp_bonus
		shield_cells = source.shield_cells
		defense = source.get_defense()
		magic_resistance = source.get_magic_resistance()
	if ResourceLoader.exists(BOX_TEXTURE_PATH):
		var texture: Texture2D = load(BOX_TEXTURE_PATH) as Texture2D
		if texture != null:
			_box = Sprite2D.new()
			_box.texture = texture
			if texture.get_width() >= texture.get_height():
				_box.hframes = 4
			else:
				_box.vframes = 4
			add_child(_box)
	if magnetic:
		_attach_nearest_enemy()
	_update_box_frame()

## 选择离放置点最近的存活敌人。
func _attach_nearest_enemy() -> void:
	var nearest: Enemy = null
	var distance: float = INF
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or enemy.is_queued_for_deletion():
			continue
		var gap: float = global_position.distance_squared_to(enemy.global_position)
		if gap < distance:
			distance = gap
			nearest = enemy
	if nearest != null:
		_attachment = weakref(nearest)
		global_position = nearest.global_position

## 返回存活宿主；已死亡的宿主连同盒子一起失效。
func attached_enemy() -> Enemy:
	var enemy: Enemy = _attachment.get_ref() as Enemy if _attachment != null else null
	if is_instance_valid(enemy) and not enemy.is_dead and not enemy.is_queued_for_deletion():
		return enemy
	return null

## 在所有引爆入口同步宿主，防止宿主同帧死亡时仍触发爆炸。
func _sync_attachment() -> bool:
	if _attachment == null:
		return true
	var enemy: Enemy = attached_enemy()
	if enemy == null:
		if GameState.effect_drawbacks_removed("w_magnetic_bomb"):
			_attachment = null
			return true
		if _claim_finish():
			queue_free()
		return false
	global_position = enemy.global_position
	return true

## Keep the last open-box frame visible until the independent smoke disperses.
func _physics_process(delta: float) -> void:
	if not _finished and not _sync_attachment():
		return
	_decoy_hit_left = maxf(0.0, _decoy_hit_left - delta)
	fuse -= delta
	if fuse <= 0.0 and not _exploded and _claim_finish():
		_exploded = true
		_detonate()
	if fuse < -0.6:
		queue_free()
	_update_decoy()
	_update_box_frame()
	queue_redraw()


## 诱饵：还没炸的盒子持续吸引附近敌人走向自己（敌人侧只是"移动目标"被改写）。
func _update_decoy() -> void:
	if _finished or decoy_radius <= 0.0 or decoy_seconds <= 0.0 or decoy_limit <= 0:
		return
	var slots: int = decoy_limit
	var candidates: Array[Enemy] = []
	var host: Enemy = attached_enemy()
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy == host or enemy.is_dead or enemy.is_queued_for_deletion():
			continue
		var in_range: bool = global_position.distance_squared_to(enemy.global_position) <= decoy_radius * decoy_radius
		if enemy._lure_target == self and enemy._lure_active():
			if not in_range or slots <= 0:
				enemy.clear_lure(self)
			else:
				slots -= 1
				_refresh_lure(enemy)
		elif in_range and not enemy._lure_active():
			candidates.append(enemy)
		if _finished:
			return
	if slots <= 0 or candidates.is_empty():
		return
	candidates.sort_custom(_lure_nearer)
	for index: int in range(mini(slots, candidates.size())):
		_refresh_lure(candidates[index])
		if _finished:
			return

## 空闲诱饵名额优先分给近处的敌人。
func _lure_nearer(a: Enemy, b: Enemy) -> bool:
	return global_position.distance_squared_to(a.global_position) < global_position.distance_squared_to(b.global_position)

## 只有实际受诱的敌人可贴近拆盒。
func _refresh_lure(enemy: Enemy) -> void:
	enemy.apply_lure(self, decoy_seconds)
	if enemy.config != null and global_position.distance_squared_to(enemy.global_position) <= 18.0 * 18.0:
		take_damage(enemy.resolve_outgoing_damage(enemy.config.touch_damage * enemy.damage_multiplier), &"melee")


## 引信的实际引爆入口：走一次原爆炸流程（已终结过则返回 false，不重复结算）。
## 子弹不直接调它，而是走 receive_fuse_hit() 累计命中，到阈值才由盒子自己调用。
func detonate_by_fuse() -> bool:
	if _exploded or _finished or not _sync_attachment() or not _claim_finish():
		return false
	_exploded = true
	fuse = minf(fuse, 0.0)
	_detonate()
	return true

## 接力：队友定向近战点爆走同一终结门与原爆炸流程（伤害仍归W）；不计引信命中数，已终结返回 false。
func detonate_by_relay() -> bool:
	if _exploded or _finished or not _sync_attachment() or not _claim_finish():
		return false
	_exploded = true
	fuse = minf(fuse, 0.0)
	_detonate()
	return true

## 引信：盒子当前是否还接受子弹计数（部署时有引信、尚未终结）。
func accepts_fuse_hit() -> bool:
	return fuse_hits_required > 0 and not _finished and not _exploded and not is_queued_for_deletion()

## 引信：接收一枚W子弹的命中。子弹侧只在实际弹道最先碰到盒子时调用；
## 返回 true = 这颗子弹被盒子消耗。累计到部署时快照的阈值才提前引爆一次，不重置自然倒计时。
func receive_fuse_hit(bullet_id: int) -> bool:
	if not accepts_fuse_hit() or _counted_bullets.has(bullet_id):
		return false
	_counted_bullets[bullet_id] = true
	fuse_hit_count += 1
	if fuse_hit_count >= fuse_hits_required:
		detonate_by_fuse()
	queue_redraw()
	return true

## 回收（W，R 键）：抢到唯一终结结果才移除盒子；已爆/已拆/已回收的盒子返回 false。
func try_recycle() -> bool:
	if _exploded or not _claim_finish():
		return false
	queue_free()
	return true

## 自然爆炸、提前引爆、被拆、回收共用的终结门：同帧竞争时只有第一个返回 true。
func _claim_finish() -> bool:
	if _finished:
		return false
	_finished = true
	return true

## The box ticks progressively, then exposes the clown as it bursts.
func _update_box_frame() -> void:
	if _box != null:
		_box.frame = 3 if _exploded else clampi(int((3.0 - maxf(fuse, 0.0)) / 1.0), 0, _frame_count - 2)
		_box.modulate.a = clampf(1.0 + fuse * 2.0, 0.0, 1.0) if _exploded else 1.0

## Defense, attacker attribution and platform-safe knockback stay in the ordinary enemy API.
func _detonate() -> void:
	var hit_count: int = 0
	var kills: int = 0
	var targets: Array[Enemy] = []
	var owner: Player = source if is_instance_valid(source) else null
	var attached: Enemy = attached_enemy()
	var lift: float = GameState.get_role_series_stat("w", "thermobaric", "lift_seconds") if owner != null else 0.0
	var landing_damage: float = 0.0
	if lift > 0.0:
		var scale: float = GameState.get_role_series_stat("w", "thermobaric", "landing_attack_scale")
		landing_damage = (1.0 + owner.get_base_effect_attack_bonus() + float(owner.temp_damage_bonus)) * scale
	var focus: Enemy = owner.w_fixation_target() if owner != null and GameState.get_role_series_stat("w", "fixation", "fixation_transfer") > 0.0 else null
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or global_position.distance_to(enemy.global_position) > radius:
			continue
		targets.append(enemy)
	var kind: StringName = &"spell" if arts_level > 0 else &"explosion"
	var moved_damage: float = 0.0
	if focus != null and targets.has(focus):
		for enemy: Enemy in targets:
			if enemy != focus:
				var scale: float = BOX_EFFECTS.blast_defense_scale(owner, enemy)
				moved_damage += enemy.resolve_received_damage(_damage_for(enemy, attached), kind, false, scale)
	for enemy: Enemy in targets:
		if enemy.is_dead:
			continue
		hit_count += 1
		# 惊喜IV：连续 N 段伤害；中途死亡就停止结算剩余段数
		var land_hits: int = maxi(hits, 1)
		for hit_index: int in range(land_hits):
			if enemy.is_dead:
				break
			if moved_damage > 0.0 and enemy != focus:
				break
			var scale: float = BOX_EFFECTS.blast_defense_scale(owner, enemy)
			var amount: float = _damage_for(enemy, attached)
			if enemy == focus and moved_damage > 0.0:
				## 转移值已扣除原目标的防御，标记目标只为自己的一份伤害结算防御。
				var own_damage: float = enemy.resolve_received_damage(amount, kind, false, scale)
				amount = own_damage + moved_damage
				if kind == &"spell":
					enemy.take_spell_damage(amount, owner, enemy.get_magic_resistance())
				else:
					enemy._take_damage(amount, owner, kind, true)
			else:
				enemy._take_damage(amount, owner, kind, false, scale)
		BOX_EFFECTS.soul_hit(enemy, owner)
		if lift > 0.0 and not enemy.is_dead:
			AFFLICTIONS.apply_airborne(enemy, lift, get_tree().current_scene, owner, landing_damage)
		## 赏金（W）：爆炸击杀留痕——掉落概率加成只认"W 炸死的"
		if enemy.is_dead and enemy.kill_credit() == owner:
			kills += 1
			enemy.set_meta(&"kill_by_explosion", true)
		# 惊喜III：爆炸施加破防；已经破防的敌人破防等级 +1
		if break_levels > 0 and not enemy.is_dead and enemy.has_method("apply_defense_break"):
			if bool(enemy.call("has_defense_break")):
				enemy.call("add_defense_break", break_levels)
			else:
				enemy.call("apply_defense_break", break_levels)
		if not enemy.is_dead and arts_level >= 2:
			var base_damage: float = 1.0 + source.get_base_effect_attack_bonus() if is_instance_valid(source) else 1.0
			enemy.apply_arts_infusion(source if is_instance_valid(source) else null, arts_level >= 3, base_damage)
		# 震荡：爆炸晕眩（Boss 的时长衰减在 ActorStatus 里统一处理）
		if stun_seconds > 0.0 and not enemy.is_dead and enemy.has_method("apply_stun"):
			enemy.call("apply_stun", stun_seconds)
		if not enemy.is_dead and enemy.has_method("apply_knockback"):
			var direction: Vector2 = global_position.direction_to(enemy.global_position)
			enemy.call("apply_knockback", direction if direction != Vector2.ZERO else Vector2.RIGHT, 40.0)
		if center_stealth and not GameState.effect_drawbacks_removed("w_surprise") and not enemy.is_dead and global_position.distance_to(enemy.global_position) <= radius * 0.3:
			enemy.apply_stealth(2.0)
	if lift > 0.0 and not GameState.effect_drawbacks_removed("w_thermobaric"):
		_lift_nearby_allies(lift)
	BOX_EFFECTS.reward_explosion(owner, kills)
	if is_instance_valid(owner):
		owner.spawn_nested_boxes.call_deferred(global_position)
	_spawn_shrapnel.call_deferred()
	# 余波：爆炸结束后留下短暂冲击区域（半径沿用爆炸半径）
	if slow_seconds > 0.0:
		var field: SlowField = SlowField.new()
		field.radius = radius
		field.duration = slow_seconds
		field.slow_multiplier = slow_multiplier
		field.attack_rate_multiplier = afterwave_attack_scale
		get_parent().add_child(field)
		field.global_position = global_position
	# 烟尘 / 支援：把"炸到几个"回执给 W，由她自己的效果等级决定给谁隐身
	if is_instance_valid(source) and source.has_method("on_clown_box_detonated"):
		source.call("on_clown_box_detonated", hit_count, global_position, radius)
	var burst: Node2D = BURST_SCRIPT.new() as Node2D
	burst.set("radius", radius)
	get_parent().add_child(burst)
	burst.global_position = global_position

## 磁吸只提高宿主承受的直接爆炸伤害。
func _damage_for(enemy: Enemy, attached: Enemy) -> float:
	if enemy == attached:
		return damage * GameState.get_role_series_stat("w", "magnetic_bomb", "attached_damage_scale")
	return damage

## 爆炸内圈的队员和友军支援只浮空，落地伤害只对敌人生效。
func _lift_nearby_allies(seconds: float) -> void:
	var room: Node = get_tree().current_scene
	for group: StringName in [&"player", &"chapter4_support"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			var ally: Node2D = node as Node2D
			if ally != null and ally.global_position.distance_to(global_position) <= radius * 0.3:
				AFFLICTIONS.apply_airborne(ally, seconds, room)

## 物理查询结束后生成破片，避免回调中添加Area2D。
func _spawn_shrapnel() -> void:
	preload("res://scene/combat/w_box_effects.gd").shrapnel(self)

## 替身转移的是已结算伤害，不再扣防、不走诱饵受击间隔；损坏不触发爆炸奖励。
func absorb_substitute_damage(amount: float, force_destroy: bool = false) -> void:
	if _finished or _exploded or is_queued_for_deletion():
		return
	var absorbed: float = minf(shield_cells, amount)
	shield_cells -= absorbed
	current_hp = maxf(0.0, current_hp - (amount - absorbed))
	if (force_destroy or current_hp <= 0.0) and _claim_finish():
		queue_free()

## Small pale fuse segments accompany the box, with no generic explosion circle.
func _draw() -> void:
	if _exploded:
		return
	for index: int in range(3):
		var lit: bool = fuse > float(index)
		draw_rect(Rect2(-5 + index * 4, -12, 3, 2), Color(0.95, 0.97, 0.98, 0.85) if lit else Color(0.26, 0.28, 0.3, 0.5))
	# 引信：倒计时上方一排小方块，亮起的块数 = 已命中次数（5 或 2 块），让玩家看得出还差几发
	if fuse_hits_required > 0:
		var left: float = -float(fuse_hits_required * 3 - 1) * 0.5
		for pip: int in range(fuse_hits_required):
			var hit: bool = pip < fuse_hit_count
			draw_rect(Rect2(roundf(left) + pip * 3, -15, 2, 2), Color(1.0, 0.72, 0.3, 0.95) if hit else Color(0.2, 0.18, 0.16, 0.6))


## 敌人贴近后按盒子的全局受击间隔（decoy_hit_interval）拆除诱饵，防御先于盾结算。
var _decoy_hit_left: float = 0.0

## 诱饵受伤不向W本人转移。
func take_damage(amount: float, damage_kind: StringName = &"direct") -> void:
	if GameState.effect_drawbacks_removed("w_decoy"):
		return
	if _exploded or _finished or decoy_radius <= 0.0 or _decoy_hit_left > 0.0:
		return
	_decoy_hit_left = decoy_hit_interval
	var resolved: float = CombatRules.damage_after_magic_resistance(amount, magic_resistance) if damage_kind == &"spell" else maxf(0.5, amount - defense)
	var absorbed: float = minf(shield_cells, resolved)
	shield_cells -= absorbed
	current_hp -= resolved - absorbed
	# 被拆是终结结果之一：不爆炸、不给大奖/烟尘/震荡回执、不返还充能
	if current_hp <= 0.0 and _claim_finish():
		queue_free()
