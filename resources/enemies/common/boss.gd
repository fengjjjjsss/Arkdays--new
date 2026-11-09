## =============================================================================
## boss.gd — Boss「源石巨兽」重做版（extends enemy.gd）
## =============================================================================
## 与原版敌人不同，Boss 拥有完整行为体系：
##
## 【移动】只能在检查点之间的连线上移动：对地图内全部宽路检查点（W*）打分
##   —— 玩家方向（远离玩家方向 +）、玩家攻击范围（进入玩家射程 -）、
##      短时受到的伤害（受伤后更偏好远离玩家）—— 选最高分点沿导航直线移动。
##
## 【普通攻击】每 3 秒向玩家方向发射 3 束子弹（-20° / 0° / +20°，互不重合），
##   每束 4 颗弹链；攻击时头部下缩动画。
##
## 【技能·瞬移】CD 15 秒；短时（2 秒窗口）受到大量伤害（≥15）触发，
##   原地闪烁 2 下后瞬移到随机宽路检查点。
##
## 【技能·追踪爆炸】HP 低于 50% 且 CD 15 秒就绪时触发：对玩家当前位置
##   连续 4 次延迟爆炸（每次重新锁定玩家当前位置=位置修正），每次有
##   橙色四角预警框，玩家需持续移动躲避；最后一次爆炸完成后进入 CD。
## =============================================================================
extends "res://resources/enemies/common/enemy.gd"
class_name Boss

const BOSS_DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd") ## Boss独立掉落，原有奖励保持。

## 攻击间隔（秒）
const ATTACK_INTERVAL := 3.0
## 三束角度偏移（度）
const BURST_ANGLES_DEG := [-20.0, 0.0, 20.0]
## 每束子弹数
const BULLETS_PER_BURST := 4
## 弹链间距（px）
const BULLET_CHAIN_GAP := 18.0
## 每轮从身体发射，飞行18px后才生成下一轮三发。
const BULLET_CHAIN_INTERVAL: float = BULLET_CHAIN_GAP / 85.0
## 瞬移 CD（秒）
const TELEPORT_CD := 15.0
## 短时伤害窗口（秒）
const DMG_WINDOW_TIME := 2.0
## 瞬移触发伤害阈值
const TELEPORT_DMG_THRESHOLD := 15
## 追踪爆炸 CD（秒）
const TRACK_BOMB_CD := 15.0
## 半血阈值（HP 比例）
const BOMB_HP_THRESHOLD := 0.5
## 追踪爆炸次数
const TRACK_BOMB_COUNT := 4
## 爆炸预警时间（秒）
const BOMB_WARNING_TIME := 1.2
## 玩家攻击范围估计（px，进入此范围扣分）
const PLAYER_THREAT_RANGE := 190.0
## 到达检查点判定距离（px）
const CP_ARRIVE_DISTANCE := 14.0

## Boss 子弹场景
const BOSS_BULLET_SCENE: PackedScene = preload("res://scene/boss_bullet.tscn")
## 预警标记脚本
const BOMB_MARKER_SCRIPT: Script = preload("res://scene/effects/bomb_marker.gd")

