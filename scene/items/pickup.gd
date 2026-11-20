extends Area2D
class_name Pickup

## =============================================================================
## Pickup — 掉落道具类
## =============================================================================
## 敌人死亡后掉在地上的道具。玩家走过去碰到它就会自动拾取。
##
## 【全局思路】
##   道具的生命周期分四个阶段：
##     1. 掉落 — 敌人死亡时生成，放在敌人位置
##     2. 等待 — 开始倒计时（LifetimeTimer），玩家经过就拾取
##     3. 闪烁 — 快消失前 blink_before_expire 秒开始闪烁提醒
##     4. 销毁 — 超时或玩家拾取后从场景中移除
##
## 【关键数据流】
##   Enemy 死亡 → _try_drop_pickup() 掉落 → 创建 Pickup 实例
##   → 设置 config（PickupConfig 资源）→ 等待玩家接触
##   → Player.body_entered → apply_pickup(config) → queue_free()
##
## 【核心变量】
##   config            — 道具的配置数据（什么效果、持续多久）
##   blink_before_expire — 多久前开始闪烁（秒），给玩家视觉提示
##   is_expiring       — 是否已进入闪烁阶段
## =============================================================================

# ——— 着色器参数名 ———
## 闪烁着色器的开关参数名
const BLINK_ENABLED_SHADER_PAEAMETER := &"blink_enabled"
## 地面图标最长边限制为一个16px瓦片，只缩放精灵，不扩大拾取碰撞。
const MAX_ICON_EDGE: float = 16.0
const CONTROLLED_STATE_RADIUS: float = 128.0 ## 主控八格内的状态强化先留给主控。
const CONTROLLED_ITEM_RADIUS: float = 96.0 ## 主控六格内主控用得上的普通道具先留给主控。
const STATE_LAST_CHANCE_SECONDS: float = 1.2 ## 只在最后1.2秒开放队友抢救领取。

# ——— 导出变量 ———
## 道具配置资源（决定这个道具的效果）
@export var config: PickupConfig
## 消失前多少秒开始闪烁提示
@export_range(0.0, 10.0, 0.1, "or_greater") var blink_before_expire: float = 1.2

# ——— 节点引用 ———
## 道具的精灵节点（显示图标纹理）
@onready var sprite: Sprite2D = $Sprite2D
## 存活计时器（倒计时结束后自动销毁）
@onready var lifetime_timer: Timer = $LifetimeTimer

# ——— 运行时状态 ———
var lifetime_scale: float = 1.0 ## 生成方指定的本实例寿命倍率，不修改共享场景与道具配置。
## 是否已进入闪烁阶段（快消失时的警告闪烁）
var is_expiring: bool = false
var _support_blocked: bool = false ## Ineffective support stays visible with a blinking cue.
var _ally_reserved: bool = false ## AI已接触但让给主人，临近消失时原地重试。
var _pickup_claimed: bool = false ## 同帧双人触碰与同步信号重入共用领取锁。


# =============================================================================
# 生命周期
# =============================================================================

## _ready() — 进入场景时自动调用
## 连接拾取和超时的信号，启动计时器，应用视觉配置
func _ready() -> void:
	add_to_group(&"pickup")  # 加入 pickup 组，供 AI 扫描/未来系统使用
	# body_entered：当玩家的物理体进入这个 Area2D 时触发
	body_entered.connect(_on_body_entered)
	# timeout：计时器到点后自动销毁
	lifetime_timer.timeout.connect(_on_lifetime_timer_timeout)
	lifetime_timer.one_shot = true  # 只触发一次
	if lifetime_timer.wait_time > 0.0:
		lifetime_timer.wait_time *= maxf(lifetime_scale, 0.01)
		lifetime_timer.start()

	_set_blink_enabled(false)  # 初始不闪烁
	_apply_config_to_visual()  # 把配置中的图标显示出来
	# 延迟一帧再滑行：生成方（enemy/boss）是先 add_child 再设置 global_position，
	# 若在 _ready 立即滑行，起点还是默认 (0,0)，道具会从地图原点飞出去
	_slide_later()


