## =============================================================================
## ai_controller.gd — AI 自动操控系统（自动测试 / 人机队友复用）
## =============================================================================
## 挂在任意 CharacterBody2D 旁（本项目由 DevMenu 挂到当前场景，自动接管
## player 组目标），每个物理帧计算"移动方向 + 射击方向"，写回目标节点的
## ai_move_input / ai_shoot_input；目标节点在 ai_enabled == true 时使用
## 这两个输入驱动自身（见 player.gd 的接入）。
##
## 四大决策：
##   1. 移动方向 — 对 8 个方向打分，取最高分：
##      * 威胁扣分：扫描 SCAN_RADIUS 内敌人，按类型危险系数 × (半径/距离)
##        加权，方向扇区与敌人越接近扣分越多（多个敌人会叠加）；
##      * 道具加分：扫描 PICKUP_RADIUS 内道具，按类型价值 × (半径/距离) 加权；
##      * 墙壁扣分：方向前方 WALL_PROBE_DISTANCE 内有 World 层墙体 → 重罚；
##      * 噪声 + 动量：±SCORE_NOISE 随机扰动打破平局，上一帧最优方向加
##        DIRECTION_MOMENTUM 保持移动连贯。
##   2. 射击方向 — 瞄准"最近威胁"（距离 ÷ 危险系数 最小者）；
##      无敌人时朝移动方向射击。
##   3. 防卡死 — 位置环形缓冲窗口内净位移过小且持续超时 → 强制随机转向；
##      同一方向连续选择过久 → 强制扰动（避免贴墙往返）。
##   4. 复用接口 — target_body 驱动任意 CharacterBody2D（默认 player 组
##      第一个）；enabled 总开关；auto_aim 控制是否自动射击。
##
## 敌人/道具扫描：优先 get_nodes_in_group("enemy" / "pickup")（本项目
## enemy.gd / pickup.gd 均已加入对应组）；组为空时兜底递归遍历
## current_scene 按类型收集，未来新增敌人/道具未入组也能工作。
## =============================================================================
extends Node
class_name AIController

# =============================================================================
# 常量
# =============================================================================

## 八个方向单位向量（对角线与 Input.get_vector 语义一致，长度 1）
const DIRECTION_8: Array[Vector2] = [
	Vector2(1.0, 0.0),
	Vector2(-1.0, 0.0),
	Vector2(0.0, 1.0),
	Vector2(0.0, -1.0),
	Vector2(0.7071, 0.7071),
	Vector2(-0.7071, 0.7071),
	Vector2(0.7071, -0.7071),
	Vector2(-0.7071, -0.7071),
]

## 敌人威胁扫描半径（像素）
const SCAN_RADIUS := 260.0
## 道具吸引扫描半径（像素）
const PICKUP_RADIUS := 240.0
## 方向扇区判定：敌人/道具方向与候选方向点积 ≥ 该值才计入
const DIRECTION_ALIGN_THRESHOLD := 0.25
## 前方墙壁射线探测距离（像素）
const WALL_PROBE_DISTANCE := 48.0
## 方向前方有墙的固定扣分
const WALL_PENALTY := 60.0
## 威胁距离下限（防止除零 / 贴脸扣分爆表）
const MIN_THREAT_DISTANCE := 24.0
## 道具距离下限
const PICKUP_MIN_DISTANCE := 36.0
## 墙壁所在的物理层（World = layer 1）
const WALL_COLLISION_MASK := 1
## 每帧打分随机扰动幅度（打破平局 / 探索）
const SCORE_NOISE := 0.35
## 上一帧最优方向的小幅加权（保持移动连贯，避免高频抖动）
const DIRECTION_MOMENTUM := 0.5