## 攻击倒计时
var _attack_timer: float = ATTACK_INTERVAL
var _burst_shots_left: int = 0 ## 尚未出膛的弹链轮数
var _burst_wait: float = 0.0 ## 下一轮出膛倒计时
var _burst_direction: Vector2 = Vector2.RIGHT ## 整串锁定起手方向
## 瞬移剩余 CD
var _teleport_cd: float = 0.0
## 追踪爆炸剩余 CD
var _track_bomb_cd: float = 0.0
## 短时伤害窗口累计
var _dmg_window: float = 0.0
## 伤害窗口剩余时间
var _dmg_window_timer: float = 0.0
## 当前目标检查点位置
var _target_cp: Vector2 = Vector2.ZERO
## 是否正在追踪爆炸连段
var _bombing: bool = false
## 碰撞后无敌的短暂停顿（防一次碰撞多次触发）
var _hit_grace: float = 0.0
## 卡死检测：位置基本不变累计秒数
var _stuck_time: float = 0.0
## 上一帧位置（卡死检测）
var _last_frame_pos: Vector2 = Vector2.ZERO
## 全阶段红黄发光 tween（null = 未启动）
var _glow_tween: Tween = null
## 卡死判定阈值（秒）：超过则瞬移兜底
const STUCK_THRESHOLD := 2.5
## 死亡自爆半径（px）——缩小（原 90 过大）
const DEATH_EXPLOSION_RADIUS := 45.0
## 死亡自爆伤害（心）
const DEATH_EXPLOSION_DAMAGE := 1.5
## 半血后沿壳底持续燃烧的橘黄弧形火焰
const FLAME_SCRIPT: Script = preload("res://scene/effects/pompeii_flame.gd")
var _phase_flame: Node2D = null
## 全阶段温和暖色呼吸，保留甲壳与熔岩纹路的明暗层次。
const GLOW_COLOR_RED: Color = Color(1.0, 0.82, 0.75, 1.0)
const GLOW_COLOR_YELLOW: Color = Color(1.0, 0.97, 0.85, 1.0)
## 四种全道具（死亡必掉）
const ALL_PICKUPS: Array[String] = [
	"res://resources/pickups/pickup_shield.tres",
	"res://resources/pickups/pickup_spiral.tres",
	"res://resources/pickups/pickup_speed.tres",
	"res://resources/pickups/pickup_rapid.tres",
]

# ---------- Boss HUD（与碎骨共用 scene/ui/boss_hud.gd，保证两章 UI 完全一致）----------
const BOSS_HUD_SCRIPT: Script = preload("res://scene/ui/boss_hud.gd")

var _hud: CanvasLayer = null
## 记录图集应用后的缩放，供头部下缩动画恢复。
var _body_rest_scale: Vector2 = Vector2.ONE


## 初始化庞贝，并记录本体的静止缩放。
func _ready() -> void:
	super._ready()
	_body_rest_scale = animated_sprite.scale
	BOSS_DROPS.begin(self)
	# 出生防嵌墙（Boss 碰撞半径大，格中心仍可能与边界墙重叠）
	_ensure_safe_spawn()
	_build_boss_hud()
	_check_glow(1.0)
	# 延迟到 wave_spawner 完成初始路线设置后，接管为评分制移动
	call_deferred("_choose_next_target")


## 构建 Boss 血条 + 名字：直接复用碎骨同一实现（BossHud）
func _build_boss_hud() -> void:
	if config == null:
		push_warning("[Boss] config 缺失，跳过 Boss HUD")
		return
	var hud: CanvasLayer = BOSS_HUD_SCRIPT.new() as CanvasLayer
	if hud == null:
		return
	add_child(hud)
	hud.call("setup", self, "BossHUD")
	_hud = hud


## 刷新血条与名字（只在初始化与受击时调用；放进 _physics_process 会每帧重排 Label）
func _update_boss_hud() -> void:
	if _hud == null or not is_instance_valid(_hud):
		return
	_hud.call("refresh")


## 与 Boss 同生命周期，退出时收干净循环 Tween
func _exit_tree() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.call("stop_low_hp_tween")
	if _glow_tween != null:
		_glow_tween.kill()
		_glow_tween = null


## 出生防嵌墙：延迟两物理帧后检查当前碰撞体是否与墙重叠，若重叠则向下偏移
func _ensure_safe_spawn() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree() or is_dead:
		return
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	if space == null:
		return
	var circ: CircleShape2D = CircleShape2D.new()
	var radius: float = 16.0
	if config != null:
		radius = config.collision_radius
	circ.radius = radius
	var q: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	q.shape = circ
	q.transform = Transform2D(0.0, global_position)
	q.collision_mask = 1
	q.collide_with_bodies = true
	q.collide_with_areas = false
	var hits: Array = space.intersect_shape(q, 4)
	if hits.is_empty():
		return
	var i: int = 0
	while i < 4:
		global_position += Vector2(0, 16)
		await get_tree().physics_frame
		# 循环内必须复查：await 期间节点可能已被释放
		if not is_inside_tree() or is_dead:
			return
		var q2: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
		q2.shape = circ
		q2.transform = Transform2D(0.0, global_position)
		q2.collision_mask = 1
		q2.collide_with_bodies = true
		q2.collide_with_areas = false
		var hits2: Array = space.intersect_shape(q2, 4)
		if hits2.is_empty():
			print("[Boss] 出生防嵌墙：已下移 %d 格" % (i + 1))
			return
		i = i + 1
	print("[Boss] 警告：出生点附近未找到安全位置")


