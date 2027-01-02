## ===== 第五层堡垒：开场驻守、全向边界射口点射、有限卫队出口与一次性摧毁 =====
## 只在地图场景里按 F0、F1… 生成一次；不进入波次、反扑、插曲或召唤模板，被毁不重建。
## 复用 Enemy 的生命、防御/法抗、受击、掉落与击杀通知；本体是 4x3 格实体（与墙同层）。
extends Enemy
class_name Chapter5Fortress

const BOSS_AURAS: Script = preload("res://scene/chapter5/chapter5_boss_auras.gd")

signal fortress_destroyed(fortress: Chapter5Fortress)

@export var fortress_id: String = "F0" ## 本图稳定堡垒ID，敌援事件键 fortress:F<n>。
@export var facing: Vector2 = Vector2.DOWN ## 建筑外观与出兵门朝向（不限制射界）。
@export var sortie_offset: Vector2 = Vector2(0, 40) ## 出兵门前接兵点（相对中心）。
@export var guard_point: String = "" ## 卫队防守的检查点名；空=接兵点附近。
var active: bool = false ## 开战后才开火；暂停由场景树统一冻结。
var sorties_released: int = 0 ## 已释放卫队批数（上限为 sortie_times 个数）。
var sorties_cancelled: bool = false ## 被毁/全占门/完成后不再出兵。
var shots_fired: int = 0 ## 实际发射的子弹数（测试与审计）。
var fortress_config: Chapter5FortressConfig = null
var _round_left: float = 1.5 ## 开战后首轮准备。
var _burst_left: int = 0
var _shot_left: float = 0.0
var _burst_target: WeakRef = null
var _blocked_cells: Array[Vector2i] = []
var _routes: RefCounted = null
var _wreck_spawned: bool = false
var _door_left: float = 0.0

## 构造 Enemy 需要的同名子节点；不保存为场景子节点，重载时重建。
func _init() -> void:
	var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
	sprite.name = "AnimatedSprite2D"
	var blink: ShaderMaterial = ShaderMaterial.new()
	blink.shader = preload("res://resources/enemies/common/chapter4_actor.gdshader")
	sprite.material = blink
	add_child(sprite)
	var body_shape: CollisionShape2D = CollisionShape2D.new()
	body_shape.name = "CollisionShape2D"
	body_shape.shape = RectangleShape2D.new()
	add_child(body_shape)
	var hit_area: Area2D = Area2D.new()
	hit_area.name = "ToachDamageArea"
	hit_area.collision_layer = 8
	hit_area.collision_mask = 0
	add_child(hit_area)
	var hit_shape: CollisionShape2D = CollisionShape2D.new()
	hit_shape.name = "CollisionShape2D"
	hit_shape.shape = RectangleShape2D.new()
	hit_area.add_child(hit_shape)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

## 实体与墙同层：挡地面移动、直射与视线；受击区略大于实体，枪弹先命中堡垒。
func _ready() -> void:
	fortress_config = config as Chapter5FortressConfig
	super._ready()
	add_to_group(&"chapter5_fortress")
	collision_layer = 1
	collision_mask = 0
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	var size: Vector2 = fortress_config.footprint
	((get_node("CollisionShape2D") as CollisionShape2D).shape as RectangleShape2D).size = size
	configure_damage_volume(size + Vector2(8, 16), Vector2(0, -4))
	animated_sprite.offset = Vector2(0, size.y * 0.5 - 34.0)
	animated_sprite.play(&"idle")
	_routes = load("res://scene/world/ground_route_grid.gd").call("for_room", _room())
	if _routes != null:
		_blocked_cells = _routes.call("cells_in_rect", rect())
		_routes.call("set_dynamic_block", _blocked_cells, true)
	queue_redraw()

## 所属房间根节点。
func _room() -> Node:
	var node: Node = get_parent()
	while node != null and node.get_node_or_null("GroundTileMapLayer") == null:
		node = node.get_parent()
	return node

## 世界坐标实体矩形。
func rect() -> Rect2:
	return Rect2(global_position - fortress_config.footprint * 0.5, fortress_config.footprint)

## 表面最近点（近战与清障按表面距离）。
func nearest_point(point: Vector2) -> Vector2:
	var area: Rect2 = rect()
	return Vector2(clampf(point.x, area.position.x, area.end.x), clampf(point.y, area.position.y, area.end.y))

## 表面距离。
func surface_distance(point: Vector2) -> float:
	return point.distance_to(nearest_point(point))

## 卫队接兵点（世界坐标）。
func door_point() -> Vector2:
	return global_position + sortie_offset

