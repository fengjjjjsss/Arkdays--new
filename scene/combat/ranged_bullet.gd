## =============================================================================
## ranged_bullet.gd — 远程施法者的慢速弹（复制 boss_bullet 结构并调参）
## =============================================================================
## 直线飞行，命中玩家造成 damage（默认 1）伤害；撞墙/超时/命中后消失。
## 与 boss_bullet.gd 的区别：
##   - 速度 110（低于玩家子弹 320 与 Boss 子弹 200）
##   - 寿命 2.5s
##   - 青色视觉（ranged_bullet.tscn 的 Polygon2D），与 Boss 红色弹区分
## =============================================================================
extends Area2D
class_name RangedBullet

## 飞行速度（像素/秒）——大幅下调（远程怪子弹，慢速可读）
@export var speed: float = 60.0
## 最长存活时间（秒）——飞行最远距离 = 速度×寿命 = 60×1.25 = 75px（原 150 的 1/2）
@export var max_lifetime: float = 1.25

## 飞行方向（单位向量）
var direction: Vector2 = Vector2.RIGHT
## 伤害值
var hostile_source_ref: WeakRef = null ## 荆棘反击的原发射者，死亡后不保留强引用。
var damage: float = 1
var damage_kind: StringName = &"projectile" ## 法术弹反射后仍保留法术类型。
## 剩余存活时间
var _life: float = 0.0
## 是否已命中（防止重复触发）
var _has_hit: bool = false
var hit_radius: float = 2.67 ## 默认远程源石虫沿用原碰撞；术士/碎骨为4px。
var projectile_tint: Color = Color(0.3, 0.9, 1.0) ## 外圈颜色，白芯独立保留。
var short_tail: bool = false ## 仅碎骨枪弹使用六像素以内短尾。
var _pixel_visual: bool = false ## 普通远程虫继续使用原场景视觉。
## ——— 防反（弑君者斩击）相关：被反射的子弹改打敌人，命中后可以由 III 级连锁再发射 ———
const PLAYER_MASK: int = 2 ## 命中玩家（layer 2）
const ENEMY_MASK: int = 4 ## 命中敌人躯干（layer 3 = EnemyBody）
var reflected: bool = false ## true = 当前是"我方反射弹"，只打敌人
var reflect_source: Player = null ## 反射者（伤害归因，击杀算他的）
var chain_reflect: bool = false ## 防反III：命中后再向最近敌人发射
var reflect_damage: float = 1.0
var _base_speed: float = -1.0 ## C048：本弹最终配置的原始速度，首次飞行前一次性快照（<0 = 尚未快照）。
var _hostile_speed_scale: float = 1.0 ## C048：创建时快照的敌对速度倍率，之后获得/失去藏品不改本弹。

## C048：首次飞行前快照原速与敌对倍率；敌对弹速度×倍率、剩余寿命÷倍率，理论射程不变；只执行一次。
func _ensure_flight_baseline() -> void:
	if _base_speed >= 0.0:
		return
	_base_speed = speed
	_hostile_speed_scale = CollectibleCatalog.hostile_projectile_speed_multiplier()
	if is_hostile_flight() and _hostile_speed_scale < 1.0:
		speed = _base_speed * _hostile_speed_scale
		_life /= _hostile_speed_scale

## 当前是否为敌方实体弹：公开给共享风险层按真实阵营过滤（反射后的友方弹不应触发避险）。
func is_hostile_flight() -> bool:
	return _is_hostile_flight()

## 阵营判定唯一实现（子类覆写点）：未反射且只打玩家层；第四章弹按 attacker_team 覆写本私有函数。
func _is_hostile_flight() -> bool:
	return not reflected and (collision_mask & PLAYER_MASK) != 0

## 术士与碎骨共用放大的像素弹，真实圆形碰撞和外圈半径保持一致。
func configure_pixel_visual(tint: Color, with_tail: bool = false) -> void:
	projectile_tint = tint
	short_tail = with_tail
	hit_radius = 4.0
	_pixel_visual = true
	if is_node_ready():
		_apply_pixel_visual()

## 隐藏原小弹图层，独立复制碰撞资源，避免改变其他弹丸实例。
func _apply_pixel_visual() -> void:
	for node_name: String in ["VisualOuter", "VisualCore"]:
		var visual: CanvasItem = get_node_or_null(node_name) as CanvasItem
		if visual != null:
			visual.hide()
	var collision: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collision != null:
		var circle: CircleShape2D = CircleShape2D.new()
		circle.radius = hit_radius
		collision.shape = circle
	queue_redraw()

## 逐像素绘制圆形外圈及中心白点；尾巴为纯视觉，不增加命中长度。
func _draw() -> void:
	if not _pixel_visual:
		return
	if short_tail:
		for step: int in [2, 4, 6]:
			var tail_position: Vector2 = (-direction * float(step)).round()
			draw_rect(Rect2(tail_position - Vector2.ONE, Vector2(2, 2)), Color(projectile_tint, 0.5 * (1.0 - float(step) / 8.0)))
	for y: int in range(-4, 4):
		for x: int in range(-4, 4):
			var sample: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5)
			if sample.length_squared() <= hit_radius * hit_radius:
				draw_rect(Rect2(Vector2(x, y), Vector2.ONE), projectile_tint)
	draw_rect(Rect2(Vector2(-1, -1), Vector2(2, 2)), Color.WHITE)