## 敌人类型 → 危险系数（bomber 高 / fast 中 / basic 低 / shelled 低）
const ENEMY_DANGER := {
	EnemyConfig.EnemyType.BOMBER: 3.0,
	EnemyConfig.EnemyType.FAST_SMALL: 2.0,
	EnemyConfig.EnemyType.BASIC: 1.2,
	EnemyConfig.EnemyType.SHELLED: 0.9,
	EnemyConfig.EnemyType.RANGED: 2.5,
}
## shelled 低于该距离时开始额外放大（"低危险但靠近也扣分"）
const SHELLED_CLOSE_RANGE := 90.0
## shelled 近距离额外放大系数
const SHELLED_CLOSE_BOOST := 0.5

## 道具类型 → 吸引价值（shield 高 / spiral·rapid 中 / speed 低）
const PICKUP_VALUE := {
	PickupConfig.PickupType.SHIELD: 3.0,
	PickupConfig.PickupType.SPIRAL: 1.6,
	PickupConfig.PickupType.RAPID: 1.6,
	PickupConfig.PickupType.SPEED: 1.0,
}

## 射击瞄准范围（子弹 320px/s × 最长 2s ≈ 640px，取 520 保证命中）
const SHOOT_RANGE := 520.0

## 卡死检测：位置历史窗口（帧数）
const STUCK_WINDOW_FRAMES := 30
## 窗口内净位移小于该值视为"几乎没动"（像素）
const STUCK_MIN_DISPLACEMENT := 8.0
## 几乎没动持续超过该秒数判定卡死
const STUCK_TIMEOUT := 1.5
## 强制转向持续时间（秒）
const FORCED_DIR_DURATION := 0.6
## 同一方向连续选择超过该帧数 → 强制扰动（避免贴墙往返）
const SAME_DIR_JITTER_FRAMES := 45
## 左右抽搐检测窗口（秒）：窗口内方向翻转 ≥ JITTER_FLIP_THRESHOLD 次判定为抽搐
const JITTER_WINDOW := 0.5
## 抽搐判定阈值（窗口内方向翻转次数）
const JITTER_FLIP_THRESHOLD := 4
## 抽搐锁定时长（秒）：锁定后强制走当前方向（即使危险）
const JITTER_LOCK_TIME := 0.6

# =============================================================================
# 导出变量（Inspector 可调 / 队友复用）
# =============================================================================

## 被操控的目标（任意 CharacterBody2D / Node2D）；null 时自动找 player 组第一个
@export var target_body: Node = null
## 总开关：false 时停止决策并清空写回输入
@export var enabled: bool = true
## 自动瞄准射击：false 时只控制移动（未来可做纯移动队友）
@export var auto_aim: bool = true

# =============================================================================
# 运行时状态
# =============================================================================

## 内部强类型目标引用（从 target_body 解析，避免每帧 as 转换）
var _target: Node2D = null
## 位置历史环形缓冲（卡死检测用）
var _position_history: Array[Vector2] = []
## 几乎没动的累计秒数
var _stuck_elapsed: float = 0.0
## 累计运行时间（秒，抽搐窗口计时用）
var _elapsed: float = 0.0
## 方向翻转时间戳（抽搐检测窗口）
var _flip_timestamps: Array[float] = []
## 抽搐锁定时长剩余（秒）
var _jitter_lock_timer: float = 0.0
## 抽搐锁定的方向（即使危险也走）
var _jitter_lock_dir: Vector2 = Vector2.RIGHT
## 强制转向的方向
var _forced_dir: Vector2 = Vector2.RIGHT
## 强制转向剩余秒数
var _forced_dir_timer: float = 0.0
## 上一帧最优方向的下标
var _last_dir_index: int = -1
## 连续选择同一方向的帧数
var _same_dir_frames: int = 0

# =============================================================================
# 生命周期
# =============================================================================

## _ready() — 进入场景树时解析默认目标
func _ready() -> void:
	if target_body == null:
		target_body = _find_default_target()
	_forced_dir = Vector2.RIGHT