## 开战：开始计时开火；开战前可见但不出手。
func activate() -> void:
	active = true

## 停止一切后续出兵（被毁、全占门、完成或卸载时由战场调用）。
func cancel_sorties() -> void:
	sorties_cancelled = true

## 是否还能释放卫队（活着、未取消、未放完配置批数）。
func can_sortie() -> bool:
	return not is_dead and not sorties_cancelled and sorties_released < fortress_config.sortie_times.size()

## 出兵门开合演出；真正落地由战场在预算与净空满足时执行。
func open_door() -> void:
	sorties_released += 1
	_door_left = 0.8
	animated_sprite.play(&"door")

## 不移动：只结算状态、受击闪烁与全向边界射口点射。
func _physics_process(delta: float) -> void:
	_advance_effect_status(delta) ## 已含 status.update，本帧只推进一次眩晕/破防计时。
	if is_dead:
		return
	_update_hit_blink(delta)
	velocity = Vector2.ZERO
	if _door_left > 0.0:
		_door_left -= delta
		if _door_left <= 0.0 and _burst_left <= 0:
			animated_sprite.play(&"idle")
	if not active:
		return
	if is_attack_suppressed():
		## 眩晕／沉默：沿既有抑制语义停火，未发出的本轮点射作废。
		_cancel_burst()
		return
	if _burst_left > 0:
		_shot_left -= delta * BOSS_AURAS.attack_rate_scale(self)
		if _shot_left <= 0.0:
			_fire_once()
		return
	_round_left -= delta * status.weaken_attack_multiplier() * BOSS_AURAS.attack_rate_scale(self)
	if _round_left > 0.0:
		return
	var target: Node2D = _pick_target()
	if target == null:
		_round_left = 0.3
		return
	_burst_target = weakref(target)
	_burst_left = fortress_config.burst_size
	_shot_left = 0.0
	_round_left = fortress_config.round_interval
	animated_sprite.play(&"fire")

## 全向选择射程内最近目标；每次由朝向目标的实体边界射口复核世界遮挡。
func _pick_target() -> Node2D:
	var best: Node2D = null
	var best_distance: float = fortress_config.fire_range
	for node: Node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"chapter4_support"):
		var target: Node2D = node as Node2D
		if not _can_fire_at(target):
			continue
		var distance: float = _muzzle_for(_aim_point(target)).distance_to(_aim_point(target))
		if distance <= best_distance:
			best = target
			best_distance = distance
	return best

## 目标存活（倒地/死亡/释放都不算）。
func _alive(target: Variant) -> bool:
	if not is_instance_valid(target) or not target is Node2D or (target as Node).is_queued_for_deletion():
		return false
	return target.get("is_dead") != true and target.get("is_downed") != true and (target.get("current_hp") == null or float(target.get("current_hp")) > 0.0)

## 瞄准角色碰撞中心，选敌、遮挡复核和实体弹使用同一个落点。
func _aim_point(target: Node2D) -> Vector2:
	var collider: Node2D = target.get_node_or_null("CollisionShape2D") as Node2D
	return collider.global_position if collider != null else target.global_position

## 从中心沿目标方向求实体矩形边界，再外移两像素；射口永远在目标同侧。
func _muzzle_for(point: Vector2) -> Vector2:
	var direction: Vector2 = global_position.direction_to(point)
	if direction.is_zero_approx():
		return global_position
	var half: Vector2 = fortress_config.footprint * 0.5
	var x_distance: float = half.x / absf(direction.x) if absf(direction.x) > 0.00001 else INF
	var y_distance: float = half.y / absf(direction.y) if absf(direction.y) > 0.00001 else INF
	var edge_distance: float = minf(x_distance, y_distance)
	var clearance: float = minf(2.0, maxf(0.0, global_position.distance_to(point) - edge_distance) * 0.5)
	return global_position + direction * (edge_distance + clearance)

## 射口不可跨墙生成，弹道不可穿自身；点射每发重新验证目标、射程和两段视线。
func _can_fire_at(target: Node2D) -> bool:
	if is_dead or not active or is_attack_suppressed() or not _alive(target):
		return false
	var aim: Vector2 = _aim_point(target)
	if rect().has_point(aim):
		return false
	var muzzle: Vector2 = _muzzle_for(aim)
	return muzzle.distance_to(aim) <= fortress_config.fire_range and _clear(global_position, muzzle) and _clear(muzzle, aim)

## 直射视线：World层墙、其他堡垒与残骸全挡；只排除自身，起点嵌墙也挡。
func _clear(from: Vector2, to: Vector2) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from, to, 1)
	query.exclude = [get_rid()]
	query.hit_from_inside = true
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## 结束当前点射并清除锁定；轮间冷却沿用原节奏。
func _cancel_burst() -> void:
	_burst_left = 0
	_burst_target = null
	if not is_dead and _door_left <= 0.0:
		animated_sprite.play(&"idle")

