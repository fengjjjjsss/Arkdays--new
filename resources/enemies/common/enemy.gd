extends CharacterBody2D
class_name Enemy

## =============================================================================
## Enemy - 敌人基类
## =============================================================================
## 职责：管理敌人移动（导航+沿墙切向+卡角兜底）、生命/受击/死亡、碰撞伤害、爆炸、
##       巡逻（检查点）与追击（玩家）切换、受击闪烁与道具掉落。
##
## 行为模式：
##   NavMode.CHASE_PLAYER   - NavigationServer2D 寻路追击玩家
##   NavMode.FOLLOW_POINTS  - 沿检查点列表巡逻，走完循环后切回追击
##
## 沿墙移动系统：
##   导航方向为主；前方短期有墙时用扇形射线取墙法线 → 沿墙切向投影引导，
##   move_and_slide 自带沿墙滑动完成绕行（不锁定滑行时长）。
##   真卡住顶墙（0.5s 窗口净位移 < 按移速缩放阈值 + 上一帧碰撞顶墙）时，
##   才由 _update_corner_stuck 触发短时滑行/反向/瞬移兜底。
## 窄通道（左右/上下皆墙）内不滑墙：沿通道轴向移动 + 中心纠偏。
##
## 数据流：WaveSpawner -> config/patrol
## 依赖：pickup.tscn, blink.gdshader, resources/enemies/enemy_config.gd
## =============================================================================

# ---------- 着色器参数 ----------
const BLINK_ENABLED_SHADER_PARAMETER := &"blink_enabled"
const PLAYER_GROUP_NAME := &"player"
## 精英描边/脉冲参数（blink.gdshader 新增，默认关闭）
const ELITE_OUTLINE_ENABLED_PARAMETER: StringName = &"outline_enabled"
const ELITE_PULSE_ENABLED_PARAMETER: StringName = &"pulse_enabled"
const ELITE_OUTLINE_COLOR_PARAMETER: StringName = &"outline_color"
## 精英描边颜色（暖橙，与蓄力用的 self_modulate 染色区分）
const ELITE_OUTLINE_COLOR: Color = Color(1.0, 0.55, 0.15, 1.0)

# ---------- 导航常量 ----------
## 导航点"已到达"推进阈值（px）：须小于导航点间距（16px），避免提前推进导致斜切穿角
const NAV_PATH_DESIRED_DISTANCE := 10.0
const NAV_TARGET_DESIRED_DISTANCE := 16.0

# ---------- 沿墙滑行参数（按敌人类型差异化） ----------
const SLIDE_LOCK_DURATION := {
	EnemyConfig.EnemyType.BASIC: 1.0,
	EnemyConfig.EnemyType.SHELLED: 1.8,
	EnemyConfig.EnemyType.FAST_SMALL: 1.0,
	EnemyConfig.EnemyType.BOMBER: 1.2,
}
const WALL_PROBE_DISTANCE := {
	EnemyConfig.EnemyType.BASIC: 22.0,
	EnemyConfig.EnemyType.SHELLED: 28.0,
	EnemyConfig.EnemyType.FAST_SMALL: 20.0,
	EnemyConfig.EnemyType.BOMBER: 24.0,
}
const SLIDE_EXTRA_DISTANCE := {
	EnemyConfig.EnemyType.BASIC: 0.15,
	EnemyConfig.EnemyType.SHELLED: 0.25,
	EnemyConfig.EnemyType.FAST_SMALL: 0.15,
	EnemyConfig.EnemyType.BOMBER: 0.2,
}

# ---------- 导航性能常量 ----------
const NAV_REPATH_INTERVAL := 0.3
const NAV_REPATH_TARGET_THRESHOLD := 16.0
## 偏离路径重寻路阈值（px）：到当前导航路径的垂直距离超过该值 → 强制重算路径
const OFF_PATH_DISTANCE := 24.0
const WALL_COLLISION_MASK := 1

# ---------- 窄通道与动态探测常量 ----------
## 窄通道判定探测距离（px）：左右/上下两侧墙都在该距离内 → 窄通道
const NARROW_PASSAGE_PROBE := 12.0
## 窄通道中心纠偏增益（每偏离中心 1px 施加的纠偏分量）
const NARROW_CENTER_GAIN := 0.06
## 窄通道中心纠偏分量上限（叠加到方向向量上的垂直分量上限）
const NARROW_CENTER_MAX := 0.35
## 滑行方向与通道轴向"同向"判定的点积阈值
const CORRIDOR_AXIS_DOT := 0.7
## 墙距探测"无墙"返回值（px）
const NO_WALL_DISTANCE := 1000.0
## 网格尺寸（px，一格瓦片 = 16px）：导航路径点格心对齐用
const GRID_SIZE := 16.0

# ---------- 节点引用 ----------
@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var touch_damage_area: Area2D = $ToachDamageArea
@onready var explosion_area: Area2D = get_node_or_null("ExplosionArea")

# ---------- 导出变量 ----------
@export var config: EnemyConfig

# ---------- 运行时状态 ----------
var current_hp: float = 1.0
## 生效后的最大生命（精英倍率已折算；Boss 血条与阶段比例用它，不再用 config.max_hp）
var max_hp: int = 1
## 是否精英（_apply_config 从 config 同步）
var is_elite: bool = false
## 生效伤害倍率（精英 1.5 / 普通 1.0；碰撞与爆炸伤害共用）
var damage_multiplier: float = 1.0
## 外部减速倍率（1.0 = 不受影响；由 SlowField 续期，自身按计时衰减回 1.0）
var external_slow_multiplier: float = 1.0
var damage_receipt_serial: int = 0 ## 实际受理伤害的累计回执：无敌/演出/死亡拒绝不递增（C050"实际命中"判定）。
## 外部减速剩余时间（秒）
var _slow_time_left: float = 0.0
## 精英外层暖色残影（非精英恒为 null，仅用于帧同步）
var _elite_outline: AnimatedSprite2D = null
var is_air: bool = false ## Flying units ignore ground melee without an anti-air buff.
var on_platform: bool = false ## Occupied high ground blocks ordinary melee.
var _knockback_velocity: Vector2 = Vector2.ZERO ## Physical displacement from allied explosives.
var _collectible_birth_id: String = "" ## 房间、波次与出生序号组成的可重放奖励身份。
var _collectible_kill_reward_settled: bool = false ## 精英实际死亡时结算一次，退场或掉落回调不发源石锭。
var _collectible_elite_death_settled: bool = false ## C022 只在真实精英死亡时触发一次。
var _collectible_hits: Dictionary = {} ## C024 本敌人：队伍角色 -> 命中窗口剩余秒数；死亡清空。
var _collectible_mark: Dictionary = {} ## C025 主控标记 {role, left}；标记者自身不吃加成。
var _collectible_resonance_left: float = 0.0 ## C024 本敌人冷却剩余秒数。
var is_dead: bool = false
## Boss 当前阶段下标（非 Boss 敌人恒为 0）
var _boss_phase: int = 0
## Boss 阶段速度倍率（乘在 config.move_speed 上）
var _boss_speed_multiplier: float = 1.0
var centurion_inspiration_left: float = 0.0 ## Refreshable, non-stacking enemy inspiration.
var _centurion_multiplier: float = 1.0 ## Movement and attack rate only; never damage.
## 卡角检测：位置基本不变累计秒数
var _corner_stuck_time: float = 0.0
## 卡角检测窗口起点位置（0.5s 窗口内净位移 < 按移速缩放阈值才算卡住）
var _corner_stuck_sample_pos: Vector2 = Vector2.ZERO
## 死亡兜底释放时间（秒）：动画/信号任何一环失灵时的最后保险
const DEATH_RELEASE_FALLBACK := 1.6

## 卡角判定阈值（秒）：卡在墙角超过该时长触发沿墙滑行
const CORNER_STUCK_THRESHOLD := 0.5
## 卡角判定"没动"判据：正常 0.5s 应走 speed×0.5px，低于其 60% 视为没动（按移速缩放）
const CORNER_STUCK_TRAVEL_RATIO := 0.6
## 卡角判定净位移下限（px）：防超慢速敌人阈值过低（如 15px/s × 0.5s × 0.6 = 4.5px）
const CORNER_STUCK_MIN_TRAVEL := 4.0
## 沿墙滑行距离下限（px，0.5 身位，1 身位 = 16px 一格）
const CORNER_SLIDE_MIN := 8.0
## 沿墙滑行距离上限（px，1 身位）
const CORNER_SLIDE_MAX := 16.0
## 卡角反向滑行状态（0 = 未触发；1 = 已沿墙滑；2 = 已反向滑，再卡则三级处理）
var _corner_escape_stage: int = 0
## 是否允许瞬移脱困（仅 Boss 开启；普通敌人靠沿墙滑脱困，不瞬移）
var can_teleport_escape: bool = false
## 导航地图覆盖（SHELLED 大体型用宽路专用导航图，避开 1 格窄路；无效 RID = 用世界默认导航）
var nav_map_override: RID = RID()
var is_exploding: bool = false
var hit_blink_time_left: float = 0.0
var status: ActorStatus = ActorStatus.new() ## 破防/晕眩/隐匿/虚弱（docs/reward_pool_design.md 附录 A5）

# ---------- 导航状态 ----------
const GROUND_ROUTES: Script = preload("res://scene/world/ground_route_grid.gd")
const OPERATOR_FIELDS: Script = preload("res://scene/chapter5/operator_field_effects.gd") ## 支援兵受敌方领域减速/易伤。
var _ground_routes: RefCounted = null ## Shared body-safe grid for first-floor bugs and chapter-three infantry.
var nav_path: PackedVector2Array = PackedVector2Array()
var nav_path_index: int = 0
var slide_direction: Vector2 = Vector2.ZERO
var slide_lock_timer: float = 0.0
var nav_repath_timer: float = 0.0
var _combat_target: Player = null ## 移动与瞄准共用同一锁定队员
var _target_switch_left: float = 0.0 ## 普通怪5秒、Boss4秒换人冷却
var _lure_target: Node2D = null ## 诱饵（W 的小丑盒子）：吸引期间优先走向它
var _lure_left: float = 0.0 ## 吸引剩余时间
var _target_action_left: float = 0.0 ## 瞬移或短攻击动画期间禁止换人
var last_damage_source: WeakRef = null ## 最后有效伤害来源，包含爆炸连锁归因
var last_damage_kind: StringName = &"direct" ## 最后有效伤害类型
var _threat_events: Array[Dictionary] = [] ## 最近2秒实际扣血按来源记录
const THREAT_WINDOW: float = 2.0 ## 已造成伤害与预测未来伤害的共同窗口
var nav_target_position: Vector2 = Vector2.ZERO
var nav_last_target_position: Vector2 = Vector2.ZERO

# ---------- 巡逻状态 ----------
enum NavMode { CHASE_PLAYER, FOLLOW_POINTS }
var nav_mode: NavMode = NavMode.CHASE_PLAYER
var patrol_points: Array[Vector2] = []
var patrol_index: int = 0
var patrol_loops: int = 0
var _patrol_lap: int = 0
var follow_after_patrol: bool = true
var _hold_patrol_position: bool = false
var _patrol_best_distance: float = INF ## 到当前检查点的最近距离（判断是否还在拉近）。
var _patrol_stall: float = 0.0 ## 靠近检查点后没有再拉近的累计秒数。
const PATROL_STALL_RADIUS: float = 40.0 ## 在此范围内停滞即视为到达（约 2.5 格）。
const PATROL_STALL_SECONDS: float = 1.0 ## 停滞多久视为到达。


# =============================================================================
# 生命周期
# =============================================================================

func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING  # 俯视角：FLOATING 关闭"地板"语义，贴墙不粘滞
	add_to_group(&"enemy")  # 加入 enemy 组，供 AI 扫描/未来系统使用
	_apply_config()
	_assign_collectible_birth_id()
	# Boss 的晕眩时长按 ActorStatus.BOSS_STUN_SCALE 衰减（震荡III 不再锁死 Boss）
	status.is_boss = config != null and config.enemy_type == EnemyConfig.EnemyType.BOSS
	if not is_air:
		collision_mask |= 16
	touch_damage_area.area_entered.connect(_on_touch_area_entered)
	touch_damage_area.body_entered.connect(_on_touch_body_entered)
	animated_sprite.animation_finished.connect(_on_animation_finished)