## 延迟一帧执行滑行（等生成方设好掉落位置）
func _slide_later() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_slide_toward_player()


## 道具生成后朝玩家方向滑行 1~2 格（16px/格），滑行方向带 ±30° 随机偏移；
## 滑行路径若撞墙则截短到墙前（不会卡进墙里）
func _slide_toward_player() -> void:
	var player: Node = get_tree().get_first_node_in_group(&"player")
	if player == null:
		return
	var dist: float = global_position.distance_to(player.global_position)
	var slide_dist: float = randf_range(16.0, 32.0)
	if dist < slide_dist + 8.0:
		slide_dist = maxf(dist - 8.0, 0.0)
	if slide_dist <= 0.0:
		return
	var dir: Vector2 = global_position.direction_to(player.global_position)
	# 滑行方向加 ±30° 随机偏移（避免所有道具笔直一条线，更自然）
	dir = dir.rotated(deg_to_rad(randf_range(-30.0, 30.0)))
	var target: Vector2 = global_position + dir * slide_dist
	target = _clamp_slide_to_wall(target, dir)
	var tw: Tween = create_tween()
	tw.tween_property(self, "global_position", target, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## 防卡墙：滑行终点沿方向做物理射线，命中墙则截短到墙前
func _clamp_slide_to_wall(target: Vector2, dir: Vector2) -> Vector2:
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	if space == null:
		return target
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, target, 1)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return target
	var hit_pos: Vector2 = hit["position"] as Vector2
	return hit_pos - dir * 5.0


## _process() — 每帧调用一次
## 检查是否该开始闪烁了（倒计时快到了）
func _process(_delta: float) -> void:
	if _support_blocked or _ally_reserved:
		for body: Node2D in get_overlapping_bodies():
			_on_body_entered(body)
		if _pickup_claimed:
			return
	# 已经在闪烁了 → 不需要再检查
	if is_expiring:
		return
	# 计时器没在跑 → 不需要检查
	if lifetime_timer.is_stopped():
		return
	# 剩余时间还很长 → 不需要闪烁
	if lifetime_timer.time_left > blink_before_expire:
		return

	# 时间到了！开始闪烁提示玩家"我快消失了"
	is_expiring = true
	_set_blink_enabled(true)


# =============================================================================
# 视觉
# =============================================================================

## 把 config 中配置的图标纹理应用到精灵节点上
func _apply_config_to_visual() -> void:
	if config == null:
		push_warning("Pickup config is missing")
		return

	sprite.texture = config.icon_texture
	sprite.scale = Vector2.ONE
	if sprite.texture == null:
		return
	var texture_size: Vector2 = sprite.texture.get_size()
	var longest_edge: float = maxf(texture_size.x, texture_size.y)
	if longest_edge > MAX_ICON_EDGE:
		var icon_scale: float = MAX_ICON_EDGE / longest_edge
		sprite.scale = Vector2.ONE * icon_scale


# =============================================================================
# 拾取逻辑
# =============================================================================

## _on_body_entered() — 玩家进入拾取范围
## 尝试把道具配置传给玩家，如果玩家成功应用效果就销毁自己
func _on_body_entered(body: Node2D) -> void:
	if _pickup_claimed or is_queued_for_deletion() or config == null:
		return

	# 判断进入的是不是玩家（排除其他东西碰到道具）
	var player: Player = body as Player
	if player == null:
		return
	if config.pickup_type == PickupConfig.PickupType.SPIRAL and player.get("is_controlled") != true:
		for contact: Player in _physical_contacts():
			if contact.get("is_controlled") == true:
				player = contact
				break
	if should_yield_to_controlled(player):
		_ally_reserved = true
		return

	# 调用玩家的 apply_pickup()，如果成功应用了效果
	# 就销毁这个地上的道具
	_pickup_claimed = true
	if player.apply_pickup(config):
		hide()
		set_deferred("monitoring", false)
		set_deferred("monitorable", false)
		lifetime_timer.stop()
		var audio: Node = get_node_or_null("/root/AudioManager")
		if audio != null and audio.has_method("play_sfx"):
			audio.call("play_sfx", AudioManager.SFX_POWERUP, -6.0)
		queue_free()
	else:
		_pickup_claimed = false
		if config.pickup_type in [PickupConfig.PickupType.ALLY_SHIELD, PickupConfig.PickupType.ALLY_HEAL, PickupConfig.PickupType.TACTICAL_BATTERY]:
			_support_blocked = true
			_set_blink_enabled(true)