## _physics_process() — 每物理帧决策并写回目标
## 流程：解析目标 → 同步 ai_enabled → 计算移动/射击方向 → 写回
func _physics_process(delta: float) -> void:
	_elapsed += delta
	_ensure_target()
	if _target == null:
		return
	if not _target.is_inside_tree():
		_clear_ai_inputs()
		return
	# 玩家死亡后停止操控（其他 CharacterBody2D 无 current_hp 时跳过）
	if _target is Player and (_target as Player).current_hp <= 0:
		_clear_ai_inputs()
		return
	# 同步托管开关：目标支持 ai_enabled 时跟随本控制器的 enabled
	_target.set("ai_enabled", enabled)
	if not enabled:
		_clear_ai_inputs()
		return
	var move_dir: Vector2 = _decide_move(delta)
	var actor_speed: float = float(_target.call("_get_effective_move_spped")) if _target.has_method("_get_effective_move_spped") else 96.0
	var laser_escape: Dictionary = SquadAIBase.chapter3_laser_escape(_target, move_dir, actor_speed)
	if bool(laser_escape["active"]):
		move_dir = laser_escape["move"] as Vector2
	var shoot_dir: Vector2 = move_dir
	if auto_aim:
		shoot_dir = _decide_shoot(move_dir)
	_target.set("ai_move_input", move_dir)
	_target.set("ai_shoot_input", shoot_dir)

# =============================================================================
# 目标解析与复用接口
# =============================================================================

## 确保 _target 与 target_body 一致（支持运行时更换目标）
func _ensure_target() -> void:
	if target_body == null:
		target_body = _find_default_target()
	var candidate: Node2D = target_body as Node2D
	if candidate != _target:
		_target = candidate
		_reset_runtime_state()

## 默认目标：player 组第一个节点
func _find_default_target() -> Node:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group(&"player")

## 目标更换时重置运行时状态，避免旧目标的卡死数据串味
func _reset_runtime_state() -> void:
	_position_history.clear()
	_stuck_elapsed = 0.0
	_forced_dir_timer = 0.0
	_last_dir_index = -1
	_same_dir_frames = 0

## 清空写回输入（关闭 / 无目标 / 目标死亡时调用）
func _clear_ai_inputs() -> void:
	if _target == null:
		return
	_target.set("ai_move_input", Vector2.ZERO)
	_target.set("ai_shoot_input", Vector2.ZERO)

# =============================================================================
# 决策 1：移动方向（8 方向打分）
# =============================================================================

## 对 8 个方向打分，返回得分最高的方向向量
## 得分 = 道具加分 - 威胁扣分 - 墙壁扣分 + 上一帧动量 + 随机噪声
func _decide_move(delta: float) -> Vector2:
	var pos: Vector2 = _target.global_position
	var enemies: Array[Node] = _scan_enemies()
	var pickups: Array[Node] = _scan_pickups()
	var scores: Array[float] = []
	scores.resize(DIRECTION_8.size())
	for i in range(DIRECTION_8.size()):
		var dir: Vector2 = DIRECTION_8[i]
		var score: float = 0.0
		score -= _threat_score(pos, dir, enemies)
		score -= _projectile_path_score(pos, dir)
		score += _pickup_score(pos, dir, pickups)
		score -= _wall_penalty(pos, dir)
		if i == _last_dir_index:
			score += DIRECTION_MOMENTUM
		score += randf_range(-SCORE_NOISE, SCORE_NOISE)
		scores[i] = score
	var best_index: int = _argmax(scores)
	_update_direction_persistence(best_index, _elapsed)
	# 卡死检测（优先级最高）：位置几乎没动持续超时 → 强制转向
	_update_stuck(delta)
	# 左右抽搐锁定（优先级次高）：窗口内方向翻转过多 → 强制走当前方向（即使危险）
	if _jitter_lock_timer > 0.0:
		_jitter_lock_timer = maxf(_jitter_lock_timer - delta, 0.0)
		return _jitter_lock_dir
	if _forced_dir_timer > 0.0:
		_forced_dir_timer = maxf(_forced_dir_timer - delta, 0.0)
		return _forced_dir
	# 同一方向选择过久 → 强制扰动，避免贴墙往返
	if _same_dir_frames >= SAME_DIR_JITTER_FRAMES:
		_trigger_forced_turn(best_index)
		return _forced_dir
	return DIRECTION_8[best_index]

