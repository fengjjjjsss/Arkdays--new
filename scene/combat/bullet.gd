extends Area2D
class_name Bullet

## =============================================================================
## Bullet — 子弹类
## =============================================================================
## 整个游戏中最简单的类之一，适合新手入门理解。
##
## 【全局思路】
##   子弹只有一个任务：沿着一个方向直线飞行，撞到东西就消失。
##   每帧做两件事：① 移动位置 ② 判断是否撞墙/超时。
##
## 【关键机制：双重碰撞检测】
##   1. 连续射线检测：检查枪口补段与每帧飞行段的最近墙/敌人，
##      避免贴脸盲区、穿墙和高速越过敌人。
##   2. 区域检测 (_on_area_entered)：当子弹的 Area2D 与敌人的
##      触碰区域重叠时触发，标记命中并销毁。
##
## 【生命周期】
##   创建 → setup(方向) → 每帧飞行 → 撞墙/命中/超时 → queue_free()
## =============================================================================

# ——— 常量 ———
## 墙壁所在的物理层编号（World = layer 1）
const WORLD_COLLISION_MASK := 1
## 敌人的触碰/受击区域层编号
const ENEMY_COLLISION_MASK := 8

# ——— 导出变量（可在编辑器中修改） ———
## 子弹飞行速度（像素/秒），默认 320
@export var speed: float = 320.0
## 子弹最大存活时间（秒），超时自动销毁，防止无限飞行
@export var max_lifetime: float = 2.0

# ——— 运行时状态（每颗子弹独立拥有） ———
## 当前飞行方向，必须是单位向量（长度为 1）
## 例如 Vector2.RIGHT 表示向右飞
var direction: Vector2 = Vector2.RIGHT
## 剩余存活时间（秒），从 max_lifetime 开始倒数
var remaining_lifetime: float = 0.0
## 是否已经命中目标，防止重复触发销毁逻辑
var _has_hit: bool = false
var _damage_source: WeakRef = null ## 原发射者弱引用，换主控后仍归因原队员
var damage: float = 1.0 ## Damage is assigned by the shooter before spawning.
## 只无视一部分防御（碎骨穿甲弹 = 0.5）；1.0 表示完全遵守防御，其他人保持默认。
var defense_scale: float = 1.0
## 剩余可穿透敌人数（0 = 命中即销毁，等价旧行为）
var ricochet_remaining: int = 0 ## 弹射跳数快照；与穿透分别结算。
var pierce_remaining: int = 0
## 已结算过的敌人（穿透时防同一敌人反复扣血，射线与区域信号共用）
var _pierced_enemies: Array[Enemy] = []
## 优势枪位（碎骨台上）：命中点落在此全局矩形内的地图障碍（World 层）不阻挡子弹；
## 矩形外视为房间边界照常阻挡。空矩形保持旧行为，不改敌人命中与对敌穿透。
var obstacle_pass_rect: Rect2 = Rect2()
const OBSTACLE_PASS_STEP: float = 0.5 ## 穿障后从命中点沿弹道前移的距离（px）。
const OBSTACLE_PASS_LIMIT: int = 64 ## 单段最多连续穿过的障碍面数，防止异常几何死循环。


# =============================================================================
# 生命周期函数
# =============================================================================

## _ready() — 节点进入场景时自动调用一次
## 在这里设置初始存活时间，并连接碰撞信号
func _ready() -> void:
	remaining_lifetime = max_lifetime
	var source: Player = _damage_source.get_ref() as Player if _damage_source != null else null
	var state: Node = get_node_or_null("/root/GameState")
	if is_instance_valid(source) and source.effect_role() == "w" and state != null:
		ricochet_remaining = int(state.call("get_role_series_stat", "w", "ricochet", "ricochet_count"))
		if ricochet_remaining > 0:
			damage = maxf(0.0, damage - float(state.call("get_role_series_stat", "w", "ricochet", "ricochet_damage_penalty")))
	# 当有其他 Area2D 进入子弹的碰撞区域时，自动调用 _on_area_entered
	area_entered.connect(_on_area_entered)


## 连续检测本帧飞行段，防止高速穿敌与同一发重复伤害。
func _physics_process(delta: float) -> void:
	if _has_hit:
		return
	## 引信（W）的盒子命中并入下面的弹道扫掠：与墙/敌人按实际先后结算
	var next_position: Vector2 = global_position + direction * speed * delta
	if _sweep_segment(global_position, next_position):
		return
	global_position = next_position
	remaining_lifetime -= delta
	if remaining_lifetime <= 0.0:
		queue_free()