func _physics_process(delta: float) -> void:
	BOSS_DROPS.advance(self, delta)
	super._physics_process(delta)
	if is_dead or config == null:
		return
	if _hit_grace > 0.0:
		_hit_grace -= delta
	if is_attack_suppressed():
		_burst_shots_left = 0
		return
	_update_bullet_chain(delta)
	# 倒计时
	_attack_timer -= delta * get_attack_rate_scale()
	if _teleport_cd > 0.0:
		_teleport_cd -= delta
	if _track_bomb_cd > 0.0:
		_track_bomb_cd -= delta * get_attack_rate_scale()
	if _dmg_window_timer > 0.0:
		_dmg_window_timer -= delta
		if _dmg_window_timer <= 0.0:
			_dmg_window = 0
	# 普通攻击
	if _attack_timer <= 0.0:
		_fire_triple_burst()
		_attack_timer = ATTACK_INTERVAL
	# 卡死检测：位置基本不变超时 → 瞬移兜底（脱困），CD 未好则换目标重试
	_update_stuck_detection(delta)
	# 瞬移（短时大量伤害触发）
	if _dmg_window >= TELEPORT_DMG_THRESHOLD and _teleport_cd <= 0.0:
		_do_teleport()
	# 追踪爆炸（半血以下）
	var hp_ratio: float = float(current_hp) / float(maxi(max_hp, 1))
	if hp_ratio < BOMB_HP_THRESHOLD and _track_bomb_cd <= 0.0 and not _bombing:
		_start_track_bomb()
	# 全阶段红黄闪烁，半血转阶段后额外点燃深红火焰
	_check_glow(hp_ratio)


## 全阶段红黄交替；半血后单独叠加深红火焰，不与受击或瞬移闪烁抢属性。
func _check_glow(hp_ratio: float) -> void:
	if is_dead:
		return
	if hp_ratio < BOMB_HP_THRESHOLD and _phase_flame == null:
		_phase_flame = FLAME_SCRIPT.new() as Node2D
		_phase_flame.name = "PhaseFlame"
		add_child(_phase_flame)
	if _glow_tween != null:
		return
	var sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null:
		return
	_glow_tween = create_tween().set_loops()
	_glow_tween.tween_property(sprite, "modulate", GLOW_COLOR_RED, 0.4)
	_glow_tween.tween_property(sprite, "modulate", GLOW_COLOR_YELLOW, 0.4)


## 覆写死亡：大范围自爆（3 心）+ 全道具掉落
func _die() -> void:
	BOSS_DROPS.settle(self, "pompeii")
	_burst_shots_left = 0
	_burst_wait = 0.0
	if _hud != null and is_instance_valid(_hud):
		_hud.call("stop_low_hp_tween")
		_hud.visible = false
	if _glow_tween != null:
		_glow_tween.kill()
		_glow_tween = null
	if is_instance_valid(_phase_flame):
		_phase_flame.queue_free()
		_phase_flame = null
	_boss_death_explosion()
	_drop_all_pickups()
	super._die()


## 死亡自爆：播放爆炸动画（复用爆炸敌人特效），范围内玩家 3 心伤害
## 同样可能发生在物理回调里，因此特效节点也延迟添加；伤害结算本身不需要延迟。
func _boss_death_explosion() -> void:
	_play_sfx(AudioManager.SFX_EXPLOSION, -2.0)
	## 自爆为范围伤害：所有范围内存活队员结算，不受单一锁定目标限制。
	for node: Node in get_tree().get_nodes_in_group(PLAYER_GROUP_NAME):
		var player: Player = node as Player
		if player != null and player.current_hp > 0 and global_position.distance_to(player.global_position) <= DEATH_EXPLOSION_RADIUS:
			var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, player.global_position, 1)
			if get_world_2d().direct_space_state.intersect_ray(query).is_empty():
				player.receive_attack(DEATH_EXPLOSION_DAMAGE, &"explosion", self)
	_spawn_death_flash.call_deferred(global_position)