## 帆布包只扩大正常接触距离，额外触及的道具沿墙线验证后再领取。
func try_collect_extended(collector: Player, center: Vector2, body_radius: float, multiplier: float) -> void:
	if _pickup_claimed or is_queued_for_deletion() or config == null:
		return
	var shape: CollisionShape2D = $CollisionShape2D
	var circle: CircleShape2D = shape.shape as CircleShape2D
	if circle == null:
		return
	var reach: float = (body_radius + circle.radius * absf(shape.global_scale.x)) * multiplier
	if center.distance_squared_to(shape.global_position) > reach * reach:
		return
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(center, shape.global_position, 1)
	if get_world_2d().direct_space_state.intersect_ray(query).is_empty():
		try_collect_remote(collector)

## 远程吸取先结算真实接触者；新掉落的碰撞信号可能尚未刷新，不能只读重叠缓存。
func try_collect_remote(collector: Player) -> bool:
	if _pickup_claimed or is_queued_for_deletion() or config == null or collector == null:
		return false
	for actor: Player in _physical_contacts():
		_on_body_entered(actor)
		if _pickup_claimed:
			return true
	if _reserve_state_pickup(collector):
		return false
	_on_body_entered(collector)
	return _pickup_claimed


## 米莎能否把它带走：未被领取且不在闪烁保留状态。
func available_to_carry() -> bool:
	return not _pickup_claimed and not _support_blocked and is_inside_tree()


## 米莎捡起：领取锁即时生效，道具离地后把配置交给她；已被领取返回null。
func carry_away() -> PickupConfig:
	if _pickup_claimed or is_queued_for_deletion() or config == null:
		return null
	_pickup_claimed = true
	hide()
	set_deferred("monitoring", false)
	set_deferred("monitorable", false)
	lifetime_timer.stop()
	queue_free()
	return config


## 按真实碰撞查询接触者，接触主控优先，也供临近消失的身体领取复用。
func _physical_contacts() -> Array[Player]:
	var shape: CollisionShape2D = $CollisionShape2D as CollisionShape2D
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = shape.shape
	query.transform = shape.global_transform
	query.collision_mask = collision_mask
	query.collide_with_areas = false
	var contacts: Array[Player] = []
	for hit: Dictionary in get_world_2d().direct_space_state.intersect_shape(query, 16):
		var actor: Player = hit.get("collider") as Player
		if _contact_actor_active(actor):
			contacts.append(actor)
	contacts.sort_custom(_contact_precedes)
	return contacts


## 孤注的零血行动仍可领取状态强化；倒地与普通死亡不能参与接触优先。
func _contact_actor_active(actor: Player) -> bool:
	if actor == null or actor.get("is_downed") == true:
		return false
	return actor.current_hp > 0.0 or actor.has_method("is_last_stand_active") and bool(actor.call("is_last_stand_active"))


## 同时接触时主控优先，其余按角色距离稳定选择。
func _contact_precedes(first: Player, second: Player) -> bool:
	var first_controlled: bool = first.get("is_controlled") == true
	var second_controlled: bool = second.get("is_controlled") == true
	if first_controlled != second_controlled:
		return first_controlled
	return first.global_position.distance_squared_to(global_position) < second.global_position.distance_squared_to(global_position)