func _physics_process(delta: float) -> void:
	_advance_effect_status(delta)
	if is_dead:
		return
	_update_centurion_inspiration(delta)
	_update_targeting(delta)
	_update_external_slow(delta)
	status.update(delta)
	# 晕眩：无法行动（不移动、不攻击），但仍可被命中；状态计时照常推进
	if status.is_stunned():
		_update_hit_blink(delta)
		_sync_elite_outline()
		_knockback_velocity = _knockback_velocity.move_toward(Vector2.ZERO, 720.0 * delta)
		velocity = _knockback_velocity
		move_and_slide()
		return
	_update_corner_stuck(delta)
	_update_hit_blink(delta)
	_sync_elite_outline()
	var target_pos: Vector2 = _get_nav_target_position()
	var move_dir: Vector2 = _compute_move_direction(delta, target_pos)
	_knockback_velocity = _knockback_velocity.move_toward(Vector2.ZERO, 720.0 * delta)
	velocity = move_dir * _get_speed() + _knockback_velocity
	move_and_slide()
	_repath_if_needed(delta, target_pos)
	_advance_patrol_if_reached()


## 卡角兜底（三级脱困）：位置几乎不动持续 0.5s →
##   1. 沿墙方向滑行 0.5~1 身位
##   2. 仍卡 → 反向沿墙滑更远（1.5 身位）
##   3. 仍卡 → Boss 瞬移到导航路径前方；普通敌人加大沿墙滑（2 身位）继续蹭
## 普通敌人绝不瞬移（出戏），靠反复换向滑行逐步蹭出拐角
func _update_corner_stuck(delta: float) -> void:
	if _uses_chapter3_ground_routes():
		_corner_stuck_time = 0.0
		slide_lock_timer = 0.0
		return
	# 窗口净位移判定：0.5s 窗口内净位移 < 按移速缩放的下限 → 疑似卡住。
	# （逐帧位移判定对慢速敌人（0.25~0.83px/帧）永远 < 阈值，
	#   正常移动也会被误判卡住 → 反复滑行抖动 = 用户投诉的"原地抽搐"）
	if _corner_stuck_time <= 0.0:
		_corner_stuck_sample_pos = global_position
	_corner_stuck_time += delta
	# 正常移动 0.5s 应走 speed×0.5px，低于其 60%（且不小于 4px）视为"没动"
	var min_travel: float = maxf(CORNER_STUCK_MIN_TRAVEL, _nominal_speed() * CORNER_STUCK_THRESHOLD * CORNER_STUCK_TRAVEL_RATIO)
	if global_position.distance_to(_corner_stuck_sample_pos) >= min_travel:
		_corner_stuck_time = 0.0
		_corner_escape_stage = 0
		return
	if _corner_stuck_time < CORNER_STUCK_THRESHOLD:
		return
	# 真卡住才兜底：确认上一帧确实顶墙（move_and_slide 的碰撞状态）。
	# 没顶墙（如被敌群挤住/平地卡顿）不触发沿墙兜底，避免空旷处误触发
	if not (is_on_wall() or is_on_floor() or is_on_ceiling()):
		_corner_stuck_time = 0.0
		return
	_corner_stuck_time = 0.0
	match _corner_escape_stage:
		0:
			# 一级：沿墙方向滑行 0.5~1 身位
			slide_direction = _pick_wall_slide_dir()
			slide_lock_timer = randf_range(CORNER_SLIDE_MIN, CORNER_SLIDE_MAX) / maxf(_get_speed(), 1.0)
			_corner_escape_stage = 1
		1:
			# 二级：反向沿墙滑更远（1.5 身位）
			slide_direction = -_pick_wall_slide_dir()
			slide_lock_timer = (CORNER_SLIDE_MAX * 1.5) / maxf(_get_speed(), 1.0)
			_corner_escape_stage = 2
		_:
			# 三级：Boss 瞬移脱困；普通敌人加大沿墙滑（2 身位）继续蹭
			if can_teleport_escape:
				_teleport_escape()
			else:
				slide_direction = _pick_wall_slide_dir()
				slide_lock_timer = (CORNER_SLIDE_MAX * 2.0) / maxf(_get_speed(), 1.0)
			_corner_escape_stage = 0
	nav_repath_timer = 0.0


## 瞬移脱困：沿导航路径前进到下一个路径点（格中心对齐，防嵌墙）
func _teleport_escape() -> void:
	var target_pos: Vector2 = _get_nav_target_position()
	var map_rid: RID = _get_nav_map()
	var path: PackedVector2Array = NavigationServer2D.map_get_path(map_rid, global_position, target_pos, true)
	var escape_to: Vector2 = global_position
	if path.size() >= 3:
		escape_to = path[2]
	elif path.size() == 2:
		escape_to = path[1]
	elif path.size() == 1:
		escape_to = path[0]
	# 对齐格中心（导航点在地板格内，防嵌墙）
	var cell: Vector2i = Vector2i(floori(escape_to.x / 16.0), floori(escape_to.y / 16.0))
	escape_to = Vector2(cell.x * 16 + 8, cell.y * 16 + 8)
	global_position = escape_to
	print("[Enemy] 卡角瞬移脱困 -> (%d, %d)" % [cell.x, cell.y])


## 选沿墙滑行方向：优先沿用当前墙方向；否则取目标方向的垂直切线（选不撞墙的一侧）；死角反向兜底
func _pick_wall_slide_dir() -> Vector2:
	# 窄通道：垂直于通道的方向必撞墙，改沿通道轴向（前进/后退）滑行
	if _is_narrow_passage():
		var nav_dir: Vector2 = _current_nav_dir()
		var forward: Vector2 = nav_dir
		if forward == Vector2.ZERO:
			forward = Vector2.RIGHT
		if not _test_wall_ahead(forward):
			return forward
		var backward: Vector2 = -forward
		if not _test_wall_ahead(backward):
			return backward
		return forward
	if slide_direction != Vector2.ZERO and not _test_wall_ahead(slide_direction):
		return slide_direction
	var to_target: Vector2 = Vector2.RIGHT
	if not patrol_points.is_empty() and patrol_index < patrol_points.size():
		to_target = global_position.direction_to(patrol_points[patrol_index])
	var tangent: Vector2 = to_target.orthogonal()
	if not _test_wall_ahead(tangent):
		return tangent
	var tangent2: Vector2 = -tangent
	if not _test_wall_ahead(tangent2):
		return tangent2
	# 死角（四面都撞墙）：反向退让兜底
	return -to_target


# =============================================================================
# 初始化
# =============================================================================

func _apply_config() -> void:
	if config == null:
		push_warning("Enemy config is missing")
		return
	is_elite = config.is_elite
	damage_multiplier = config.elite_damage_multiplier if is_elite else 1.0
	var hp_scale: float = config.elite_hp_multiplier if is_elite else 1.0
	max_hp = maxi(1, roundi(float(_room_base_hp()) * hp_scale))
	if _collectible_elite_scaling_applies():
		max_hp = maxi(1, roundi(float(max_hp) * CollectibleCatalog.elite_health_multiplier()))
	if not is_elite and config.enemy_type != EnemyConfig.EnemyType.BOSS and config.scales_with_room_multiplier:
		max_hp = maxi(1, ceili(float(max_hp) * _get_room_health_multiplier()))
	if config.enemy_type == EnemyConfig.EnemyType.BOSS:
		var ancestor: Node = get_parent()
		while ancestor != null:
			if ancestor.has_meta(&"boss_hp_multiplier"):
				max_hp = maxi(1, ceili(float(max_hp) * maxf(1.0, float(ancestor.get_meta(&"boss_hp_multiplier")))))
				break
			ancestor = ancestor.get_parent()
	## 固定环境生命在全部倍率之后只加一次，不改共享资源。
	max_hp += roundi(_room_enemy_stat_bonus(&"enemy_hp_bonus"))
	current_hp = max_hp
	if config.enemy_frames != null:
		animated_sprite.sprite_frames = config.enemy_frames.duplicate()
	if animated_sprite.sprite_frames != null and animated_sprite.sprite_frames.has_animation(config.move_animation_name):
		animated_sprite.play(config.move_animation_name)
	_sync_collision_radius(config.collision_radius)
	_apply_elite_visual()
	_apply_sprite_density()


## 最近祖先房间提供固定敌方环境加值；我方援军不参与，缺失标记即零。
func _room_enemy_stat_bonus(key: StringName) -> float:
	var faction: Variant = get("team")
	if faction != null and str(faction) != "enemy":
		return 0.0
	var ancestor: Node = get_parent()
	while ancestor != null:
		if ancestor.has_meta(key):
			return maxf(0.0, float(ancestor.get_meta(key)))
		ancestor = ancestor.get_parent()
	return 0.0


## C032 只放大敌方普通精英：排除Boss、Boss演员与临时支援；出生时 _apply_config 只执行一次。
func _collectible_elite_scaling_applies() -> bool:
	if not is_elite or config == null or config.enemy_type == EnemyConfig.EnemyType.BOSS or has_method("receive_boss_damage"):
		return false
	var faction: Variant = get("team")
	return faction == null or str(faction) == "enemy"


## 所属房间按配置文件名登记的基础生命替换值；未登记时沿用共享配置。
func _room_base_hp() -> int:
	var key: String = config.resource_path.get_file().get_basename()
	var ancestor: Node = get_parent()
	while ancestor != null:
		if ancestor.has_meta(&"enemy_base_hp_overrides"):
			var overrides: Dictionary = ancestor.get_meta(&"enemy_base_hp_overrides") as Dictionary
			if overrides.has(key):
				return maxi(1, int(overrides[key]))
			return config.max_hp
		ancestor = ancestor.get_parent()
	return config.max_hp


## 只读取本敌人所属战斗房，不修改共享配置或第一层；补给怪明确豁免。
func _get_room_health_multiplier() -> float:
	if bool(get_meta(&"room_health_exempt", false)):
		return 1.0
	var ancestor: Node = get_parent()
	while ancestor != null:
		if ancestor.has_meta(&"ordinary_enemy_hp_multiplier"):
			return maxf(1.0, float(ancestor.get_meta(&"ordinary_enemy_hp_multiplier")))
		ancestor = ancestor.get_parent()
	return 1.0


## 精英视觉差异化：暖色染色 + 轻微放大 + 背后暖色残影；普通敌人第一行就返回（零开销）。
## 染色写 modulate，蓄力预警用的 self_modulate 与之相乘，精英蓄力时不会被洗白。
func _apply_elite_visual() -> void:
	if not is_elite:
		return
	animated_sprite.modulate = config.elite_tint
	animated_sprite.scale = Vector2.ONE * config.elite_scale
	_elite_outline = AnimatedSprite2D.new()
	_elite_outline.name = "EliteOutline"
	_elite_outline.sprite_frames = animated_sprite.sprite_frames
	_elite_outline.self_modulate = Color(config.elite_tint.r, config.elite_tint.g * 0.5, 0.12, 0.55)
	_elite_outline.scale = animated_sprite.scale * 1.16
	_elite_outline.z_index = -1
	add_child(_elite_outline)
	move_child(_elite_outline, 0)
	_elite_outline.play(animated_sprite.animation)
	_apply_elite_outline_shader()


## 精英本体开启 blink.gdshader 的描边脉冲（uniform 默认关闭，普通敌人零改动）
func _apply_elite_outline_shader() -> void:
	var material: ShaderMaterial = animated_sprite.material as ShaderMaterial
	if material == null:
		return
	material.set_shader_parameter(ELITE_OUTLINE_ENABLED_PARAMETER, true)
	material.set_shader_parameter(ELITE_PULSE_ENABLED_PARAMETER, true)
	material.set_shader_parameter(ELITE_OUTLINE_COLOR_PARAMETER, ELITE_OUTLINE_COLOR)


## 残影跟随本体动画帧与朝向（仅精英；_elite_outline 为 null 时零成本）
func _sync_elite_outline() -> void:
	if _elite_outline == null or not is_instance_valid(_elite_outline):
		return
	if _elite_outline.animation != animated_sprite.animation:
		_elite_outline.play(animated_sprite.animation)
	_elite_outline.frame = animated_sprite.frame
	_elite_outline.flip_h = animated_sprite.flip_h


## Keep a fitted visual hurt volume independent from the small navigation footprint.
func configure_damage_volume(size: Vector2, center: Vector2) -> void:
	set_meta(&"damage_volume_center", center)
	var shape_node: CollisionShape2D = touch_damage_area.get_node("CollisionShape2D") as CollisionShape2D
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = size
	shape_node.shape = rectangle
	_sync_damage_volume()

## Sprite mirroring also mirrors an asymmetric vehicle body, without moving its feet.
func _sync_damage_volume() -> void:
	if not has_meta(&"damage_volume_center"):
		return
	var center: Vector2 = get_meta(&"damage_volume_center") as Vector2
	center.x *= -1.0 if animated_sprite.flip_h else 1.0
	touch_damage_area.position = center