## 引信：本段弹道上第一个"从圈外进入"的可计数小丑盒子 {bomb, distance, point}；没有返回 {}。
## 盒子没有碰撞体，按部署时快照的命中半径做线段-圆求交；从圈内出发（W 站在盒子上开枪）
## 是在离开盒子，不算命中。只有原发射者是 W 的子弹参与；盒子没有引信快照时零成本跳过。
## 注意：这里用动态取 autoload（`/root/GameState`）而不是静态标识符——子弹脚本会被
## 玩家/队伍脚本 preload，静态引用 autoload 会在"编辑器导入/--check-only"这类
## 没有 autoload 的编译上下文里直接编译失败（项目已知坑，见 README 排查章节）。
func _fuse_box_on_segment(origin: Vector2, destination: Vector2) -> Dictionary:
	var source: Player = _damage_source.get_ref() as Player if _damage_source != null else null
	if not is_instance_valid(source) or not is_inside_tree():
		return {}
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null or str(gs.call("role_of", source)) != "w":
		return {}
	var segment: Vector2 = destination - origin
	var length: float = segment.length()
	if length <= 0.0:
		return {}
	var unit: Vector2 = segment / length
	var best: Dictionary = {}
	for node: Node in get_tree().get_nodes_in_group(&"w_time_bomb"):
		var bomb: Node2D = node as Node2D
		if bomb == null or not bomb.has_method("accepts_fuse_hit") or not bool(bomb.call("accepts_fuse_hit")):
			continue
		var radius: float = float(bomb.get("fuse_hit_radius"))
		var offset: Vector2 = origin - bomb.global_position
		var outside: float = offset.length_squared() - radius * radius
		if outside <= 0.0:
			continue ## 从圈内出发：正在离开盒子
		var along: float = offset.dot(unit)
		var discriminant: float = along * along - outside
		if along >= 0.0 or discriminant < 0.0:
			continue ## 背离盒子或擦边错过
		var distance: float = -along - sqrt(discriminant)
		if distance > length or (not best.is_empty() and distance >= float(best["distance"])):
			continue
		best = {"bomb": bomb, "distance": distance, "point": origin + unit * distance}
	return best


## 引信：子弹停在盒子边缘并把一次命中交给盒子；盒子拒收（已终结）时返回 false，子弹照常飞行。
func _consume_on_fuse_box(fuse_hit: Dictionary) -> bool:
	var bomb: Node2D = fuse_hit.get("bomb") as Node2D
	if not is_instance_valid(bomb) or not bool(bomb.call("receive_fuse_hit", get_instance_id())):
		return false
	global_position = fuse_hit.get("point", global_position)
	_has_hit = true
	set_deferred("monitoring", false)
	queue_free()
	return true


## 从玩家中心检查到枪口；贴脸目标与枪口前的墙均不能被跳过。
func launch_from(origin: Vector2, muzzle: Vector2) -> void:
	global_position = origin
	if not _sweep_segment(origin, muzzle):
		global_position = muzzle


## 无敌驻场Boss不吃子弹：怪贴到百夫长身边时，子弹必须能穿过去打到后面的怪（用户反馈）。
## 只在真实无敌（一阶段/摧台转场）时放行；二、三阶段的百夫长照常被打。
func _blocks_bullet(enemy: Enemy) -> bool:
	if enemy.has_method("is_centurion_invulnerable") and bool(enemy.call("is_centurion_invulnerable")):
		return false
	return true


## 枪口补段和飞行段共用最近碰撞查询，墙先命中时不伤害其后敌人。
## 引信盒子也在同一条线上比先后：墙或更近的敌人挡在前面时盒子不计数；穿透弹打穿前面的
## 敌人后仍会在盒子处终结，一发子弹最多给一个盒子计一次。
func _sweep_segment(origin: Vector2, destination: Vector2) -> bool:
	var fuse_hit: Dictionary = _fuse_box_on_segment(origin, destination)
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(origin, destination, WORLD_COLLISION_MASK | ENEMY_COLLISION_MASK)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.hit_from_inside = true
	var ignored: Array[RID] = []
	var passes: int = 0 ## 本段已穿过的内部障碍面数（优势枪位）。
	while true:
		query.exclude = ignored
		var hit: Dictionary = space.intersect_ray(query)
		var hit_pos: Vector2 = hit.get("position", origin)
		if not fuse_hit.is_empty() and (hit.is_empty() or origin.distance_to(hit_pos) >= float(fuse_hit["distance"])):
			if _consume_on_fuse_box(fuse_hit):
				return true
			fuse_hit = {}
		if hit.is_empty():
			return false
		var collider: Node = hit.get("collider") as Node
		if collider is Area2D:
			var enemy: Enemy = collider.get_parent() as Enemy
			if enemy != null and not enemy.is_dead and not _pierced_enemies.has(enemy) and _blocks_bullet(enemy):
				if pierce_remaining > 0 and ricochet_remaining <= 0:
					# 穿透：结算伤害后从命中点继续扫掠；子弹本帧照常前进（不改 global_position）
					hit_enemy(enemy)
					ignored.append(hit["rid"])
					query.from = hit_pos + (destination - origin).normalized() * 0.25
					continue
				global_position = hit_pos
				return hit_enemy(enemy)
			ignored.append(hit["rid"])
			continue
		if _passes_obstacle(hit_pos) and passes < OBSTACLE_PASS_LIMIT:
			passes += 1
			query.hit_from_inside = false ## 从障碍内部继续扫掠时忽略当前障碍体
			query.from = hit_pos + (destination - origin).normalized() * OBSTACLE_PASS_STEP
			continue
		if collider != null and collider.has_method(&"receive_wreck_damage"):
			collider.call(&"receive_wreck_damage", damage, &"direct", "player") ## 第五层残骸：穿透弹也在此受阻。
		_has_hit = true
		queue_free()
		return true
	return false