## 威胁扣分：方向扇区内每个敌人按 危险系数 × (SCAN_RADIUS / 距离) 加权累加
## 距离越近扣分越多；同一方向的多个敌人会叠加
func _threat_score(pos: Vector2, dir: Vector2, enemies: Array[Node]) -> float:
	var score: float = 0.0
	for node in enemies:
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or enemy.is_stealthed() or not enemy.is_inside_tree() or (enemy.has_method("is_centurion_invulnerable") and enemy.call("is_centurion_invulnerable")):
			continue
		var offset: Vector2 = enemy.global_position + enemy.velocity * 0.2 - pos
		var distance: float = offset.length()
		if distance > SCAN_RADIUS or distance < 0.001:
			continue
		var align: float = (offset / distance).dot(dir)
		if align < DIRECTION_ALIGN_THRESHOLD:
			continue
		var enemy_type: int = EnemyConfig.EnemyType.BASIC
		if enemy.config != null:
			enemy_type = enemy.config.enemy_type
		var danger: float = ENEMY_DANGER.get(enemy_type, 1.0)
		var weight: float = danger * (SCAN_RADIUS / maxf(distance, MIN_THREAT_DISTANCE))
		# shelled 危险系数低但靠近同样致命：近距离额外放大
		if enemy_type == EnemyConfig.EnemyType.SHELLED and distance < SHELLED_CLOSE_RANGE:
			weight *= 1.0 + SHELLED_CLOSE_BOOST
		score += weight * align
	return score

## 道具加分：方向扇区内每个道具按 价值 × (PICKUP_RADIUS / 距离) 加权累加
func _pickup_score(pos: Vector2, dir: Vector2, pickups: Array[Node]) -> float:
	var score: float = 0.0
	for node in pickups:
		var pickup: Pickup = node as Pickup
		if pickup == null or not pickup.is_inside_tree():
			continue
		var offset: Vector2 = pickup.global_position - pos
		var distance: float = offset.length()
		if distance > PICKUP_RADIUS or distance < 0.001:
			continue
		var align: float = (offset / distance).dot(dir)
		if align < DIRECTION_ALIGN_THRESHOLD:
			continue
		var pickup_type: int = PickupConfig.PickupType.SPEED
		if pickup.config != null:
			pickup_type = pickup.config.pickup_type
		var value: float = PICKUP_VALUE.get(pickup_type, 1.0)
		score += value * (PICKUP_RADIUS / maxf(distance, PICKUP_MIN_DISTANCE)) * align
	return score

## 墙壁扣分：方向前方 WALL_PROBE_DISTANCE 内有 World 层墙体 → 重罚，越近罚越重
func _wall_penalty(pos: Vector2, dir: Vector2) -> float:
	var space: PhysicsDirectSpaceState2D = _target.get_world_2d().direct_space_state
	if space == null:
		return 0.0
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(
		pos, pos + dir * WALL_PROBE_DISTANCE, WALL_COLLISION_MASK)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var result: Dictionary = space.intersect_ray(query)
	if result.is_empty():
		return 0.0
	var hit_position: Vector2 = result.get("position", pos + dir * WALL_PROBE_DISTANCE)
	var hit_distance: float = pos.distance_to(hit_position)
	var factor: float = clampf(1.0 + (WALL_PROBE_DISTANCE - hit_distance) / WALL_PROBE_DISTANCE, 1.0, 2.0)
	return WALL_PENALTY * factor