## Sweep a projectile disk against the fitted damage rectangle; INF denotes no hit.
func damage_segment_fraction(origin: Vector2, destination: Vector2, radius: float) -> float:
	_sync_damage_volume()
	var shape_node: CollisionShape2D = touch_damage_area.get_node("CollisionShape2D") as CollisionShape2D
	if shape_node.disabled or not shape_node.shape is RectangleShape2D:
		return INF
	var rectangle: RectangleShape2D = shape_node.shape as RectangleShape2D
	var local_origin: Vector2 = shape_node.to_local(origin)
	var local_end: Vector2 = shape_node.to_local(destination)
	var segment: Vector2 = local_end - local_origin
	var pad: Vector2 = Vector2(radius / absf(shape_node.global_scale.x), radius / absf(shape_node.global_scale.y))
	var half: Vector2 = rectangle.size * 0.5 + pad
	var enter: float = 0.0
	var leave: float = 1.0
	for axis: int in range(2):
		if absf(segment[axis]) < 0.00001:
			if absf(local_origin[axis]) > half[axis]:
				return INF
			continue
		var first: float = (-half[axis] - local_origin[axis]) / segment[axis]
		var last: float = (half[axis] - local_origin[axis]) / segment[axis]
		if first > last:
			var swap: float = first
			first = last
			last = swap
		enter = maxf(enter, first)
		leave = minf(leave, last)
		if enter > leave:
			return INF
	return enter if enter >= 0.0 and enter <= 1.0 else INF

## Synchronize the original physical feet shape and ordinary circular hurt area.
func _sync_collision_radius(radius: float) -> void:
	var body_shape: CircleShape2D = $CollisionShape2D.shape as CircleShape2D
	if body_shape != null:
		body_shape.radius = radius
	var touch_shape: Node = touch_damage_area.get_node_or_null("CollisionShape2D")
	if touch_shape != null:
		var circle: CircleShape2D = touch_shape.shape as CircleShape2D
		if circle != null:
			circle.radius = radius
	if config.explode_on_death and config.explode_radius > 0.0 and explosion_area != null:
		var exp_shape: Node = explosion_area.get_node_or_null("CollisionShape2D")
		if exp_shape != null:
			var exp_circle: CircleShape2D = exp_shape.shape as CircleShape2D
			if exp_circle != null:
				exp_circle.radius = config.explode_radius


# =============================================================================
# 导航核心
# =============================================================================

func _get_nav_target_position() -> Vector2:
	## 诱饵（W 的诱饵效果）：被吸引的敌人优先走向盒子，而不是追队员
	if _lure_active():
		return _lure_target.global_position
	match nav_mode:
		NavMode.CHASE_PLAYER:
			var player: Player = _find_player()
			if player != null:
				return player.global_position
		NavMode.FOLLOW_POINTS:
			if _hold_patrol_position and not patrol_points.is_empty():
				return patrol_points[patrol_points.size() - 1]
			if patrol_index < patrol_points.size():
				return patrol_points[patrol_index]
	return global_position


func _compute_move_direction(delta: float, target_pos: Vector2) -> Vector2:
	if _uses_chapter3_ground_routes():
		return _follow_ground_route(delta, target_pos)
	# 窄通道检测（每帧一次，各分支复用）：左右都是墙 或 上下都是墙
	var in_narrow: bool = _is_narrow_passage()
	# 卡角兜底设置的滑行锁：仅"真卡住顶墙"时由 _update_corner_stuck 触发（自定义滑墙只在真需要时）
	if slide_lock_timer > 0.0:
		slide_lock_timer -= delta
		if in_narrow and not _slide_is_along_corridor():
			# 窄通道里垂直于通道的滑墙会两头撞墙：取消滑墙
			slide_lock_timer = 0.0
		elif _test_wall_ahead(slide_direction):
			# 滑向也撞墙：尝试另一侧垂直方向，避免卡墙角
			var norm: Vector2 = slide_direction.normalized()
			var alt: Vector2 = Vector2(norm.y, -norm.x)
			if _test_wall_ahead(alt):
				alt = -alt
			if not _test_wall_ahead(alt):
				slide_direction = alt
			return slide_direction
		else:
			# 滑向通畅：走完剩余时长（脱困滑行需要持续才有效）
			return slide_direction
	# 导航方向为主；前方短期有墙则沿墙切向（move_and_slide 自带沿墙滑动，不再锁定滑行时长）
	if nav_path.size() > 0 and nav_path_index < nav_path.size():
		var direction: Vector2 = _follow_nav_path(global_position)
		if direction != Vector2.ZERO:
			if in_narrow:
				# 窄通道不滑墙：沿通道轴向走 + 中心纠偏（导航点就是通道中心线）
				return _narrow_passage_direction(direction)
			# 动态探测距离：不超过导航下一点，避免把转弯处的墙误判为前方有墙
			var wall_normal: Vector2 = _wall_normal_ahead(direction, _nav_follow_probe())
			if wall_normal != Vector2.ZERO:
				return _wall_tangent_direction(direction, wall_normal)
			# 顶墙切向投影：已贴墙且期望方向朝墙（导航斜段贴墙）→ 沿墙滑，防原地顶死
			return _press_slide_direction(direction)
	var raw_dir: Vector2 = global_position.direction_to(target_pos)
	if in_narrow:
		return _narrow_passage_direction(raw_dir)
	# 动态探测距离：按"碰撞半径 + 速度×0.2 + 8px"计算，覆盖身体宽度与刹车余量
	var wall_normal_raw: Vector2 = _wall_normal_ahead(raw_dir, _raw_chase_probe())
	if wall_normal_raw != Vector2.ZERO:
		return _wall_tangent_direction(raw_dir, wall_normal_raw)
	return _press_slide_direction(raw_dir)


func _follow_nav_path(pos: Vector2) -> Vector2:
	if nav_path_index >= nav_path.size():
		return Vector2.ZERO
	var target_point: Vector2 = nav_path[nav_path_index]
	var distance: float = pos.distance_to(target_point)
	if distance < NAV_PATH_DESIRED_DISTANCE:
		nav_path_index += 1
		if nav_path_index < nav_path.size():
			target_point = nav_path[nav_path_index]
		else:
			return Vector2.ZERO
	return pos.direction_to(target_point)


func _test_wall_ahead(direction: Vector2, probe_dist: float = -1.0, use_fan: bool = true) -> bool:
	# probe_dist < 0 = 用动态基准（碰撞半径 + 速度×0.2 + 8px）；>= 0 = 调用方传入
	# use_fan = 扇形三射线（中心 + 两侧 ±半径，近似圆扫掠覆盖身体宽度）；窄通道检测用单射线更省
	var probe: float = _base_wall_probe() if probe_dist < 0.0 else probe_dist
	return _wall_normal_ahead(direction, probe, use_fan) != Vector2.ZERO


## 前方墙探测（扇形三射线）：返回最近命中墙的法线；无墙返回 ZERO
## 半径偏移的两条侧射线近似圆扫掠，避免"中心线畅通但身体擦墙"的漏判
func _wall_normal_ahead(direction: Vector2, probe: float, use_fan: bool = true) -> Vector2:
	if direction == Vector2.ZERO or probe <= 0.0:
		return Vector2.ZERO
	var space_state: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	if space_state == null:
		return Vector2.ZERO
	var norm: Vector2 = direction.normalized()
	var perp: Vector2 = norm.orthogonal()
	var radius: float = _collision_radius()
	var offsets: Array[Vector2] = [Vector2.ZERO]
	if use_fan:
		offsets.append(perp * radius)
		offsets.append(-perp * radius)
	var best_normal: Vector2 = Vector2.ZERO
	var best_dist: float = INF
	for offset in offsets:
		var from_pos: Vector2 = global_position + offset
		var to_pos: Vector2 = from_pos + norm * probe
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from_pos, to_pos, WALL_COLLISION_MASK | 16)
		query.collide_with_bodies = true
		query.collide_with_areas = false
		var result: Dictionary = space_state.intersect_ray(query)
		if result.is_empty():
			continue
		var hit_position: Vector2 = result.get("position", to_pos)
		var hit_dist: float = from_pos.distance_to(hit_position)
		if hit_dist < best_dist:
			best_dist = hit_dist
			best_normal = result.get("normal", Vector2.ZERO)
	return best_normal


## 当前碰撞半径（px）
func _collision_radius() -> float:
	if config != null:
		return config.collision_radius
	return 8.0


## 动态墙探测距离（px）：碰撞半径 + 速度×0.2 + 8px（随体型与移速自适应，避免固定值误判）
func _base_wall_probe() -> float:
	return _collision_radius() + _get_speed() * 0.2 + 8.0


## 导航跟随动态探测距离：不超过导航下一点距离 × 0.8
## （导航点间距 16px，固定 22px 探测会把转弯处的墙误判为"前方有墙"）
func _nav_follow_probe() -> float:
	var base: float = _base_wall_probe()
	if nav_path_index < nav_path.size():
		var dist: float = global_position.distance_to(nav_path[nav_path_index])
		return minf(base, dist * 0.8)
	return base


## 直线追击动态探测距离：直接用动态基准（碰撞半径 + 速度×0.2 + 8px，已含速度缩放）
func _raw_chase_probe() -> float:
	return _base_wall_probe()


## 窄通道探测距离：基础 12px，大体型按碰撞半径加大（半径+2px）
func _narrow_probe() -> float:
	var radius: float = 8.0
	if config != null:
		radius = config.collision_radius
	return maxf(NARROW_PASSAGE_PROBE, radius + 2.0)


## 窄通道判定：左右都是墙 或 上下都是墙（1 格通道内必然命中）
## 用单射线（use_fan=false）：窄通道检测只需中心线，省一半射线开销
func _is_narrow_passage() -> bool:
	var probe: float = _narrow_probe()
	if _test_wall_ahead(Vector2.LEFT, probe, false) and _test_wall_ahead(Vector2.RIGHT, probe, false):
		return true
	if _test_wall_ahead(Vector2.UP, probe, false) and _test_wall_ahead(Vector2.DOWN, probe, false):
		return true
	return false


## 窄通道轴向：左右有墙 → 通道沿上下（返回 UP）；上下有墙 → 通道沿左右（返回 RIGHT）
func _corridor_axis_dir() -> Vector2:
	var probe: float = _narrow_probe()
	if _test_wall_ahead(Vector2.LEFT, probe, false) and _test_wall_ahead(Vector2.RIGHT, probe, false):
		return Vector2.UP
	if _test_wall_ahead(Vector2.UP, probe, false) and _test_wall_ahead(Vector2.DOWN, probe, false):
		return Vector2.RIGHT
	return Vector2.ZERO


## 沿 dir 方向的墙距（px）；无墙返回 NO_WALL_DISTANCE（视为远离）
func _wall_distance(dir: Vector2) -> float:
	var space_state: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	if space_state == null:
		return NO_WALL_DISTANCE
	var from_pos: Vector2 = global_position
	var to_pos: Vector2 = from_pos + dir * _narrow_probe()
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from_pos, to_pos, WALL_COLLISION_MASK | 16)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var result: Dictionary = space_state.intersect_ray(query)
	if result.is_empty():
		return NO_WALL_DISTANCE
	var hit_position: Vector2 = result.get("position", to_pos)
	return global_position.distance_to(hit_position)


## 窄通道移动方向：只沿通道轴向移动（不斜切，防刮转角墙）+ 轻微中心纠偏
## 纠偏 = 离哪边墙近就往反方向推一点，防贴墙蹭行
func _narrow_passage_direction(base_dir: Vector2) -> Vector2:
	# 无移动意图（导航路径耗尽 / 目标即自身）→ 原地停，不要沿通道空走
	if base_dir == Vector2.ZERO:
		return Vector2.ZERO
	var axis: Vector2 = _corridor_axis_dir()
	if axis == Vector2.ZERO:
		return base_dir
	# 轴向分量决定前进方向（导航点沿通道中心线，轴向分量必为主方向）
	var along: float = base_dir.dot(axis)
	var along_dir: Vector2 = axis if along >= 0.0 else -axis
	var perp: Vector2 = axis.orthogonal()
	var left_dist: float = _wall_distance(perp)
	var right_dist: float = _wall_distance(-perp)
	var offset: float = clampf((left_dist - right_dist) * NARROW_CENTER_GAIN, -NARROW_CENTER_MAX, NARROW_CENTER_MAX)
	return (along_dir + perp * offset).normalized()


## 当前滑行方向是否沿窄通道轴向（轴向滑行不撞墙，可用来挤过敌群）
func _slide_is_along_corridor() -> bool:
	var axis: Vector2 = _corridor_axis_dir()
	if axis == Vector2.ZERO:
		return false
	return absf(slide_direction.normalized().dot(axis)) >= CORRIDOR_AXIS_DOT