func _spawn_death_flash(flash_position: Vector2) -> void:
	var tree: SceneTree = get_tree()
	var parent: Node = tree.current_scene if tree != null else null
	if parent == null:
		return
	var spr: AnimatedSprite2D = AnimatedSprite2D.new()
	spr.sprite_frames = preload("res://resources/animation/fx/explosion_frames.tres")
	spr.scale = Vector2(2.0, 2.0)
	spr.z_index = 5
	parent.add_child(spr)
	spr.global_position = flash_position
	spr.play(&"explode")
	spr.animation_finished.connect(spr.queue_free)


## 死亡必掉全道具（4 种各一）
## 【必须延迟生成】Boss 常常是在子弹/触碰的信号回调里被打死的，那一刻物理服务器正在
## flushing queries；此时往场景里加带 Area2D 的节点会报
## 「Can't change this state while flushing queries」并中断，道具就没了。
## 先把坐标存下来，等本帧物理回调结束后再生成。
func _drop_all_pickups() -> void:
	_spawn_all_pickups.call_deferred(global_position)


func _spawn_all_pickups(drop_position: Vector2) -> void:
	var tree: SceneTree = get_tree()
	var parent: Node = tree.current_scene if tree != null else null
	if parent == null:
		return
	var pickup_scene: PackedScene = preload("res://scene/pickup.tscn")
	for cfg_path in ALL_PICKUPS:
		var cfg: PickupConfig = load(cfg_path) as PickupConfig
		if cfg == null:
			continue
		var pickup: Pickup = pickup_scene.instantiate() as Pickup
		if pickup == null:
			continue
		pickup.config = cfg
		parent.add_child(pickup)
		# 精确落在 Boss 位置：滑行方向将精确朝向玩家（去掉随机偏移避免滑行偏 ±30°）
		pickup.global_position = drop_position


## 卡死检测：位置基本不变超过 STUCK_THRESHOLD 秒 → 瞬移或换目标
func _update_stuck_detection(delta: float) -> void:
	if _last_frame_pos == Vector2.ZERO:
		_last_frame_pos = global_position
		return
	if global_position.distance_to(_last_frame_pos) < 4.0:
		_stuck_time += delta
	else:
		_stuck_time = 0.0
	_last_frame_pos = global_position
	if _stuck_time < STUCK_THRESHOLD:
		return
	_stuck_time = 0.0
	if _teleport_cd <= 0.0:
		print("[Boss] 卡死检测：瞬移脱困")
		_do_teleport()
	else:
		# CD 未好：换一个目标检查点重试
		_choose_next_target()


## 覆写受击：累计短时伤害窗口，再走父类（含死亡/闪烁），最后刷新血条。
## 【顺序】死亡后立刻返回：否则刚触发 _die() 又会新建一个循环 Tween。
func _take_damage(amount: float, source: Player = null, damage_kind: StringName = &"direct", ignore_defense: bool = false, defense_scale: float = 1.0) -> void:
	if is_dead or amount <= 0:
		return
	var actual: float = resolve_received_damage(amount, damage_kind, ignore_defense, defense_scale)
	if actual <= 0.0:
		return
	_dmg_window += minf(current_hp, actual)
	_dmg_window_timer = DMG_WINDOW_TIME
	super._take_damage(amount, source, damage_kind, ignore_defense, defense_scale)
	if is_dead:
		return
	_update_boss_hud()


## 禁用原版本 Boss 阶段切换（重做后移动为评分制，不再按 HP 切路线）
func _try_switch_boss_phase() -> void:
	pass


## 覆写巡逻推进：到达目标检查点后重新评分选择下一个
func _advance_patrol_if_reached() -> void:
	super._advance_patrol_if_reached()
	if _hold_patrol_position and not patrol_points.is_empty():
		_choose_next_target()