## 发一发实体弹；目标失效、超距、受阻或抑制时立即取消余下点射。
func _fire_once() -> void:
	var target: Node2D = _burst_target.get_ref() as Node2D if _burst_target != null else null
	if not _can_fire_at(target):
		_cancel_burst()
		return
	var muzzle: Vector2 = _muzzle_for(_aim_point(target))
	var bullet: Node = (load("res://scene/chapter4/chapter4_projectile.gd") as Script).new()
	bullet.set("attacker_team", "enemy")
	bullet.set("size_multiplier", 0.5)
	bullet.set("art_scale", bullet.get("HEAVY_ART_SCALE"))
	bullet.set("hit_radius", bullet.get("HEAVY_HIT_RADIUS"))
	bullet.set("speed", fortress_config.projectile_speed)
	bullet.set("max_lifetime", fortress_config.fire_range / fortress_config.projectile_speed + 0.3)
	bullet.set("shooter_ref", weakref(self))
	bullet.set("artwork", load("res://resources/texture/floor4/projectiles/car_bullet.png"))
	var aim: Vector2 = muzzle.direction_to(_aim_point(target))
	bullet.call("setup", aim, fortress_config.bullet_damage)
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else get_parent()
	parent.add_child(bullet)
	(bullet as Node2D).global_position = muzzle
	_show_release(aim, false, muzzle)
	shots_fired += 1
	_burst_left -= 1
	_shot_left = fortress_config.bullet_gap
	if _burst_left <= 0 and _door_left <= 0.0:
		animated_sprite.play(&"idle")

## 被毁：立即停火、取消未释放卫队、发一次摧毁事件；倒塌动画后登记一具残骸。
func _die() -> void:
	if is_dead:
		return
	_burst_left = 0
	sorties_cancelled = true
	active = false
	fortress_destroyed.emit(self)
	super._die()

## 倒塌动画结束：撤销本体占格，换成可清理的堡垒残骸，再走原掉落/释放。
func _on_animation_finished() -> void:
	if is_dead and animated_sprite.animation == config.death_animation_name and not _wreck_spawned:
		_wreck_spawned = true
		_spawn_wreck()
	super._on_animation_finished()

## 残骸外观取倒塌最后一帧；碰撞缩到 3x2 格，不夹住站位。
func _spawn_wreck() -> void:
	if _routes != null and not _blocked_cells.is_empty():
		_routes.call("set_dynamic_block", _blocked_cells, false)
		_blocked_cells.clear()
	var frames: SpriteFrames = animated_sprite.sprite_frames
	var art: Texture2D = frames.get_frame_texture(&"damage", frames.get_frame_count(&"damage") - 1)
	var wreck: Node2D = (load("res://scene/world/destructible_wreck.gd") as Script).new() as Node2D
	wreck.call("setup", "fortress_" + fortress_config.fortress_kind, fortress_config.wreck_hp, fortress_config.wreck_footprint, art, animated_sprite.offset + Vector2(0, -fortress_config.footprint.y * 0.1))
	wreck.position = position + Vector2(0, fortress_config.footprint.y * 0.1)
	get_parent().add_child.call_deferred(wreck)

## 卸载房间时撤销占格，避免共享路线网格残留实体。
func _exit_tree() -> void:
	if _routes != null and not _blocked_cells.is_empty() and is_instance_valid(_room()):
		_routes.call("set_dynamic_block", _blocked_cells, false)
		_blocked_cells.clear()

## 受损后画敌方红色耐久条（第一眼区分中立残骸的灰条）。
func _draw() -> void:
	if is_dead or current_hp >= float(max_hp) or fortress_config == null:
		return
	var width: float = fortress_config.footprint.x * 0.75
	var origin: Vector2 = Vector2(-width * 0.5, -fortress_config.footprint.y * 0.5 - 30.0)
	draw_rect(Rect2(origin, Vector2(width, 3)), Color(0.1, 0.05, 0.05, 0.75))
	draw_rect(Rect2(origin, Vector2(width * current_hp / float(max_hp), 3)), Color(0.9, 0.22, 0.16, 0.95))

## 受击刷新耐久条；其余仍走 Enemy 的防御/法抗/闪烁。
func _apply_resolved_damage(reduced: float, source: Player = null, damage_kind: StringName = &"direct") -> void:
	super._apply_resolved_damage(reduced, source, damage_kind)
	queue_redraw()