## 所有队友AI共用：主控附近、主控用得上的道具先保留（状态强化128px，其余96px），最后1.2秒允许抢救领取。
func should_yield_to_controlled(collector: Player) -> bool:
	if config == null or collector == null or collector.get("is_controlled") == true or not leader_reservable(collector) or pickup_expiring():
		return false
	var radius: float = CONTROLLED_STATE_RADIUS if config.pickup_type == PickupConfig.PickupType.SPIRAL else CONTROLLED_ITEM_RADIUS
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		var actor: Player = node as Player
		if not _contact_actor_active(actor) or actor == collector or actor.get("is_controlled") != true:
			continue
		if not useful_for(actor):
			continue
		if actor.global_position.distance_squared_to(global_position) <= radius * radius:
			return true
	return false


## 支援类道具由拾取者分配给队友，不为主控预留；AI自身1血时的护盾/医疗属于救命补给，也不预留。
func leader_reservable(collector: Player) -> bool:
	if config.pickup_type in [PickupConfig.PickupType.ALLY_SHIELD, PickupConfig.PickupType.ALLY_HEAL]:
		return false
	if config.pickup_type in [PickupConfig.PickupType.SHIELD, PickupConfig.PickupType.MEDKIT] and collector.current_hp <= 1.0 and collector.shield_cells < 1.0:
		return false
	return true


## 道具对该角色是否仍有实际收益：护盾已满、满血医疗、无法使用的支援道具都不算。
## 掉落场景会被敌人脚本预载，autoload 一律动态读取，避免无 autoload 的编译上下文断链。
func useful_for(actor: Player) -> bool:
	match config.pickup_type:
		PickupConfig.PickupType.SHIELD:
			var state: Node = get_node_or_null("/root/GameState")
			return state == null or actor.shield_cells < float(state.call("get_max_shield_cells", state.call("role_of", actor)))
		PickupConfig.PickupType.MEDKIT:
			return actor.can_receive_healing() and actor.medkit_pickup_useful()
		PickupConfig.PickupType.REINFORCEMENT_BEACON, PickupConfig.PickupType.TACTICAL_BATTERY:
			return actor.can_apply_support_pickup(config)
	return true


## 任意道具剩余寿命进入最后1.2秒；暂停或停止计时不能误放行。
func pickup_expiring() -> bool:
	return is_inside_tree() and config != null and not lifetime_timer.is_stopped() and lifetime_timer.time_left > 0.0 and lifetime_timer.time_left <= STATE_LAST_CHANCE_SECONDS


## 剩余寿命实际进入最后1.2秒才算临近消失；暂停或停止计时不能误放行。
func state_pickup_expiring() -> bool:
	return is_inside_tree() and config != null and config.pickup_type == PickupConfig.PickupType.SPIRAL and not lifetime_timer.is_stopped() and lifetime_timer.time_left > 0.0 and lifetime_timer.time_left <= STATE_LAST_CHANCE_SECONDS


## AI远程吸取也遵守主控预留；状态强化在自身已有强化时仅临近消失才重复领取。
func _reserve_state_pickup(collector: Player) -> bool:
	if collector.get("is_controlled") == true:
		return false
	if should_yield_to_controlled(collector):
		return true
	return config.pickup_type == PickupConfig.PickupType.SPIRAL and collector.form_buff_time_left >= 1.5 and not state_pickup_expiring()


## _on_lifetime_timer_timeout() — 计时器到期
## 道具在地上太久没人捡，自动消失
func _on_lifetime_timer_timeout() -> void:
	queue_free()


# =============================================================================
# 闪烁控制
# =============================================================================

## 统一控制道具精灵的闪烁着色器开关
func _set_blink_enabled(enabled: bool) -> void:
	var sprite_material: ShaderMaterial = sprite.material as ShaderMaterial
	if sprite_material != null:
		sprite_material.set_shader_parameter(BLINK_ENABLED_SHADER_PAEAMETER, enabled)