## 当前导航目标方向：导航路径点优先，其次巡逻点；均无则向右
func _current_nav_dir() -> Vector2:
	if nav_path_index < nav_path.size():
		return global_position.direction_to(nav_path[nav_path_index])
	if not patrol_points.is_empty() and patrol_index < patrol_points.size():
		return global_position.direction_to(patrol_points[patrol_index])
	return Vector2.RIGHT


## 沿墙切向：把期望方向投影到墙面切线（去掉垂直撞墙分量），配合 move_and_slide 自动沿墙滑动
## （替代旧"锁定垂直滑行"方案：不锁定时长、不制造卡点；两侧皆墙时投影自然退化为沿通道方向）
func _wall_tangent_direction(desired: Vector2, wall_normal: Vector2) -> Vector2:
	var normal: Vector2 = wall_normal.normalized()
	var tangent: Vector2 = desired - desired.dot(normal) * normal
	if tangent.length_squared() < 0.001:
		# 期望方向几乎与墙法线平行（正面撞墙）：退回两侧切线中与当前速度同向者
		tangent = normal.orthogonal()
		if velocity.dot(tangent) < 0.0:
			tangent = -tangent
	return tangent.normalized()


## 顶墙切向投影：上一帧贴墙（move_and_slide 碰撞）且期望方向有朝墙分量时，投影到墙切线。
## 防"导航斜段贴墙"顶死——即使路径斜穿贴墙，也沿墙滑动而非被墙抵消原地不动
func _press_slide_direction(desired: Vector2) -> Vector2:
	if not is_on_wall():
		return desired
	var wall_normal: Vector2 = get_wall_normal()
	if wall_normal == Vector2.ZERO:
		return desired
	if desired.dot(wall_normal) <= 0.0:
		return desired
	return _wall_tangent_direction(desired, wall_normal)


## 导航路径格心对齐：中间点吸附到 16px 格中心，首尾点保留原值。
## 吸附点若落在墙内（罕见）则保留原始边界点，靠切向投影滑过；相邻同格点去重
func _grid_snap_path(path: PackedVector2Array) -> PackedVector2Array:
	if path.size() <= 2:
		# 直连（无中间点）可能是 agent_radius=0 允许的"擦墙斜线"（2 格宽多边形合并后
		# 斜线可穿过墙角）→ 跨格对角线（起点终点不同行不同列）在网格地图几乎必穿墙角，
		# 强制插入格心 L 形绕行点（不依赖稀疏采样——斜线穿墙段可能落在采样点之间漏检）
		var p0: Vector2 = path[0]
		var p1: Vector2 = path[path.size() - 1]
		var dx: float = absf(p1.x - p0.x)
		var dy: float = absf(p1.y - p0.y)
		var force_l: bool = dx > GRID_SIZE * 0.5 and dy > GRID_SIZE * 0.5
		if not force_l and not _point_in_wall(p0.lerp(p1, 0.5)):
			return path
		# 两个 L 形候选（先横后竖 / 先竖后横），选不穿墙的；都穿墙则原样返回（导航兜底）
		var candidates: Array[Vector2] = [Vector2(p1.x, p0.y), Vector2(p0.x, p1.y)]
		for via in candidates:
			var via_ok: bool = not _point_in_wall(via)
			if via_ok:
				via_ok = not _segment_hits_wall(p0, via) and not _segment_hits_wall(via, p1)
			if via_ok:
				return PackedVector2Array([p0, via, p1])
		return path
	var snapped: PackedVector2Array = PackedVector2Array()
	snapped.append(path[0])
	for i in range(1, path.size() - 1):
		var p: Vector2 = path[i]
		var center: Vector2 = Vector2(
			floori(p.x / GRID_SIZE) * GRID_SIZE + GRID_SIZE * 0.5,
			floori(p.y / GRID_SIZE) * GRID_SIZE + GRID_SIZE * 0.5)
		if _point_in_wall(center):
			center = p
		var last: Vector2 = snapped[snapped.size() - 1]
		if center.distance_to(last) < GRID_SIZE * 0.25:
			continue
		snapped.append(center)
	snapped.append(path[path.size() - 1])
	return snapped


## 线段是否穿过墙（沿线段均匀采样 5 点检测）
func _segment_hits_wall(a: Vector2, b: Vector2) -> bool:
	for i in range(1, 5):
		var t: float = i / 5.0
		if _point_in_wall(a.lerp(b, t)):
			return true
	return false


## 点是否落在墙内（World 层）：格心吸附前校验，避免吸附进墙
func _point_in_wall(pos: Vector2) -> bool:
	var space_state: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	if space_state == null:
		return false
	var query: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
	query.position = pos
	query.collision_mask = WALL_COLLISION_MASK | 16
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var results: Array = space_state.intersect_point(query, 1)
	return not results.is_empty()


func _repath_if_needed(delta: float, target_pos: Vector2) -> void:
	if _uses_chapter3_ground_routes():
		_refresh_ground_route(delta, target_pos)
		return
	nav_repath_timer += delta
	if nav_repath_timer < NAV_REPATH_INTERVAL:
		return
	# 目标移动 / 偏离当前路径 / 无路径 → 重算；否则跳过（静态目标不空转，路径不冻结）
	var target_moved: bool = target_pos.distance_to(nav_last_target_position) >= NAV_REPATH_TARGET_THRESHOLD
	if not target_moved and not _is_off_path():
		nav_repath_timer = 0.0
		return
	var map_rid: RID = _get_nav_map()
	if not map_rid.is_valid():
		nav_repath_timer = 0.0
		return
	var new_path: PackedVector2Array = NavigationServer2D.map_get_path(map_rid, global_position, target_pos, true)
	if new_path != null and new_path.size() > 0:
		# 格心对齐：agent_radius=0 的路径点会贴墙（2 格宽多边形合并 → 斜段贴墙顶死），
		# 中间点吸附到 16px 格中心让路径走通道中线
		nav_path = _grid_snap_path(new_path)
		nav_path_index = 0
	nav_last_target_position = target_pos
	nav_repath_timer = 0.0


## 偏离路径检测：到当前导航路径（目标点 / 当前段线段）的垂直距离超过 OFF_PATH_DISTANCE → 偏离
## （被敌群/滑行推离路线后能周期性重寻路，避免静态目标下路径永久冻结）
func _is_off_path() -> bool:
	if nav_path.is_empty() or nav_path_index >= nav_path.size():
		return true
	var pos: Vector2 = global_position
	if pos.distance_to(nav_path[nav_path_index]) > OFF_PATH_DISTANCE:
		return true
	if nav_path_index + 1 >= nav_path.size():
		return false
	var seg_start: Vector2 = nav_path[nav_path_index]
	var seg_end: Vector2 = nav_path[nav_path_index + 1]
	var seg: Vector2 = seg_end - seg_start
	var seg_len: float = seg.length()
	if seg_len < 0.001:
		return false
	var t: float = clampf((pos - seg_start).dot(seg) / seg_len, 0.0, 1.0)
	var closest: Vector2 = seg_start + seg * t
	return pos.distance_to(closest) > OFF_PATH_DISTANCE


func _get_speed() -> float:
	if config == null:
		return 0.0
	# 虚弱：追击时读追击档，巡逻/接近时读移动档（无虚弱时两者都是 1.0）
	var weaken: float = status.weaken_chase_multiplier() if nav_mode == NavMode.CHASE_PLAYER else status.weaken_move_multiplier()
	## 敌方随身领域只登记在我方支援兵上；敌方单位恒为1.0
	var field: float = OPERATOR_FIELDS.move_multiplier(self)
	return config.move_speed * _boss_speed_multiplier * minf(external_slow_multiplier, collectible_move_slow_multiplier()) * get_centurion_attack_multiplier() * weaken * _effect_speed_scale(false) * field * preload("res://scene/chapter5/chapter5_boss_auras.gd").move_speed_scale(self)


## C049：只作用于敌方普通行走的永久减速倍率（普通0.90/精英0.95）；与临时外部减速取更强者，
## Boss（显式 BOSS 类型或 Boss 受伤接口）与友方 support 单位恒为1，不改共享配置、不续临时时限。
func collectible_move_slow_multiplier() -> float:
	if config == null or config.enemy_type == EnemyConfig.EnemyType.BOSS or status.is_boss or has_method("receive_boss_damage"):
		return 1.0
	var faction: Variant = get("team")
	if faction != null and str(faction) != "enemy":
		return 1.0
	return CollectibleCatalog.enemy_move_slow_multiplier(is_elite)


## 名义速度（不含外部减速）：卡角判定阈值必须用它，否则被减速的慢敌人
## （如 15px/s 的自爆虫 × 0.4）0.5 秒只走 3px，会被误判"卡死" → 原地抽搐。
func _nominal_speed() -> float:
	if config == null:
		return 0.0
	return config.move_speed * _boss_speed_multiplier * get_centurion_attack_multiplier()


# =============================================================================
# 巡逻 API
# =============================================================================

func set_patrol_points(points: Array[Vector2], loops: int = 0, should_chase_after: bool = true) -> void:
	# 巡逻点可达性过滤：不可达点跳过，避免坏点导致无限卡墙
	# （仅当在场景树内且导航图有区域时校验；未入树/无导航图的编辑器、测试场景跳过过滤）
	var has_regions: bool = false
	if is_inside_tree():
		var map_rid: RID = _get_nav_map()
		has_regions = map_rid.is_valid() and not NavigationServer2D.map_get_regions(map_rid).is_empty()
	var ground_routes: bool = is_inside_tree() and _uses_chapter3_ground_routes()
	var filtered_points: Array[Vector2] = []
	var from_pos: Vector2 = global_position
	for point in points:
		if ground_routes:
			var grid_path: PackedVector2Array = _ground_routes.call("find_path", from_pos, point)
			if grid_path.is_empty():
				push_warning("[Enemy] Ground patrol point is unreachable: %s" % str(point))
				continue
			from_pos = point
		elif has_regions:
			var map_rid: RID = _get_nav_map()
			var check_path: PackedVector2Array = NavigationServer2D.map_get_path(map_rid, from_pos, point, true)
			if check_path.is_empty():
				push_warning("[Enemy] 巡逻点不可达，已跳过: %s" % str(point))
				continue
			from_pos = point
		filtered_points.append(point)
	patrol_points = filtered_points
	patrol_loops = loops
	follow_after_patrol = should_chase_after
	_hold_patrol_position = false
	patrol_index = 0
	_patrol_lap = 0
	_patrol_best_distance = INF
	_patrol_stall = 0.0
	_reset_navigation_route()
	# 所有巡逻点都被可达性过滤掉时，若配置了"巡完追击"就必须当场转追击：
	# 否则 nav_mode 停在 FOLLOW_POINTS 且目标为空 → 敌人活着但一动不动、
	# 也永不转追击 → 清波条件永远不满足（波次卡死）。
	if patrol_points.is_empty() and follow_after_patrol:
		set_chase_player()
		return
	nav_mode = NavMode.FOLLOW_POINTS
	nav_repath_timer = 0.0


## 获取导航地图 RID：有宽路覆盖（SHELLED）用专用图，否则用世界默认导航
func _get_nav_map() -> RID:
	if nav_map_override.is_valid():
		return nav_map_override
	return get_world_2d().navigation_map


## 设置巡逻起始相位（错峰）：同组敌人从不同检查点开始巡逻，
## 避免大量敌人同步挤在同一个检查点导致拥堵卡角（环形路线时生效）
func set_patrol_phase(phase: int) -> void:
	if patrol_loops <= 0 or patrol_points.size() <= 1:
		return
	patrol_index = phase % patrol_points.size()
	_reset_navigation_route()
	_hold_patrol_position = false
	nav_mode = NavMode.FOLLOW_POINTS
	nav_repath_timer = 0.0


func _advance_patrol_if_reached() -> void:
	if nav_mode != NavMode.FOLLOW_POINTS:
		return
	if _hold_patrol_position:
		return
	if patrol_points.is_empty() or patrol_index >= patrol_points.size():
		return
	var arrival_distance: float = 2.0 if _uses_chapter3_ground_routes() else NAV_TARGET_DESIRED_DISTANCE
	var distance: float = global_position.distance_to(patrol_points[patrol_index])
	if distance > arrival_distance:
		## 检查点贴墙或不在格心：路径终点离它仍超过到达半径，旧逻辑永远"差一点"，
		## 敌人在点旁顶墙抽搐、也永不转追击。已靠近且 1 秒没再拉近 → 视为到达。
		if distance < _patrol_best_distance - 1.0:
			_patrol_best_distance = distance
			_patrol_stall = 0.0
		else:
			_patrol_stall += get_physics_process_delta_time()
		if distance > PATROL_STALL_RADIUS or _patrol_stall < PATROL_STALL_SECONDS:
			return
	_patrol_best_distance = INF
	_patrol_stall = 0.0
	patrol_index += 1
	_reset_navigation_route()
	if patrol_index < patrol_points.size():
		return
	if patrol_loops > 0 and _patrol_lap < patrol_loops:
		_patrol_lap += 1
		patrol_index = 0
		return
	if follow_after_patrol:
		set_chase_player()
	else:
		_hold_patrol_position = true
		patrol_index = patrol_points.size() - 1