## =============================================================================
## 移动：检查点评分制
## =============================================================================

## 收集地图内全部宽路检查点（W 前缀 Marker2D）
func _all_wide_checkpoints() -> Array[Vector2]:
	var points: Array[Vector2] = []
	var scene: Node = get_tree().current_scene
	if scene == null:
		return points
	for child in scene.get_children():
		if child is Marker2D:
			var nm: String = child.name
			if nm.begins_with("W"):
				points.append(child.global_position)
	return points


## 对全部宽路检查点打分，选最高分作为下一个移动目标（直线导航）
## 评分：远离玩家方向 + / 进入玩家攻击范围 - / 受伤后更远离玩家
func _choose_next_target() -> void:
	var points: Array[Vector2] = _all_wide_checkpoints()
	if points.is_empty():
		return
	var player: Node = _find_player()
	var best_pos: Vector2 = points[0]
	var best_score: float = -INF
	for p in points:
		var score: float = 0.0
		if player != null:
			var to_player: Vector2 = global_position.direction_to(player.global_position)
			var to_cp: Vector2 = global_position.direction_to(p)
			# 远离玩家方向（夹角越大分越高）
			score += to_cp.dot(-to_player) * 50.0
			# 玩家攻击范围：目标点离玩家越近越危险
			var dist_to_player: float = p.distance_to(player.global_position)
			if dist_to_player < PLAYER_THREAT_RANGE:
				score -= 40.0
			else:
				score += minf((dist_to_player - PLAYER_THREAT_RANGE) / 12.0, 12.0)
			# 短时受伤：更偏好远离玩家方向
			if _dmg_window > 0:
				score += to_cp.dot(-to_player) * 25.0
		# 轻微随机探索，避免死循环
		score += randf_range(-4.0, 4.0)
		if score > best_score:
			best_score = score
			best_pos = p
	_target_cp = best_pos
	set_patrol_points([best_pos], 0, false)


## =============================================================================
## 普通攻击：三束 × 每束 4 颗弹链（±20°，互不重合）
## =============================================================================

## 起手仅从身体生成首轮；后续沿实际时间出膛，禁止预铺远端弹丸。
func _fire_triple_burst() -> void:
	var scene: Node = get_tree().current_scene
	if is_dead or _burst_shots_left > 0 or scene == null or scene.is_queued_for_deletion():
		return
	var player: Node = _find_player()
	if player == null:
		return
	_play_head_dip()
	_play_sfx(AudioManager.SFX_SHOOT, -6.0)
	_burst_direction = global_position.direction_to(player.global_position)
	_burst_shots_left = BULLETS_PER_BURST
	_burst_wait = 0.0
	_emit_bullet_chain_round()
	_target_action_left = maxf(_target_action_left, BULLET_CHAIN_INTERVAL * (BULLETS_PER_BURST - 1))

## 物理帧推进真实连发；低帧率也不在同一帧堆叠补发多个轮次。
func _update_bullet_chain(delta: float) -> void:
	if is_dead:
		_burst_shots_left = 0
		return
	if _burst_shots_left <= 0:
		return
	_burst_wait -= delta
	if _burst_wait <= 0.0:
		_emit_bullet_chain_round()

## 三束同时从当前身体原点飞出；出生位置和发射时间可供实际验证。
func _emit_bullet_chain_round() -> void:
	var scene: Node = get_tree().current_scene
	if is_dead or scene == null or scene.is_queued_for_deletion():
		_burst_shots_left = 0
		return
	for angle: float in BURST_ANGLES_DEG:
		var bullet: BossBullet = BOSS_BULLET_SCENE.instantiate() as BossBullet
		bullet.hostile_source_ref = weakref(self)
		if bullet == null:
			continue
		bullet.setup(_burst_direction.rotated(deg_to_rad(angle)), resolve_outgoing_damage(0.5))
		bullet.top_level = true
		bullet.set_meta("spawn_origin", global_position)
		bullet.set_meta("spawn_physics_frame", Engine.get_physics_frames())
		scene.add_child(bullet)
		bullet.global_position = global_position
	_burst_shots_left -= 1
	_burst_wait = BULLET_CHAIN_INTERVAL