## 返回数组最大值的下标（并列时取第一个）
func _argmax(values: Array[float]) -> int:
	var best_index: int = 0
	var best_value: float = values[0]
	for i in range(1, values.size()):
		if values[i] > best_value:
			best_value = values[i]
			best_index = i
	return best_index

# =============================================================================
# 决策 4：防卡死
# =============================================================================

## 更新位置历史并检测卡死：窗口内净位移过小且持续超时 → 强制随机转向
func _update_stuck(delta: float) -> void:
	_position_history.append(_target.global_position)
	if _position_history.size() > STUCK_WINDOW_FRAMES:
		_position_history.pop_front()
	if _position_history.size() < STUCK_WINDOW_FRAMES:
		return
	var oldest: Vector2 = _position_history[0]
	var newest: Vector2 = _position_history[_position_history.size() - 1]
	if newest.distance_to(oldest) >= STUCK_MIN_DISPLACEMENT:
		_stuck_elapsed = 0.0
		return
	_stuck_elapsed += delta
	if _stuck_elapsed < STUCK_TIMEOUT:
		return
	# 判定卡死：强制随机转向，并清空历史避免立刻重复触发
	_trigger_forced_turn(_last_dir_index)
	_stuck_elapsed = 0.0
	_position_history.clear()

## 更新"连续选择同一方向"计数；同时检测左右抽搐（窗口内方向翻转过多）
## 抽搐时强制锁定当前方向 JITTER_LOCK_TIME 秒——即使该方向危险（避免高频抖动原地踏步）
func _update_direction_persistence(best_index: int, now: float) -> void:
	if best_index == _last_dir_index:
		_same_dir_frames += 1
		return
	_last_dir_index = best_index
	_same_dir_frames = 1
	_flip_timestamps.append(now)
	while not _flip_timestamps.is_empty() and _flip_timestamps[0] < now - JITTER_WINDOW:
		_flip_timestamps.pop_front()
	if _flip_timestamps.size() >= JITTER_FLIP_THRESHOLD:
		# 左右抽搐：强制锁定当前方向（即使危险），清空窗口避免立刻重复触发
		_jitter_lock_dir = DIRECTION_8[best_index]
		_jitter_lock_timer = JITTER_LOCK_TIME
		_flip_timestamps.clear()

## 触发强制转向：从基准方向随机旋转 1~2 格
func _trigger_forced_turn(best_index: int) -> void:
	var rotation: int = randi_range(1, 2)
	if randi_range(0, 1) == 0:
		rotation = -rotation
	_trigger_forced_turn_by_index(best_index, rotation)

## 按方向下标旋转并设置强制转向（同时清零同向计数）
func _trigger_forced_turn_by_index(best_index: int, rotation: int) -> void:
	var forced_index: int = wrapi(best_index + rotation, 0, DIRECTION_8.size())
	_forced_dir = DIRECTION_8[forced_index]
	_forced_dir_timer = FORCED_DIR_DURATION
	_same_dir_frames = 0

# =============================================================================
# 决策 3：射击方向
# =============================================================================

## 射击方向：瞄准"最近威胁"；无敌人时朝移动方向
func _decide_shoot(move_dir: Vector2) -> Vector2:
	var nearest: Enemy = _find_nearest_threat()
	if nearest != null:
		return _target.global_position.direction_to(nearest.global_position)
	return move_dir

## 在射击范围内找最近威胁（距离 ÷ 危险系数 最小 = 近且危险优先）
func _find_nearest_threat() -> Enemy:
	var best_enemy: Enemy = null
	var best_score: float = INF
	var pos: Vector2 = _target.global_position
	for node in _scan_enemies():
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or enemy.is_stealthed() or not enemy.is_inside_tree() or (enemy.has_method("is_centurion_invulnerable") and enemy.call("is_centurion_invulnerable")):
			continue
		var distance: float = pos.distance_to(enemy.global_position)
		if distance > SHOOT_RANGE or not _shoot_line_clear(pos, enemy.global_position):
			continue
		var danger: float = 1.0
		if enemy.config != null:
			danger = ENEMY_DANGER.get(enemy.config.enemy_type, 1.0)
		var score: float = distance / maxf(danger, 0.1)
		if score < best_score:
			best_score = score
			best_enemy = enemy
	return best_enemy