## 转追击时丢弃通往检查点的旧路径并立刻重算，不在检查点旁空等或沿旧路抖动。
func set_chase_player() -> void:
	nav_mode = NavMode.CHASE_PLAYER
	_hold_patrol_position = false
	_reset_navigation_route()
	_patrol_best_distance = INF
	_patrol_stall = 0.0


## 目标切换时丢弃旧路线与滑墙锁，下一帧立即朝新目标寻路。
func _reset_navigation_route() -> void:
	nav_path = PackedVector2Array()
	nav_path_index = 0
	nav_repath_timer = NAV_REPATH_INTERVAL
	slide_direction = Vector2.ZERO
	slide_lock_timer = 0.0
	_corner_stuck_time = 0.0
	_corner_escape_stage = 0


func get_nav_mode() -> NavMode:
	return nav_mode


# =============================================================================
# 受击与伤害
# =============================================================================

func _update_hit_blink(delta: float) -> void:
	_sync_damage_volume()
	if hit_blink_time_left <= 0.0:
		return
	hit_blink_time_left = maxf(hit_blink_time_left - delta, 0.0)
	if hit_blink_time_left <= 0.0:
		_set_blink_enabled(false)


## 目标选择独立于巡逻路线：未走完路线仍可瞄准，但导航仍使用检查点。
func _find_player() -> Player:
	var tree: SceneTree = get_tree()
	if tree == null or is_dead:
		return null
	var valid: bool = is_instance_valid(_combat_target) and _combat_target.current_hp > 0 and _can_target(_combat_target)
	if _target_action_locked() and _combat_target != null:
		return _combat_target if valid else null
	if valid and _target_switch_left > 0.0:
		return _combat_target
	var best: Player = _combat_target if valid else null
	var best_score: float = _target_score(best) if best != null else -INF
	for node: Node in tree.get_nodes_in_group(PLAYER_GROUP_NAME):
		var candidate: Player = node as Player
		if candidate == null or candidate.current_hp <= 0 or candidate.is_queued_for_deletion():
			continue
		if not _can_target(candidate):
			continue
		var score: float = _target_score(candidate)
		if score > best_score:
			best_score = score
			best = candidate
	if best != _combat_target:
		_combat_target = best
		_target_switch_left = 4.0 if _uses_threat_targeting() else 5.0
		nav_path = PackedVector2Array()
		nav_repath_timer = 0.0
	return _combat_target

## 隐匿只挡远程索敌：近战、爆炸与已经在飞的子弹照常生效（文档附录 A5）。
## 需要 subclass 或场景给元数据时才显式打开，避免 Boss 在隐匿期间完全无法索敌。
func uses_ranged_attacks() -> bool:
	if bool(get_meta(&"ranged_attacker", false)):
		return true
	return config != null and config.enemy_type == EnemyConfig.EnemyType.RANGED


## 该候选是否可被本敌人选中（隐匿中的角色对远程敌人不可选）。
func _can_target(candidate: Player) -> bool:
	if candidate == null:
		return false
	if not uses_ranged_attacks():
		return true
	if candidate.has_method("is_stealthed"):
		return not bool(candidate.call("is_stealthed"))
	return true

## 计时从物理步长推进，伤害事件采用滑动窗口并排除已释放来源。
func _update_targeting(delta: float) -> void:
	_target_switch_left = maxf(0.0, _target_switch_left - delta)
	_target_action_left = maxf(0.0, _target_action_left - delta)
	if _lure_left > 0.0:
		_lure_left = maxf(0.0, _lure_left - delta)
		if _lure_left <= 0.0 or not is_instance_valid(_lure_target):
			_lure_target = null
			_lure_left = 0.0
	for index: int in range(_threat_events.size() - 1, -1, -1):
		var event: Dictionary = _threat_events[index]
		event["left"] = float(event["left"]) - delta
		var source: Player = (event["source"] as WeakRef).get_ref() as Player
		if float(event["left"]) <= 0.0 or source == null:
			_threat_events.remove_at(index)

## 只有两个Boss采用伤害威胁，普通怪使用最近存活队员。
func _uses_threat_targeting() -> bool:
	return config != null and config.enemy_type == EnemyConfig.EnemyType.BOSS

## 非移动动作锁由具体敌人的状态机扩展；死亡目标也要等动作结束才换人。
func _target_action_locked() -> bool:
	return _target_action_left > 0.0 or is_dead

## 高台降低普通索敌优先级：按多48px距离计算，Boss的正向威胁保留60%。
const ELEVATED_TARGET_DISTANCE_PENALTY := 48.0
const ELEVATED_TARGET_THREAT_MULTIPLIER := 0.6

## 兼容碎骨架枪与通用高台占位；只影响评分，不改变命中/射程/动作锁。
func _target_is_elevated(candidate: Node2D) -> bool:
	return candidate != null and (candidate.get("is_elevated") == true or candidate.get("on_platform") == true or bool(candidate.get_meta(&"on_platform", false)))

## Boss威胁=最近2秒实际扣血+未来2秒可造成伤害；普通怪按有效距离。
func _target_score(candidate: Player) -> float:
	if candidate == null:
		return -INF
	var bias: float = 1.0
	var gs: Node = _bounty_state()
	if config != null and config.explode_damage > 0.0 and gs != null and str(gs.call("role_of", candidate)) == "w":
		if float(gs.call("get_role_series_stat", "w", "expert", "explosive_target_bias")) > 0.0:
			bias = 0.6
	var distance: float = global_position.distance_to(candidate.global_position)
	var elevated: bool = _target_is_elevated(candidate)
	if not _uses_threat_targeting():
		var effective_distance: float = distance + (ELEVATED_TARGET_DISTANCE_PENALTY if elevated else 0.0)
		return -effective_distance * effective_distance * bias
	var score: float = candidate.estimate_threat_damage(global_position, THREAT_WINDOW)
	for event: Dictionary in _threat_events:
		if (event["source"] as WeakRef).get_ref() == candidate:
			score += float(event["amount"])
	## 同威胁时偏近，距离项足够小而不覆盖一滴真实伤害。
	var threat: float = (score + (1.0 - bias) * 2.0) * (ELEVATED_TARGET_THREAT_MULTIPLIER if elevated else 1.0)
	return threat - distance * 0.0001



func _on_touch_area_entered(area: Area2D) -> void:
	if is_dead:
		return
	if area is Bullet:
		(area as Bullet).hit_enemy(self)


## 原始伤害仅叠第五层实时光环；零伤害与禁用攻击保持为零。
func boss_aura_damage(amount: float, kind: StringName = &"direct") -> float:
	return amount + preload("res://scene/chapter5/chapter5_boss_auras.gd").damage_bonus(self, kind) if amount > 0.0 else amount

## 保留半点伤害与零伤害；第三章复用兵种的有效攻击限制在 1 到 2。
func resolve_outgoing_damage(amount: float) -> float:
	if amount <= 0.0:
		return 0.0
	if _prey_enraged and _prey_suppressed <= 0.0:
		amount += 1.0
	if bool(get_meta(&"chapter3_unit", false)):
		return clampf(amount, 1.0, 2.0)
	var ancestor: Node = get_parent()
	while ancestor != null:
		if ancestor.scene_file_path.begins_with("res://scene/chapter3/"):
			return clampf(amount, 1.0, 2.0)
		ancestor = ancestor.get_parent()
	return amount


## 身体接触按配置与精英倍率结算，不把半点伤害取整。
func _on_touch_body_entered(body: Node2D) -> void:
	if is_dead:
		return
	if body is Player:
		var dmg: float = 1.0
		if config != null:
			dmg = boss_aura_damage(resolve_outgoing_damage(config.touch_damage * damage_multiplier), &"direct")
		body.receive_attack(dmg, &"melee", self)


## 外部减速（滞缓力场）：更强倍率覆盖 + 续期，到期自动恢复。
func apply_external_slow(multiplier: float, duration: float) -> void:
	var clamped: float = clampf(multiplier, 0.05, 1.0)
	if clamped < external_slow_multiplier:
		external_slow_multiplier = clamped
	_slow_time_left = maxf(_slow_time_left, duration)


## 每帧衰减外部减速（力场只负责续期，不负责恢复，敌人死亡也不留悬挂引用）
func _update_external_slow(delta: float) -> void:
	if _slow_time_left <= 0.0:
		external_slow_multiplier = 1.0
		return
	_slow_time_left = maxf(_slow_time_left - delta, 0.0)
	if _slow_time_left <= 0.0:
		external_slow_multiplier = 1.0


## 精英具备一点防御；Boss可按阶段覆盖；破防按等级扣减，下限 0（文档附录 A5，无等级上限）。
func get_defense() -> float:
	var base: float = 0.0
	if is_elite:
		base = 1
	elif config != null:
		base = config.defense
	return maxf(0.0, base + _room_enemy_stat_bonus(&"enemy_defense_bonus") + preload("res://scene/chapter5/chapter5_boss_auras.gd").defense_bonus(self) - status.defense_reduction())

## 法术抗性与防御独立；破防及精英防御不影响法抗。
func get_magic_resistance() -> float:
	return maxf(0.0, (config.magic_resistance if config != null else 0.0) + _room_enemy_stat_bonus(&"enemy_magic_resistance_bonus") + preload("res://scene/chapter5/chapter5_boss_auras.gd").resistance_bonus(self) - _arts_shred - _spell_penetration)


## 统一计算受伤量：法术总是扣法抗，其余攻击沿用防御与半点保底。
func resolve_received_damage(amount: float, damage_kind: StringName = &"direct", ignore_defense: bool = false, defense_scale: float = 1.0) -> float:
	if amount <= 0.0:
		return 0.0
	if damage_kind == &"spell":
		return CombatRules.damage_after_magic_resistance(amount, get_magic_resistance())
	return amount if ignore_defense else maxf(0.5, amount - get_defense() * defense_scale)


## 正数攻击扣防御保底半点；穿甲爆炸可跳过防御，保留命中归因。
## defense_scale 表达"只无视一部分防御"（碎骨的穿甲弹 = 0.5）；默认 1.0 时逐位不变。
func _take_damage(amount: float, source: Player = null, damage_kind: StringName = &"direct", ignore_defense: bool = false, defense_scale: float = 1.0) -> void:
	if is_dead or amount <= 0:
		return
	var reduced: float = resolve_received_damage(amount, damage_kind, ignore_defense, defense_scale)
	_apply_resolved_damage(reduced, source, damage_kind)


## 已结算伤害直接扣血；Boss阶段截断也走这里，避免重复扣防御或法抗。
## 队伍命中先经藏品联动（C023/C025 修正、C024/C025 登记），存活时再检查 C024 共鸣。
func _apply_resolved_damage(reduced: float, source: Player = null, damage_kind: StringName = &"direct") -> void:
	if is_dead or reduced <= 0.0:
		return
	var party_role: String = CollectibleCombat.party_role(source)
	if not party_role.is_empty():
		reduced = CollectibleCombat.modify_hit(self, reduced, source, party_role)
	if damage_kind != BLEED_DAMAGE_KIND:
		reduced *= CollectibleCombat.vulnerability_multiplier(self) ## 裂伤每跳固定0.5，不吃易伤倍率
	var actual: float = minf(current_hp, reduced)
	if actual <= 0:
		return
	damage_receipt_serial += 1
	status.break_stealth()
	last_damage_source = weakref(source) if is_instance_valid(source) else null
	last_damage_kind = damage_kind
	if is_instance_valid(source):
		_threat_events.append({"source": weakref(source), "amount": actual, "left": THREAT_WINDOW})
	current_hp = maxf(current_hp - reduced, 0.0)
	_trigger_hit_blink()
	_play_sfx(AudioManager.SFX_HIT, -8.0)
	_try_switch_boss_phase()
	if current_hp <= 0:
		_die()
	if not party_role.is_empty():
		CollectibleCombat.after_hit(self, source)


## Boss 阶段切换：HP 比例降到阈值时换路线 + 换速度 + 决定是否转追击
func _try_switch_boss_phase() -> void:
	if config == null or config.enemy_type != EnemyConfig.EnemyType.BOSS:
		return
	if config.phase_hp_thresholds.is_empty():
		return
	var hp_ratio: float = float(current_hp) / float(maxi(max_hp, 1))
	var phase: int = _boss_phase
	while phase < config.phase_hp_thresholds.size():
		if hp_ratio <= config.phase_hp_thresholds[phase]:
			phase = phase + 1
		else:
			break
	if phase != _boss_phase:
		if _boss_phase == 0:
			GameState.note_leader_phase_one_ended(self) ## 挑战者：只认真实的一阶段结束
		_boss_phase = phase
		_apply_boss_phase(phase)