## 优势枪位：只有设置了放行矩形且命中点在矩形内才视为可穿过的内部障碍。
func _passes_obstacle(point: Vector2) -> bool:
	return obstacle_pass_rect.has_area() and obstacle_pass_rect.has_point(point)


## 区域信号与射线命中共享一次性结算；穿透时按层数递减，其余行为与旧版一致。
func set_damage_source(source: Player) -> void:
	_damage_source = weakref(source) if source != null else null

## 穿透和区域碰撞均按原射手归因实际伤害。
func hit_enemy(enemy: Enemy) -> bool:
	if _has_hit or enemy == null or enemy.is_dead or _pierced_enemies.has(enemy):
		return false
	var source: Player = _damage_source.get_ref() as Player if _damage_source != null else null
	if has_meta(&"w_basic_projectile") and is_instance_valid(source):
		source.apply_w_basic_hit(self, enemy, damage, &"direct", defense_scale)
	else:
		var previous_attack: int = CollectibleCombat.begin_basic_attack(source)
		enemy._take_damage(damage, source, &"direct", false, defense_scale)
		CollectibleCombat.end_basic_attack(previous_attack)
	## 奇袭（W）：隐匿状态下命中敌人时按概率产生一次小爆炸，由射手决定
	if is_instance_valid(source) and source.has_method("on_bullet_hit_enemy"):
		source.call("on_bullet_hit_enemy", enemy, enemy.global_position)
	_pierced_enemies.append(enemy)
	if ricochet_remaining > 0 and _ricochet_from(enemy):
		return true
	if pierce_remaining > 0:
		pierce_remaining -= 1
		return true
	_has_hit = true
	set_deferred("monitoring", false)
	queue_free()
	return true


# =============================================================================
# 初始化函数（由 Player 调用）
# =============================================================================

## 弹射从本次命中的位置转向最近的未命中敌人，后续飞行仍受墙壁与寿命限制。
func _ricochet_from(origin: Enemy) -> bool:
	var target: Enemy = null
	var nearest: float = INF
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var candidate: Enemy = node as Enemy
		if candidate == null or candidate.is_dead or _pierced_enemies.has(candidate) or not _blocks_bullet(candidate):
			continue
		var team: Variant = candidate.get("team")
		if team != null and str(team) != "enemy":
			continue
		var gap: float = origin.global_position.distance_squared_to(candidate.global_position)
		if gap < nearest:
			nearest = gap
			target = candidate
	if target == null:
		return false
	ricochet_remaining -= 1
	global_position = origin.global_position
	setup(global_position.direction_to(target.global_position))
	return true

## setup() — 设置子弹的飞行方向
## 由 Player._spawn_bullet() 在生成子弹时调用
## initial_direction: 射击方向向量，会被归一化为单位向量
func setup(initial_direction: Vector2) -> void:
	if initial_direction != Vector2.ZERO:
		direction = initial_direction.normalized()  # 确保方向向量长度为 1
	# 旋转子弹精灵，让它朝向飞行方向（看起来更自然）
	rotation = direction.angle()


# =============================================================================
# 碰撞检测
# =============================================================================

## 区域检测补足子弹半径擦碰；与连续射线共享一次伤害结算。
func _on_area_entered(area: Area2D) -> void:
	if _has_hit or area is Bullet:
		return
	var enemy: Enemy = area.get_parent() as Enemy
	if enemy != null and _blocks_bullet(enemy):
		hit_enemy(enemy)