# =============================================================================
# 目标扫描（组优先，兜底遍历当前场景）
# =============================================================================

## 扫描敌人：enemy 组优先；组为空时兜底遍历当前场景找 Enemy 实例
func _scan_enemies() -> Array[Node]:
	var enemies: Array[Node] = get_tree().get_nodes_in_group(&"enemy")
	if enemies.is_empty():
		enemies = _collect_nodes_of_type(func(node: Node) -> bool: return node is Enemy)
	return enemies

## 扫描道具：pickup 组优先；组为空时兜底遍历当前场景找 Pickup 实例
func _scan_pickups() -> Array[Node]:
	var pickups: Array[Node] = get_tree().get_nodes_in_group(&"pickup")
	if pickups.is_empty():
		pickups = _collect_nodes_of_type(func(node: Node) -> bool: return node is Pickup)
	return pickups

## 兜底：递归遍历 current_scene 全部子节点，按谓词收集
func _collect_nodes_of_type(predicate: Callable) -> Array[Node]:
	var found: Array[Node] = []
	var scene: Node = get_tree().current_scene
	if scene == null:
		return found
	_collect_recursive(scene, predicate, found)
	return found

## 递归收集辅助
func _collect_recursive(node: Node, predicate: Callable, found: Array[Node]) -> void:
	if not node.is_inside_tree():
		return
	if predicate.call(node):
		found.append(node)
	for child in node.get_children():
		_collect_recursive(child, predicate, found)

## 子弹缓存按物理帧更新，普通托管也避开真实弹链。
var _projectile_frame: int = -1
var _projectile_nodes: Array[Node2D] = []

## 通用托管预测0.55秒内弹道与候选移动的最近交点。
func _projectile_path_score(position: Vector2, direction: Vector2) -> float:
	if _projectile_frame != Engine.get_physics_frames():
		_projectile_frame = Engine.get_physics_frames()
		_projectile_nodes.clear()
		_collect_hostile_projectiles(get_tree().current_scene)
	var move_speed: float = 96.0
	if _target is Player:
		move_speed = (_target as Player)._get_effective_move_spped()
	var score: float = 0.0
	for projectile: Node2D in _projectile_nodes:
		if not is_instance_valid(projectile) or projectile.is_queued_for_deletion():
			continue
		var heading: Vector2 = projectile.get("direction")
		var speed: float = float(projectile.get("speed"))
		var offset: Vector2 = projectile.global_position - position
		var relative_speed: Vector2 = heading * speed - direction * move_speed
		var time: float = clampf(-offset.dot(relative_speed) / maxf(relative_speed.length_squared(), 1.0), 0.0, 0.55)
		var gap: float = (offset + relative_speed * time).length()
		if gap < 17.0 and _shoot_line_clear(projectile.global_position, projectile.global_position + heading * speed * time):
			score += (1.0 - gap / 17.0) * 24.0
	return score

## 敌方弹体可嵌套在术士/Boss节点下。
func _collect_hostile_projectiles(node: Node) -> void:
	if node == null or node.is_queued_for_deletion():
		return
	if node is BossBullet or node is RangedBullet:
		_projectile_nodes.append(node as Node2D)
	for child: Node in node.get_children():
		_collect_hostile_projectiles(child)

## 远程瞄准与子弹威胁都尊重World墙体遮挡。
func _shoot_line_clear(from: Vector2, to: Vector2) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from, to, WALL_COLLISION_MASK)
	return _target.get_world_2d().direct_space_state.intersect_ray(query).is_empty()