## 应用 Boss 阶段：解析新 W 路线 + 速度倍率 + chase 行为
func _apply_boss_phase(phase: int) -> void:
	if config == null:
		return
	if phase < config.phase_routes.size():
		var route_names: Array = config.phase_routes[phase]
		var route_points: Array[Vector2] = []
		var scene: Node = get_tree().current_scene
		for name in route_names:
			var marker: Marker2D = null
			if scene != null:
				marker = scene.get_node_or_null(str(name)) as Marker2D
			if marker != null:
				route_points.append(marker.global_position)
		if not route_points.is_empty():
			var chase: bool = false
			if phase < config.phase_chase_after.size():
				chase = bool(config.phase_chase_after[phase])
			set_patrol_points(route_points, 0, chase)
	if phase < config.phase_speed_multipliers.size():
		_boss_speed_multiplier = float(config.phase_speed_multipliers[phase])
	_play_sfx(AudioManager.SFX_SECRET, -6.0)


func _trigger_hit_blink() -> void:
	hit_blink_time_left = 0.12
	_set_blink_enabled(true)


func _set_blink_enabled(enabled: bool) -> void:
	var material: ShaderMaterial = animated_sprite.material as ShaderMaterial
	if material != null:
		material.set_shader_parameter(BLINK_ENABLED_SHADER_PARAMETER, enabled)


# =============================================================================
# 死亡与爆炸
# =============================================================================

## 击杀归因：最后一次有效伤害来源（可能是玩家、队友或爆炸链的归属者）。
func kill_credit() -> Player:
	if last_damage_source == null:
		return null
	return last_damage_source.get_ref() as Player


## 通知所有 kill_listener：软调用（has_method），没有监听者时零成本。
## 注意：**不要**在这里加 `is_queued_for_deletion()` 之类的提前返回——敌人可能在同帧就排上
## queue_free（短死亡动画/被冻结的测试体），那样会把整条击杀通知吞掉，所有击杀触发效果随机失效。
## 延迟调用本身对已释放对象是安全的（引擎会跳过无效实例）。
func _notify_kill_listeners() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var nodes: Array[Node] = tree.get_nodes_in_group(&"kill_listener")
	if nodes.is_empty():
		return
	var killer: Player = kill_credit()
	for node: Node in nodes:
		if node.has_method(&"on_enemy_killed"):
			node.call(&"on_enemy_killed", self, killer)

## 实际死亡入口立即结算精英藏品奖励，先于动画、击杀监听及释放。
func _die() -> void:
	CollectibleCombat.on_enemy_death(self)
	_grant_collectible_kill_reward()
	_trigger_collectible_elite_death()
	_collectible_hits.clear()
	_collectible_mark.clear()
	is_dead = true
	# 击杀事件总线（收刀/血盾/余势/追猎/赏金/骨斩IV 等效果共用）：延迟调用有两个原因——
	# ①监听者可能加节点（掉落/减速区），而 _die() 常常在物理 flush 期间被调用；
	# ②监听者的任何错误都不会中断 _die() 的关键路径（否则会留下"死了但不消失"的终态）。
	_notify_kill_listeners.call_deferred()
	var platform_ref: Variant = get_meta(&"tactical_platform") if has_meta(&"tactical_platform") else null
	var platform: Node = platform_ref.get_ref() if platform_ref is WeakRef else platform_ref as Node
	if is_instance_valid(platform) and platform.has_method("release_enemy"):
		platform.call("release_enemy", self)
	on_platform = false
	velocity = Vector2.ZERO
	touch_damage_area.set_deferred("monitoring", false)
	# 兜底释放：死亡路径绝不能有"活着但不消失"的终态。释放依赖动画结束信号，
	# 而它可能因暂停/动画缺失/任何中途错误而不触发 —— 那样敌人不离开场景树、
	# tree_exited 不发、WaveSpawner._alive_enemies 永不清空、波次卡死。
	# queue_free() 是幂等的，重复调用安全。
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.create_timer(DEATH_RELEASE_FALLBACK).timeout.connect(queue_free)
	if config == null:
		# 没有配置也必须能死（基类 enemy.tscn 就没有 config；新敌人场景忘挂 config 也走这里）
		push_warning("Enemy died without a config; releasing directly")
		queue_free()
		return
	# 【顺序很关键】先推进"必然要发生"的死亡路径（爆炸或死亡动画 → 动画结束 queue_free），
	# 再放可选反馈（精英音效/闪光）。上一版把可选音效放在前面，而它读了一个并不存在的
	# 配置字段，运行时错误直接中断 _die()：敌人留在场上、波次无法推进 → 庞贝战里
	# 两个精英自爆虫一炸就整局卡死。
	if config.explode_on_death:
		# 爆炸音是"战斗信息"而非死亡呻吟，保留
		_play_sfx(AudioManager.SFX_EXPLOSION, -4.0)
		_start_explode()
	else:
		_play_death_animation()
	# 只有精英击败才有音效；普通敌人死亡静音（射击音效同样在 AudioManager 收口静音）
	if is_elite:
		_play_elite_death_sfx()
		_spawn_elite_death_flash()


## 精英出生时冻结可重放身份；重试新房间重建相同计数，支援不占序号。
## 优先使用编队种子与成员名，旧波次敌人使用资源身份和同波出生序号。
func _assign_collectible_birth_id() -> void:
	if not _collectible_birth_id.is_empty() or not is_elite:
		return
	var faction: Variant = get("team")
	if faction != null and str(faction) != "enemy":
		return
	var gs: Node = _bounty_state()
	var room: Node = get_parent()
	if gs == null or room == null:
		return
	while room.get_parent() != null and room.get_parent() != get_tree().root:
		room = room.get_parent()
	var spawner: Node = room.get_node_or_null("WaveSpawner")
	var wave: int = int(spawner.call("get_current_wave_index")) if spawner != null and spawner.has_method("get_current_wave_index") else -1
	var signature: String = "%d:%s:%s" % [wave, scene_file_path, config.resource_path if config != null else ""]
	var formation: Node = get_parent()
	if formation != room and formation.get("template_id") != null:
		signature += ":%s:%s:%s" % [str(formation.get("template_id")), str(formation.get("_seed_value")), str(name)]
	var births: Dictionary = room.get_meta(&"collectible_elite_births", {})
	var ordinal: int = int(births.get(signature, 0))
	births[signature] = ordinal + 1
	room.set_meta(&"collectible_elite_births", births)
	var route_state: Dictionary = gs.get("chapter4_route_state") as Dictionary
	var room_identity: String = room.scene_file_path if not room.scene_file_path.is_empty() else str(room.name)
	_collectible_birth_id = "%s:%d:%d:%s:%d" % [room_identity, int(gs.get("current_level_index")), int(route_state.get("seed_value",0)), signature, ordinal]


## 精英敌军实际死亡一次性发锭；跨重试账本阻止重生敌人重复发放。
## Chapter4Actor 在其 defeated 信号前也调用此入口，共用标记避免重复发放。
func _grant_collectible_kill_reward() -> void:
	if _collectible_kill_reward_settled or is_dead or not is_elite or not is_in_group(&"enemy"):
		return
	_collectible_kill_reward_settled = true
	var gs: Node = _bounty_state()
	if gs == null or _collectible_birth_id.is_empty():
		return
	var amount: int = maxi(roundi(CollectibleCatalog.stat("elite_kill_ingots")), 0)
	if amount <= 0:
		return
	var claims: Dictionary = gs.get("collectible_elite_claims") as Dictionary
	if claims.has(_collectible_birth_id):
		return
	claims[_collectible_birth_id] = true
	gs.set("originium_ingots", int(gs.get("originium_ingots")) + amount)


## C022：真实敌方精英死亡只触发一次附近虚弱；开发清除（queue_free）与支援死亡不经过这里。
func _trigger_collectible_elite_death() -> void:
	if _collectible_elite_death_settled or is_dead or not is_elite or not is_in_group(&"enemy"):
		return
	_collectible_elite_death_settled = true
	CollectibleCombat.on_elite_death(self)


## 精英专属击败音效：.tres 指定优先，否则用 AudioManager 默认常量。
## 用 get() 而不是 config.elite_death_sfx：即使将来配置结构漂移，这里也只会静默退回
## 默认音效，绝不会再让"可选反馈"把死亡流程掐断。
func _play_elite_death_sfx() -> void:
	var stream: AudioStream = AudioManager.SFX_ELITE_DEAD
	var custom: Variant = config.get(&"elite_death_sfx")
	if custom is AudioStream:
		stream = custom as AudioStream
	_play_sfx(stream, -3.0)


## 精英击败的额外画面反馈：复用爆炸帧，缩放到精英体型（Boss 用 2.0 作量级区分）
func _spawn_elite_death_flash() -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var flash: AnimatedSprite2D = AnimatedSprite2D.new()
	flash.sprite_frames = preload("res://resources/animation/fx/explosion_frames.tres")
	flash.scale = Vector2.ONE * maxf(1.0, config.elite_scale)
	flash.z_index = 6
	flash.top_level = true
	scene.add_child(flash)
	flash.global_position = global_position
	flash.play(&"explode")
	flash.animation_finished.connect(flash.queue_free)


## 播放一次性音效（AudioManager autoload）
func _play_sfx(sfx: AudioStream, volume_db: float = -4.0) -> void:
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_sfx"):
		audio.call("play_sfx", sfx, volume_db)


func _start_explode() -> void:
	is_exploding = true
	_apply_explosion_damage()
	var anim_name: StringName = config.explode_animation_name
	if animated_sprite.sprite_frames != null and animated_sprite.sprite_frames.has_animation(anim_name):
		animated_sprite.sprite_frames.set_animation_loop(anim_name, false)
		animated_sprite.play(anim_name)
	else:
		_play_death_animation()


func _apply_explosion_damage() -> void:
	if config == null or config.explode_damage <= 0 or explosion_area == null:
		return
	var blast: float = boss_aura_damage(resolve_outgoing_damage(config.explode_damage * damage_multiplier), &"explosion")
	var credited_source: Player = last_damage_source.get_ref() as Player if last_damage_source != null else null
	for body in explosion_area.get_overlapping_bodies():
		if body is Player:
			(body as Player).receive_attack(blast, &"explosion", self)
		elif body is Enemy and body != self and not (body as Enemy).is_dead:
			## 敌方自爆连锁保留击杀归因，但不是队伍攻击事件（不触发 C023-C025）
			CollectibleCombat.begin_suppressed()
			(body as Enemy)._take_damage(blast, credited_source, &"explosion")
			CollectibleCombat.end_suppressed()


func _play_death_animation() -> void:
	if config == null:
		queue_free()
		return
	var anim_name: StringName = config.death_animation_name
	if animated_sprite.sprite_frames != null and animated_sprite.sprite_frames.has_animation(anim_name):
		animated_sprite.sprite_frames.set_animation_loop(anim_name, false)
		animated_sprite.play(anim_name)
	else:
		queue_free()


func _on_animation_finished() -> void:
	if not is_dead or config == null:
		return
	var current: StringName = animated_sprite.animation
	if current == config.death_animation_name or current == config.explode_animation_name:
		# 掉落先于释放（掉落用得到当前位置），但 _try_drop_pickup() 内部已逐层判空，
		# 所以它不会成为"敌人永不释放"的新入口；释放本身还有 _die() 里的 1.6 秒兜底。
		_try_drop_pickup()
		queue_free()


# =============================================================================
# 道具掉落
# =============================================================================

## 掉落按 drop_weight 加权随机；position 由死亡回调在释放前捕获（默认取当前位置）。
## 赏金（碎骨）在这里加概率，III 级再掷一次"双份"。
func _try_drop_pickup(drop_position: Vector2 = Vector2(INF, INF)) -> void:
	if bool(get_meta(&"jackpot_elite", false)):
		var parent: Node = get_tree().current_scene
		if parent != null:
			var paths: Array = get_meta(&"jackpot_drop_pool", [])
			for index: int in range(2):
				if not paths.is_empty():
					_spawn_drop(load(str(paths[CombatRules.rng().randi_range(0, paths.size() - 1)])) as PickupConfig, parent, global_position + Vector2(index * 10.0, 0.0))
		return
	if config == null:
		return
	if config.pickup_drop_configs.is_empty():
		return
	var chance: float = clampf(CollectibleCatalog.drop_chance(config.pickup_drop_chance + _bounty_drop_bonus()), 0.0, 1.0)
	if randf() > chance:
		return
	var chosen_config: PickupConfig = _roll_drop_config()
	var tree: SceneTree = get_tree()
	var spawn_parent: Node = tree.current_scene if tree != null else null
	if chosen_config == null or spawn_parent == null:
		return
	# 调用方可能已经 queue_free：用捕获的坐标，别在释放后读 global_position
	var drop_point: Vector2 = global_position if drop_position.x == INF else drop_position
	_spawn_drop(chosen_config, spawn_parent, drop_point)
	var double_chance: float = _bounty_double_chance()
	if double_chance > 0.0 and randf() < double_chance:
		## 双份：同一份道具再来一个，位置错开 10px 免得完全重叠看不出来
		_spawn_drop(chosen_config, spawn_parent, drop_point + Vector2(10.0, 0.0))