func _ready() -> void:
	_life = max_lifetime
	add_to_group(&"enemy_bullet") ## 供弑君者"防反"扫描（反射后仍在组里，回弹的子弹可以再被反射）
	if _pixel_visual:
		_apply_pixel_visual()
	body_entered.connect(_on_body_entered)


## 防反II：被斩击抵消后"改为反射"——原方向反向飞回，并改成打敌人（伤害归因给反射者）。
func reflect_back(reflector: Player, damage_value: float, chain: bool) -> void:
	reflect_setup(reflector, damage_value, chain)
	direction = -direction


## 防反III：向指定目标（最近的敌人）发射。
func reflect_toward(reflector: Player, damage_value: float, chain: bool, target_position: Vector2) -> void:
	reflect_setup(reflector, damage_value, chain)
	var aim: Vector2 = target_position - global_position
	if not aim.is_zero_approx():
		direction = aim.normalized()


## 变回"敌方子弹"：朝弑君者飞回去，重新成为他需要处理的攻击（防反III 的乒乓回弹）。
func return_to_player(target_position: Vector2) -> void:
	_ensure_flight_baseline()
	reflected = false
	collision_mask = PLAYER_MASK
	_has_hit = false
	_life = max_lifetime
	## C048：重新转为敌对时只按创建快照施加一次倍率，寿命同步延长，射程口径不漂移。
	if is_hostile_flight():
		speed = _base_speed * _hostile_speed_scale
		_life = max_lifetime / _hostile_speed_scale
	else:
		speed = _base_speed
	modulate = Color.WHITE
	var aim: Vector2 = target_position - global_position
	if not aim.is_zero_approx():
		direction = aim.normalized()


func reflect_setup(reflector: Player, damage_value: float, chain: bool) -> void:
	_ensure_flight_baseline()
	reflected = true
	speed = _base_speed ## C048：反射转友方恢复原速；寿命重置沿用原规则，不叠乘。
	reflect_source = reflector
	chain_reflect = chain
	reflect_damage = maxf(damage_value, 0.5)
	damage = reflect_damage
	collision_mask = ENEMY_MASK
	_has_hit = false
	_life = maxf(max_lifetime, 1.2)
	## 视觉上区分阵营：反射弹偏暖红（像素弹改 tint，原场景弹用 modulate）
	projectile_tint = Color(1.0, 0.5, 0.42)
	modulate = Color(1.0, 0.75, 0.7)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _has_hit:
		return
	_ensure_flight_baseline()
	# 撞墙检测（World 层射线）
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	if space != null:
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(
			global_position, global_position + direction * (speed * delta + 6.0), 1)
		var wall: Dictionary = space.intersect_ray(query)
		if not wall.is_empty():
			var blocker: Object = wall.get("collider") as Object
			if blocker != null and blocker.has_method(&"receive_wreck_damage"):
				blocker.call(&"receive_wreck_damage", damage, damage_kind, str(get("attacker_team")) if get("attacker_team") != null else "enemy") ## 第五层残骸：撞上即扣耐久。
			queue_free()
			return
	# 移动
	global_position += direction * speed * delta
	_life -= delta
	if _life <= 0.0:
		queue_free()


## 般若之角将敌弹原路弹回，保持命中时的弹体伤害与伤害类型。
func _try_hannya_reflection(body: Node2D, amount: float) -> bool:
	var player: Player = body as Player
	if player == null or not is_hostile_flight() or not CollectibleCombat.reflects_weak_bullet(player, amount):
		return false
	reflect_back(player, amount, false)
	## 弑君者防反有半点伤害下限，般若之角保留原值。
	reflect_damage = amount
	damage = amount
	return true


## 碰撞时先结算反弹，再由敌我各自的伤害入口完成命中。
func _on_body_entered(body: Node2D) -> void:
	if _has_hit:
		return
	if reflected:
		## 反射弹只打敌人，伤害归因给反射者（这样击杀也能触发血盾/收刀等）
		var enemy: Enemy = body as Enemy
		if enemy == null or enemy.is_dead:
			return
		_has_hit = true
		if has_meta(&"w_basic_projectile") and is_instance_valid(reflect_source):
			reflect_source.apply_w_basic_hit(self, enemy, reflect_damage, damage_kind)
		else:
			enemy._take_damage(reflect_damage, reflect_source, damage_kind)
		if chain_reflect and is_instance_valid(reflect_source) and reflect_source.has_method("on_reflected_bullet_hit"):
			reflect_source.call("on_reflected_bullet_hit", global_position, enemy, damage_kind)
		queue_free()
		return
	if body is Player:
		if _try_hannya_reflection(body, damage):
			return
		_has_hit = true
		var owner_ref: WeakRef = get("shooter_ref") as WeakRef if get("shooter_ref") != null else hostile_source_ref
		body.receive_attack(damage, damage_kind, owner_ref.get_ref() as Node if owner_ref != null else null)
		queue_free()


## 初始化：方向 + 伤害
func setup(shoot_direction: Vector2, bullet_damage: float = 1.0) -> void:
	direction = shoot_direction.normalized()
	damage = bullet_damage