## 普通攻击动画：头往下缩一下
func _play_head_dip() -> void:
	_target_action_left = maxf(_target_action_left, 0.2)
	var sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null:
		return
	var tween: Tween = create_tween()
	tween.tween_property(sprite, "scale", _body_rest_scale * Vector2(1.0, 0.85), 0.08)
	tween.tween_property(sprite, "scale", _body_rest_scale, 0.12)


## =============================================================================
## 技能·瞬移（短时大量伤害触发，CD 15 秒）
## =============================================================================

func _do_teleport() -> void:
	_teleport_cd = TELEPORT_CD
	_dmg_window = 0
	_dmg_window_timer = 0.0
	_flash_twice()
	var points: Array[Vector2] = _all_wide_checkpoints()
	if points.is_empty():
		return
	var alternatives: Array[Vector2] = []
	for point: Vector2 in points:
		if global_position.distance_to(point) > CP_ARRIVE_DISTANCE:
			alternatives.append(point)
	if alternatives.is_empty():
		return
	var target: Vector2 = alternatives[randi() % alternatives.size()]
	var departure: Vector2 = global_position
	# 保留即时闪现节奏，旧位置留下独立燃尽动画。
	global_position = target
	_spawn_teleport_embers(departure)
	_choose_next_target()


## 闪现离开后原地火苗收缩熄灭，余烬上浮；纯视觉，不造成额外伤害。
func _spawn_teleport_embers(departure: Vector2) -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var embers: Node2D = FLAME_SCRIPT.new() as Node2D
	embers.set("burning_out", true)
	scene.add_child(embers)
	embers.global_position = departure


## 瞬移动画：原地闪烁两下
## 用 self_modulate:a 而不是 modulate:a —— 全阶段红黄发光 tween 正在写 modulate，
## 两个 tween 抢同一属性会让瞬移提示基本看不见（两者相乘则都可见）。
func _flash_twice() -> void:
	_target_action_left = maxf(_target_action_left, 0.48)
	var sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null:
		return
	var tween: Tween = create_tween()
	var i: int = 0
	while i < 2:
		tween.tween_property(sprite, "self_modulate:a", 0.2, 0.12)
		tween.tween_property(sprite, "self_modulate:a", 1.0, 0.12)
		i = i + 1


## =============================================================================
## 技能·追踪爆炸（半血以下，CD 15 秒，4 次延迟爆炸）
## =============================================================================

func _start_track_bomb() -> void:
	_bombing = true
	_track_bomb_cd = TRACK_BOMB_CD
	_play_sfx(AudioManager.SFX_SECRET, -4.0)
	_bomb_sequence()


## 爆炸连段：4 次，每次锁定玩家当前最新位置（位置修正），预警后爆炸
func _bomb_sequence() -> void:
	var i: int = 0
	while i < TRACK_BOMB_COUNT:
		if is_attack_suppressed():
			_bombing = false
			return
		var player: Node = _find_player()
		var target_pos: Vector2 = global_position
		if player != null:
			target_pos = player.global_position
		_spawn_bomb_marker(target_pos)
		await get_tree().create_timer(BOMB_WARNING_TIME).timeout
		if not is_inside_tree() or is_dead:
			_bombing = false
			return
		i = i + 1
	_bombing = false


## 生成一个预警标记（橙色四角框 + 中心点），到时爆炸
func _spawn_bomb_marker(pos: Vector2) -> void:
	var marker: BombMarker = BombMarker.new()
	marker.duration = BOMB_WARNING_TIME
	marker.damage = resolve_outgoing_damage(1.5)
	marker.source = weakref(self)
	var scene: Node = get_tree().current_scene
	if scene != null:
		scene.add_child(marker)
		marker.global_position = pos


## 追踪轰炸整段、头部开炮动作和瞬移闪烁均锁定同一队员。
func _target_action_locked() -> bool:
	return _bombing or _burst_shots_left > 0 or super._target_action_locked()