## 生成一份掉落道具（掉落只有这一处实现，赏金的"双份"复用它）。
func _spawn_drop(chosen_config: PickupConfig, spawn_parent: Node, point: Vector2) -> void:
	var pickup_scene: PackedScene = preload("res://scene/pickup.tscn")
	var pickup: Pickup = pickup_scene.instantiate() as Pickup
	if pickup == null:
		return
	pickup.config = chosen_config
	spawn_parent.add_child(pickup)
	pickup.global_position = point


## 赏金（W）：只有"W 的爆炸击杀"才吃掉落加成，其他角色/伤害类型恒为 0。
## 注意：`enemy.gd` 在"编辑器导入 / --check-only"这类没有 autoload 的上下文里也会被编译，
## 静态写 `GameState` 会让整条依赖链（enemy → bullet → player/squad）一起编译失败，
## 所以子弹/敌人脚本一律动态取 autoload（项目已知坑，见 README 编码问题排查）。
func _bounty_state() -> Node:
	return get_node_or_null("/root/GameState")


func _bounty_drop_bonus() -> float:
	var gs: Node = _bounty_state()
	if gs == null or not _bounty_eligible():
		return 0.0
	return float(gs.call("get_role_series_stat", _bounty_role(), "bounty", "drop_chance_bonus"))


func _bounty_double_chance() -> float:
	var gs: Node = _bounty_state()
	if gs == null or not _bounty_eligible():
		return 0.0
	return float(gs.call("get_role_series_stat", _bounty_role(), "bounty", "double_drop_chance"))


## 击杀归因出的角色（可能是空：没有有效伤害来源）。
func _bounty_role() -> String:
	var gs: Node = _bounty_state()
	var killer: Player = kill_credit()
	if gs == null or killer == null:
		return ""
	return str(gs.call("role_of", killer))


## 是不是"被爆炸打死的"：由 W 的爆炸（小丑盒子 / 奇袭小爆炸）在击杀那一刻留痕。
func _bounty_eligible() -> bool:
	if _bounty_role().is_empty():
		return false
	return has_meta(&"kill_by_explosion")


## Roll this enemy's authored weights without modifying shared pickup resources.
func _roll_drop_config() -> PickupConfig:
	var candidates: Array[PickupConfig] = []
	var weights: Array[float] = []
	for index: int in range(config.pickup_drop_configs.size()):
		candidates.append(config.pickup_drop_configs[index])
		weights.append(_drop_weight_at(index))
	var total: float = 0.0
	for weight: float in weights:
		total += weight
	if total <= 0.0:
		return null
	var roll: float = randf() * total
	var fallback: PickupConfig = null
	for index: int in range(candidates.size()):
		if weights[index] <= 0.0:
			continue
		fallback = candidates[index]
		roll -= weights[index]
		if roll < 0.0:
			return fallback
	return fallback


## Empty overrides keep legacy resources compatible; zero weight excludes an item.
func _drop_weight_at(index: int) -> float:
	var candidate: PickupConfig = config.pickup_drop_configs[index]
	if candidate == null:
		return 0.0
	if config.pickup_drop_weights.size() == config.pickup_drop_configs.size():
		return maxf(config.pickup_drop_weights[index], 0.0)
	return maxf(candidate.drop_weight, 0.0)


## Shared height gate; callers pass anti-air only for the empowered thrust.
func can_receive_melee(_source: Player = null, can_hit_air: bool = false) -> bool:
	return not is_dead and not on_platform and not bool(get_meta(&"on_platform", false)) and (not is_air or can_hit_air)

## Silence blocks active attacks while preserving ordinary body contact.
## 晕眩同样压制主动攻击（无法行动）。
func is_attack_suppressed() -> bool:
	return bool(get_meta(&"attack_suppressed", false)) or status.is_stunned()

## Allied blast knockback respects body collisions and never dislodges high ground.
func knock_back(direction: Vector2, distance: float) -> void:
	if is_dead or on_platform or is_air or bool(get_meta(&"on_platform", false)):
		return
	_knockback_velocity = direction.normalized() * sqrt(maxf(distance, 0.0) * 1440.0)
	if get("_windup") != null:
		set("_windup", 0.0)
	if get("_attacking") != null:
		set("_attacking", false)
		queue_redraw()

## Compatibility entry point for area support systems.
func apply_knockback(direction: Vector2, distance: float) -> void:
	knock_back(direction, distance)


# =============================================================================
# 状态 API（破防 / 晕眩 / 虚弱）—— 供效果与探针调用，未施加时对旧行为零影响
# =============================================================================

## 破防：等级 x → 防御 -x，持续 3x 秒；再次施加刷新，提高等级也刷新；无等级上限。
func apply_defense_break(level: int) -> void:
	status.apply_break(level)
	_ensure_break_mark()


## 已经破防时再叠一层（狼牙II / 骨斩III 的"破防等级 +1"）。
func add_defense_break(amount: int = 1) -> void:
	status.add_break_level(amount)
	_ensure_break_mark()


## 首次破防时挂一枚头顶半透明的护甲碎裂记号，之后由记号按破防状态自行显隐。
func _ensure_break_mark() -> void:
	if not status.has_break() or has_node(^"BreakMark"):
		return
	var mark: Node2D = (load("res://scene/effects/break_mark.gd") as Script).new() as Node2D
	mark.name = "BreakMark"
	add_child(mark)


## 当前破防等级（0 = 未破防）。
func defense_break_level() -> int:
	return status.break_level if status.has_break() else 0


## 是否处于破防（狼牙I "攻击破防状态的敌人" 的判定）。
func has_defense_break() -> bool:
	return status.has_break()


## 晕眩：敌人无法行动；对 Boss 时长按 ActorStatus.BOSS_STUN_SCALE 衰减。
func apply_stun(seconds: float) -> void:
	status.apply_stun(seconds)


func is_stunned() -> bool:
	return status.is_stunned()


## 把晕眩时间刷回最近一次的完整时长（乘危阿尔法：刷新附近其他晕眩敌人）。
func refresh_stun() -> bool:
	return status.refresh_stun()


## 虚弱：攻速（本函数）/ 移速（_get_speed 已接）/ 弹速、追击由调用方读取。
func apply_weaken(seconds: float) -> void:
	status.apply_weaken(seconds)


## 诱饵（W 的诱饵效果）：一段时间内把"移动目标"改成这只盒子。
## 只改导航目标，不动 `_combat_target`——队员仍是射击/威胁归因的对象（文档附录 C 口径）。
func apply_lure(target: Node2D, seconds: float) -> void:
	if target == null or is_dead or seconds <= 0.0:
		return
	if _lure_target != target:
		nav_path = PackedVector2Array()
		nav_repath_timer = 0.0
	_lure_target = target
	_lure_left = maxf(_lure_left, seconds)


## 当前吸引是否生效（盒子被释放或时间到即失效）。
func _lure_active() -> bool:
	if _lure_left <= 0.0:
		return false
	if not is_instance_valid(_lure_target):
		_lure_target = null
		_lure_left = 0.0
		return false
	return true


## 挑衅：一段时间内优先把这个角色当作目标（弑君者"挑衅"效果）。
func taunt(actor: Player, seconds: float) -> void:
	if actor == null or is_dead or seconds <= 0.0:
		return
	if actor.current_hp <= 0.0:
		return
	_combat_target = actor
	_target_switch_left = maxf(_target_switch_left, seconds)
	nav_path = PackedVector2Array()
	nav_repath_timer = 0.0


## 虚弱对攻击频率的乘子（未虚弱恒为 1.0，子类把它乘进自己的冷却即可）。
func get_attack_rate_scale() -> float:
	return status.weaken_attack_multiplier() * _effect_speed_scale(true) * preload("res://scene/chapter5/chapter5_boss_auras.gd").attack_rate_scale(self)


## 子弹速度乘子（远程敌人发射时读取；未虚弱恒为 1.0）。
func get_bullet_speed_scale() -> float:
	return status.weaken_bullet_multiplier()

## 第一层地面虫复用格心路线，避免旧导航提前转角；Boss与飞行单位保留专用移动。
func _uses_chapter3_ground_routes() -> bool:
	if is_air or on_platform:
		return false
	var room: Node = get_parent()
	var first_floor_bug: bool = room != null and room.scene_file_path.begins_with("res://scene/floor1/") and config != null and config.enemy_type != EnemyConfig.EnemyType.BOSS
	if not first_floor_bug and not bool(get_meta(&"chapter3_unit", false)):
		return false
	if _ground_routes == null:
		_ground_routes = GROUND_ROUTES.for_room(get_parent())
	return _ground_routes != null

## Refresh only when the goal moves or the current route is exhausted, not every turn.
## 上一条路线到不了目标本身（目标落在墙/台体里，只能停在最近空格）时，走完后按 NAV_REPATH_INTERVAL 节流重算：
## 这类单位以前每帧都重跑 A*，大批单位同屏时是主要开销。能走到目标点的路线走完照旧立即重算（追击不顿挫）。
var _ground_route_partial: bool = false ## 当前路线终点不是目标点本身。
## 只给每帧都走 _repath_if_needed 推进计时的编队演员（Chapter4Actor）开启；Boss 等自写寻路节奏的子类保持逐帧重算。
var throttle_partial_routes: bool = false
func _refresh_ground_route(delta: float, target_pos: Vector2) -> void:
	nav_repath_timer += delta
	var empty: bool = nav_path.is_empty() or nav_path_index >= nav_path.size()
	if not empty and nav_repath_timer < NAV_REPATH_INTERVAL:
		return
	if throttle_partial_routes and empty and _ground_route_partial and nav_repath_timer < NAV_REPATH_INTERVAL and target_pos.distance_to(nav_last_target_position) < NAV_REPATH_TARGET_THRESHOLD:
		return
	if not empty and target_pos.distance_to(nav_last_target_position) < NAV_REPATH_TARGET_THRESHOLD and not _is_off_path():
		nav_repath_timer = 0.0
		return
	nav_path = _ground_routes.call("find_path", global_position, target_pos)
	nav_path_index = 0
	_ground_route_partial = nav_path.is_empty() or nav_path[nav_path.size() - 1].distance_to(target_pos) > 0.5
	# Repath must not send a mid-cell actor backward when the next segment is clear.
	if nav_path.size() > 1 and _ground_segment_clear(global_position, nav_path[1]):
		nav_path_index = 1
	nav_last_target_position = target_pos
	nav_repath_timer = 0.0

## Check the actual circular body, not only a center ray through a sharp corner.
func _ground_segment_clear(start: Vector2, finish: Vector2) -> bool:
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = _collision_radius() + 0.1
	query.shape = circle
	query.transform = Transform2D(0.0, start)
	query.motion = finish - start
	query.collision_mask = 1 | 16
	query.exclude = [get_rid()]
	var travel: PackedFloat32Array = get_world_2d().direct_space_state.cast_motion(query)
	return travel.is_empty() or travel[0] >= 0.999

## Finish each turn within two pixels, preserving axis alignment and bounded final steps.
func _follow_ground_route(delta: float, target_pos: Vector2) -> Vector2:
	if nav_path.is_empty() or nav_path_index >= nav_path.size():
		_refresh_ground_route(0.0, target_pos)
	var threshold: float = 0.05 if get_parent().scene_file_path.begins_with("res://scene/floor1/") else 2.0
	while nav_path_index < nav_path.size():
		var offset: Vector2 = nav_path[nav_path_index] - global_position
		if offset.length() <= threshold:
			nav_path_index += 1
			continue
		var step: float = maxf(_get_speed() * delta, 0.01)
		return offset.normalized() * minf(1.0, offset.length() / step)
	return Vector2.ZERO

## Apply a temporary movement/attack buff without mutating shared resources.
func apply_centurion_inspiration(duration: float = 5.0, multiplier: float = 1.25) -> void:
	if is_dead or config == null or config.enemy_type == EnemyConfig.EnemyType.BOSS:
		return
	centurion_inspiration_left = maxf(duration, 0.0)
	_centurion_multiplier = maxf(multiplier, 1.0)

## Report the live attack rate for ordinary weapons and detached spell nodes.
func get_centurion_attack_multiplier() -> float:
	return _centurion_multiplier if centurion_inspiration_left > 0.0 else 1.0

## Advance the buff and accelerate legacy weapon clocks by the extra rate only.
func _update_centurion_inspiration(delta: float) -> void:
	var active_delta: float = minf(delta, centurion_inspiration_left)
	var bonus_delta: float = active_delta * (_centurion_multiplier - 1.0)
	centurion_inspiration_left = maxf(0.0, centurion_inspiration_left - delta)
	if not bool(get_meta(&"chapter3_unit", false)) and bonus_delta > 0.0:
		for field: StringName in [&"_cooldown", &"_attack_cooldown"]:
			var value: Variant = get(field)
			if value is float:
				set(field, maxf(0.0, float(value) - bonus_delta))


## ===== 临时效果，不修改共享配置 =====
var _effect_speeds: Dictionary = {}
var _prey_enraged: bool = false
var _prey_suppressed: float = 0.0
var _spell_penetration: float = 0.0
var _arts_shred: float = 0.0
var _arts_elapsed: float = 0.0
var _arts_active: bool = false
var _arts_burst: bool = false
var _arts_source: WeakRef = null
var _arts_base_damage: float = 0.0

## ===== 弑君者截击 / 裂伤：敌人侧的房内状态（随敌人实例释放，换房自然清空） =====
const BLEED_DAMAGE_KIND: StringName = &"bleed" ## 裂伤固定生命损失：无视防御/法抗，不吃易伤与命中类藏品。
const BLEED_TICK_INTERVAL: float = 1.0 ## 流血每秒一跳。
const BLEED_MARK_SCRIPT: Script = preload("res://scene/effects/bleed_mark.gd") ## 流血伤口/滴落标记，与燃烧外观区分。
var bleed_ticks_left: int = 0 ## 裂伤：尚未结算的跳点数（0 = 未流血）；收割按它×每跳伤害结算。
var _bleed_next_tick: float = 0.0 ## 距下一跳的战斗秒数；刷新只延长结束时刻，不推迟这个节拍。
var _bleed_tick_damage: float = 0.5 ## 每跳固定生命损失。
var _bleed_source: WeakRef = null ## 施加者弱引用：只用于击杀归因，不阻止队员释放。
var bleed_harvest_left: float = 0.0 ## 裂伤III：本目标的提前收割冷却（每敌独立，不是弑君者全局）。
var intercept_cooldown_left: float = 0.0 ## 截击：本目标再次可被成功打断的冷却。
var _windup_delay_pending: float = 0.0 ## 截击III：下一次普通攻击准备的额外延长秒数（不累计，只刷新一份）。

## 截击：尝试打断"已进入准备、尚未首次释放"的普通攻击；成功后进入原攻击的冷却节奏。
## 基类没有可识别的准备阶段（瞬发、接触、Boss技能），一律返回 false；具体兵种显式覆写。
func try_interrupt_basic_attack() -> bool:
	return false

## 截击III：标记本目标下一次普通攻击准备延长 seconds 秒；重复成功只刷新一份，不叠加。
func mark_next_windup_delay(seconds: float) -> void:
	if is_dead or seconds <= 0.0:
		return
	_windup_delay_pending = maxf(_windup_delay_pending, seconds)

## 普通攻击开始准备时消费截击III标记；没有标记时返回 0，原准备时长逐位不变。
func consume_windup_delay() -> float:
	var delay: float = _windup_delay_pending
	_windup_delay_pending = 0.0
	return delay

## 裂伤：施加或刷新本系列唯一一份流血。首次施加第1秒跳第一下；重复命中保留下一跳节拍，
## 只把结束时刻延到"现在 + seconds"，避免持续挥刀把跳点不断推迟。
func apply_bleed(source: Player, seconds: float, tick_damage: float) -> void:
	if is_dead or seconds <= 0.0 or tick_damage <= 0.0:
		return
	if bleed_ticks_left <= 0:
		_bleed_next_tick = BLEED_TICK_INTERVAL
	bleed_ticks_left = maxi(bleed_ticks_left, int(floor(seconds - _bleed_next_tick + 0.0001)) + 1)
	_bleed_tick_damage = tick_damage
	_bleed_source = weakref(source) if is_instance_valid(source) else null
	if get_node_or_null("BleedMark") == null:
		var mark: Node2D = BLEED_MARK_SCRIPT.new() as Node2D
		mark.name = "BleedMark"
		add_child(mark)

## 是否处于本系列流血。
func has_bleed() -> bool:
	return bleed_ticks_left > 0 and not is_dead

## 裂伤III：先清除旧流血并返回"尚未结算的跳点 × 每跳伤害"，由调用方再走固定伤害入口；
## 先删状态再扣血，击杀回调重入时不会二次收割。
func consume_bleed() -> float:
	var total: float = float(bleed_ticks_left) * _bleed_tick_damage
	clear_bleed()
	return total

## 移除本系列流血与标记（死亡、阶段保护、收割、跳完）。
func clear_bleed() -> void:
	bleed_ticks_left = 0
	_bleed_next_tick = 0.0
	var mark: Node = get_node_or_null("BleedMark")
	if mark != null:
		mark.queue_free()

## 裂伤固定生命损失：无视防御与法抗、经各敌人/Boss自己的受伤入口（无敌与阶段保护照常拒绝），
## 抑制队伍命中联动（不触发命中类藏品、不再施加流血），击杀归原施加者。
func take_bleed_damage(amount: float, source: Player = null) -> void:
	if is_dead or amount <= 0.0:
		return
	CollectibleCombat.begin_suppressed()
	_take_damage(amount, source if is_instance_valid(source) else null, BLEED_DAMAGE_KIND, true)
	CollectibleCombat.end_suppressed()

## 阶段保护/无敌期间不累积可兑现的流血欠账：沿用各Boss现有的统一无敌判定。
func _bleed_blocked() -> bool:
	return has_method(&"is_centurion_invulnerable") and bool(call(&"is_centurion_invulnerable"))

## 按战斗 delta 离散结算跳点：大 delta 跨多跳逐个结算，不丢跳也不多跳。
func _update_bleed(delta: float) -> void:
	intercept_cooldown_left = maxf(0.0, intercept_cooldown_left - delta)
	bleed_harvest_left = maxf(0.0, bleed_harvest_left - delta)
	if bleed_ticks_left <= 0:
		return
	if is_dead or _bleed_blocked():
		clear_bleed()
		return
	_bleed_next_tick -= delta
	while bleed_ticks_left > 0 and _bleed_next_tick <= 0.0001 and not is_dead:
		bleed_ticks_left -= 1
		_bleed_next_tick += BLEED_TICK_INTERVAL
		var source: Player = _bleed_source.get_ref() as Player if _bleed_source != null else null
		take_bleed_damage(_bleed_tick_damage, source)
	if bleed_ticks_left <= 0 or is_dead:
		clear_bleed()

## 穿透仅作用于本次命中，仍走Boss分阶段受伤入口。
func take_spell_damage(amount: float, source: Player = null, ignore_mr: float = 0.0) -> void:
	var previous: float = _spell_penetration
	_spell_penetration = maxf(ignore_mr, 0.0)
	_take_damage(amount, source, &"spell")
	_spell_penetration = previous

## 同来源刷新速度效果，离场后自动到期。
func apply_effect_speed(key: StringName, move_multiplier: float, attack_multiplier: float, duration: float) -> void:
	_effect_speeds[key] = {"move": maxf(move_multiplier, 0.05), "attack": maxf(attack_multiplier, 0.05), "left": maxf(duration, 0.0)}

## 转移猎物时立即移除旧目标狂暴。
func set_prey_enrage(active: bool) -> void:
	_prey_enraged = active
	if not active:
		_prey_suppressed = 0.0

## 穿过猎物暂时压制狂暴。
func suppress_prey_enrage(seconds: float) -> void:
	_prey_suppressed = maxf(_prey_suppressed, seconds)

## 不同来源效果分别计时。
func _effect_speed_scale(attack: bool) -> float:
	var scale: float = 1.25 if _prey_enraged and _prey_suppressed <= 0.0 else 1.0
	for value: Dictionary in _effect_speeds.values():
		scale *= float(value["attack" if attack else "move"])
	return scale

## 隐匿只影响可见与自动索敌：子弹、近战与爆炸照常命中，受到伤害即解除（见 _apply_resolved_damage）。
func apply_stealth(seconds: float) -> void:
	status.apply_stealth(seconds)

## 隐匿时身体透明度：敌方完全隐形；我方支援等子类按阵营覆盖。
func stealth_alpha() -> float:
	return 0.0

## 供自动瞄准查询。
func is_stealthed() -> bool:
	return status.is_stealthed()

## 重复爆炸刷新五秒窗口，不叠加多份削减。
func apply_arts_infusion(source: Player, burst: bool, base_damage: float) -> void:
	_arts_active = true
	_arts_elapsed = 0.0
	_arts_shred = 0.0
	_arts_burst = burst
	_arts_source = weakref(source) if is_instance_valid(source) else null
	_arts_base_damage = base_damage

## 五秒时先结算法伤，随后恢复法抗。
func _update_effect_states(delta: float) -> void:
	_advance_collectible_tracking(delta)
	_update_bleed(delta)
	_prey_suppressed = maxf(0.0, _prey_suppressed - delta)
	for key: Variant in _effect_speeds.keys():
		var value: Dictionary = _effect_speeds[key]
		value["left"] = float(value["left"]) - delta
		if float(value["left"]) <= 0.0:
			_effect_speeds.erase(key)
	var body_alpha: float = stealth_alpha() if status.is_stealthed() else 1.0
	if animated_sprite != null:
		animated_sprite.modulate.a = body_alpha
	## 精英残影随本体一起隐形，否则会暴露位置。
	if _elite_outline != null:
		_elite_outline.modulate.a = body_alpha
	if not _arts_active or is_dead:
		return
	_arts_elapsed += delta
	_arts_shred = minf(2.5, floorf(_arts_elapsed) * 0.5)
	if _arts_elapsed < 5.0:
		return
	_arts_active = false
	if _arts_burst and status.has_break():
		var count: int = status.break_level
		status.clear_break()
		var actor: Player = _arts_source.get_ref() as Player if _arts_source != null else null
		for index: int in range(count):
			if is_dead:
				break
			take_spell_damage(_arts_base_damage, actor)
	_arts_shred = 0.0


## C024 命中窗口、共鸣冷却与 C025 标记按本敌人物理时间到期（暂停时不流逝）。
func _advance_collectible_tracking(delta: float) -> void:
	CollectibleCombat.advance_target(self, delta)
	_collectible_resonance_left = maxf(0.0, _collectible_resonance_left - delta)
	for role: Variant in _collectible_hits.keys():
		var left: float = float(_collectible_hits[role]) - delta
		if left <= 0.0:
			_collectible_hits.erase(role)
		else:
			_collectible_hits[role] = left
	if not _collectible_mark.is_empty():
		_collectible_mark["left"] = float(_collectible_mark.get("left", 0.0)) - delta
		if float(_collectible_mark["left"]) <= 0.0:
			_collectible_mark.clear()


var _effect_status_frame: int = -1 ## 子类技能和基类移动共用同一物理帧计时。

## 自定义Boss技能提前返回时也推进法抗/狂暴/晕眩，每帧仅一次。
func _advance_effect_status(delta: float) -> void:
	var frame: int = Engine.get_physics_frames()
	if _effect_status_frame == frame:
		return
	_effect_status_frame = frame
	_update_effect_states(delta)
	status.update(delta)

## 释放攻击时锁定猎物狂暴加伤，不修改敌人配置。
func get_prey_damage_bonus() -> float:
	return 1.0 if _prey_enraged and _prey_suppressed <= 0.0 else 0.0

## Preserve world size while chapter-three source-derived frames carry four times the detail.
func _apply_sprite_density() -> void:
	if animated_sprite.sprite_frames == null or not animated_sprite.sprite_frames.has_animation(config.move_animation_name):
		return
	var frame: AtlasTexture = animated_sprite.sprite_frames.get_frame_texture(config.move_animation_name, 0) as AtlasTexture
	if frame == null or frame.atlas == null or not frame.atlas.resource_path.begins_with("res://resources/texture/floor3/"):
		return
	var density: float = maxf(1.0, frame.region.size.x / 32.0)
	animated_sprite.scale = Vector2.ONE * (config.elite_scale if is_elite else 1.0) / density
	if _elite_outline != null:
		_elite_outline.scale = animated_sprite.scale * 1.16
