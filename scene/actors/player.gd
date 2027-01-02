extends CharacterBody2D
class_name Player

## =============================================================================
## Player — 玩家主体类
## =============================================================================
## 这是整个游戏最核心、最复杂的脚本。如果你是新手，建议先看 bullet.gd，
## 再看 pickup.gd，最后再来看这个。
##
## 【全局思路】
##   这个类管理玩家的所有行为，按职责大致分六个模块：
##
##   1. 输入处理 — 键盘(WASD+方向键) 与 手柄(双摇杆) 自动切换
##   2. 移动系统 — 根据输入方向 × 速度倍率 移动角色
##   3. 射击系统 — 普通模式(按键射击) / 螺旋模式(自动连射)
##   4. 伤害系统 — 受击 → 护盾优先吸收 → 无敌帧(1秒) → 闪烁 → HP归零死亡
##   5. Buff系统  — 拾取道具 → 临时属性加成 → 到期恢复
##   6. 动画系统 — 根据形态+朝向播放对应动画
##
## 【属性计算的分层设计（由高到低优先级）】
##   第1层：形态覆盖 (浮游炮 ARMED + 螺旋弹幕 SPIRAL)
##         使用 form_fire_rate_multiplier
##   第2层：速射 Buff (RAPID 道具)
##         使用 rapid_fire_rate_multiplier
##   第3层：基础倍率 (默认值)
##         使用 DEFAULT_FIRE_RATE_MULTIPULIER
##   层级越高，优先级越高。
##
## 【关键数据流】
##   输入 → _physics_process → 移动/射击
##   道具 → apply_pickup() → 覆盖临时属性 → 倒计时到期 → 恢复默认
##   敌人触碰 → take_damage() → 无敌帧 → _die()
##
## 【核心变量一览】
##   current_hp              — 当前血量 (默认 3)
##   shield_cells            — 护盾池剩余点数（1 格 = 1 点伤害，防御先结算，上限 MAX_SHIELD_CELLS）
##   currunt_shot_pattern    — 当前射击模式 (NORMAL / SPIRAL)
##   currunt_form_mode       — 当前形态 (NORMAL / ARMED)
##   rapid_fire_rate_multiplier — 速射 Buff 的射速倍率
##   form_fire_rate_multiplier  — 形态自带的射速倍率
##   speed_buff_time_left    — 移速 Buff 剩余秒数
##   rapid_buff_time_left    — 射速 Buff 剩余秒数
##   form_buff_time_left     — 形态 Buff 剩余秒数
## =============================================================================

# =============================================================================
# 常量定义
# =============================================================================

# ——— 动画名称前缀 ———
## 普通形态动画前缀，最终动画名如 "normal_right"
const NORMMAL_ANTIMATION_PREFIX := &"normal"
## 武装形态(浮游炮)动画前缀，如 "armed_right"
const ARMED_ANIMATION_PREFIX := &"armed"

## 发射、受击只在战斗结算点触发，显示时钟独立于攻速和受击保护。
const COMBAT_FEEDBACK = preload("res://scene/effects/combat_feedback.gd")
const W_RECOIL_SECONDS: float = 0.13

# ——— 着色器参数名 ———
## 闪烁着色器的开关参数
const BLINK_ENABLED_SHADER_PARAMETER := &"blink_enabled"

# ——— 数值常量（调整游戏手感的主要位置） ———
## 基础移速倍率 (最终移速 = move_speed × 0.8 = 96 px/s)
const DEFAULT_MOVE_SPEED_MULTIPULIER := 0.8
## 基础射速倍率 (最终射速 = fire_interval / 0.5 = 0.36 秒/发)
const DEFAULT_FIRE_RATE_MULTIPULIER := 0.5
## 螺旋弹幕每发子弹的角度步进 (PI/12 = 15°)
const SPIRAL_PHASE_STEP := PI/12
## W 大招（状态强化螺旋弹幕）射速倍率：在这套形态倍率上 ×0.75（射速 −25%，用户要求）
const SPIRAL_FIRE_RATE_SCALE := 0.75
## 最大血量
const MAX_HP := 3
## 受击后无敌持续时间（秒）
const INVINCIBLE_DURATION := 1.0
## Max shield layers the player can hold (stackable)
const MAX_SHIELD_CELLS := 3
## 小丑盒子的基准爆炸半径：惊喜I 只有 60%（用户口径），II 回满，III 再扩 30%
const W_BOMB_BASE_RADIUS: float = 96.0

# ——— 脚步声（只在特殊地板上触发，普通地板静音）———
## 脚下判定点的纵向偏移（px）：精灵 32×32，脚底约在中心下方 6px
const FOOT_OFFSET_Y := 6.0
## 触发一步所需的行走距离（px）：16px = 一格，步频随移速自然变化
const STEP_DISTANCE := 16.0
## 两步最小间隔（秒）：封顶约 6 步/秒，防止移速 Buff 叠满后连成噪音
const STEP_MIN_INTERVAL := 0.16
## 特殊地板所在 TileSet source（第二层共享 TileSet 的「废城补充瓦片」）
const FOOTSTEP_SOURCE_ID := 1
## 特殊地板 atlas 白名单：金属地面 (1,3) 与警戒地面 (1,1)
const FOOTSTEP_ATLAS: Array[Vector2i] = [Vector2i(1, 3), Vector2i(1, 1)]

## Signals emitted for the UI
signal pickup_received(display_name: String) ## HUD feedback for successful pickups.
signal hp_changed(new_hp: float)
signal player_died()
## Emitted when the shield cell count changes
signal shield_changed(new_shield: float)

# ——— 场景预加载 ———
## 子弹场景（射击时动态生成）
const BULLET_SECNE := preload("res://scene/bullet.tscn")
## 滞缓力场脚本（拾取「滞缓力场」时实例化为场景根下的独立节点）
const SLOW_FIELD_SCRIPT: Script = preload("res://scene/effects/slow_field.gd")
## 敌方随身领域（安洁莉娜）施加的实时减速与受伤固定加值
const OPERATOR_FIELDS: Script = preload("res://scene/chapter5/operator_field_effects.gd")
## 冲击波特效脚本（与爆炸帧完全区分开，见 shockwave_fx.gd 顶部说明）
const SHOCKWAVE_FX_SCRIPT: Script = preload("res://scene/effects/shockwave_fx.gd")
## 冲击波的可调数值（时长/线宽/配色）——改数值只需编辑这个 .tres，不用碰脚本
const SHOCKWAVE_FX_CONFIG: FxConfig = preload("res://resources/fx/shockwave.tres")
## 奇袭小爆炸脚本（W 隐匿射击的额外爆炸，不是小丑盒子）
const SNEAK_BLAST_SCRIPT: Script = preload("res://scene/effects/sneak_blast.gd")
## 我方角色隐匿时身体透明度
const STEALTH_BODY_ALPHA: float = 0.5
## 大奖（W Lv4）：盒子爆炸后从这个表里随机抽一种掉落道具的 Buff 直接给 W
const JACKPOT_POOL: Array[String] = [
	"res://resources/pickups/pickup_speed.tres",
	"res://resources/pickups/pickup_rapid.tres",
	"res://resources/pickups/pickup_pierce.tres",
	"res://resources/pickups/pickup_shield.tres",
	"res://resources/pickups/pickup_medkit.tres",
	"res://resources/pickups/pickup_spiral.tres",
]

# =============================================================================
# 节点引用 (@onready = 在 _ready 之前自动获取)
# =============================================================================

## 身体动画精灵 — 显示玩家当前朝向和形态的动画
@onready var body_sprite: AnimatedSprite2D = $BodySprite
## 浮游炮特效精灵 — 武装形态时显示，普通形态时隐藏
@onready var armed_effected_sprite: AnimatedSprite2D = $ArmedEffectSprite
## 射击冷却计时器 — 控制射击间隔
@onready var shooting_timer: Timer = $ShootingTimer

# =============================================================================
# 状态变量
# =============================================================================

# ——— 朝向 ———
## 当前面朝方向后 suffix："right"/"left"/"up"/"down"
var facing_suffix: StringName = &"right"
## 仅作用于 W 身体的后坐，保持移动帧和实际射击方向独立。
var _w_recoil_left: float = 0.0
var _w_recoil_dir: Vector2 = Vector2.ZERO
var _w_idle_clock: float = 0.0 ## 静止衣发摆动时钟，移动时归零。

# ——— 生命 & 无敌 ———
## 当前血量
var current_hp: float = MAX_HP
## 是否处于无敌帧
var is_invincible: bool = false
var collectible_switch_protected: bool = false ## C040独立保护，由队伍统一计时，不覆盖受击无敌。
## 无敌剩余时间（秒）
var invincible_time_left: float = 0.0
## Current shield cells (each absorbs one hit)
var shield_cells: float = 0.0 ## 护盾池点数：1 格吸收 1 点伤害（防御先扣），溢出才进生命值

## 开发者模式无敌开关（DevMenu F1 面板切换，测试关卡用）
var dev_invincible: bool = false

## AI 托管输入源（ai_controller.gd 每帧写入；ai_enabled 时替代键盘/手柄）
var w_vigor_elapsed: float = 0.0 ## 满技能连续计时，成功放置技能立即清零。
var w_room_kills: int = 0 ## 清单仅当前房间累计，不进入跨房状态。
var _w_counted_kills: Dictionary = {} ## 同一击杀回调只计一次。
var bomb_cells: int = 2 ## Persistent equipment inventory.
var bomb_recharge_left: float = 0.0 ## Next equipment cell recharge countdown.
var _bomb_key_held: bool = false ## Edge-trigger E without repeat deployment.
var _box_swap_left: float = 0.0 ## 换形独立冷却，随未暂停游戏时间推进。
var _incoming_attacker: WeakRef = null ## 本次攻击的真实来源，只在同步受伤调用期间有效。
var _recycle_key_held: bool = false ## Edge-trigger R（回收）同理，避免长按连收。
var ai_move_input: Vector2 = Vector2.ZERO
var ai_shoot_input: Vector2 = Vector2.ZERO
var ai_enabled: bool = false

# ——— 移动倍率 ———
## 当前生效的移速倍率（会被 SPEED Buff 临时覆盖）
var currrunt_move_speed_multiplier: float = DEFAULT_MOVE_SPEED_MULTIPULIER
## 基础移速倍率（Buff 结束后的恢复目标）
var base_move_speed_multiplier := DEFAULT_MOVE_SPEED_MULTIPULIER
## 马拉松大赛缝隙气流的移速倍率（房间逐帧维护，1.0 为不受影响）
var air_current_multiplier: float = 1.0

# ——— 射速倍率（双层设计） ———
## 普通射速 Buff (RAPID 道具使用，优先级低于形态覆盖)
var rapid_fire_rate_multiplier: float = DEFAULT_FIRE_RATE_MULTIPULIER
## 形态自带射速倍率 (ARMED/SPIRAL 时使用，优先级高于 rapid)
var form_fire_rate_multiplier: float = DEFAULT_FIRE_RATE_MULTIPULIER

# ——— 形态 & 弹幕模式 ———
## 当前形态: NORMAL(普通) / ARMED(浮游炮)
var currunt_form_mode: int = PickupConfig.PlayFormMode.NORMAL
## 当前射击模式: NORMAL(方向键八向) / SPIRAL(自动螺旋)
var currunt_shot_pattern: int = PickupConfig.ShotPattern.NORMAL

# ——— Buff 倒计时 ———
## 移速 Buff 剩余时间（秒），归零后恢复默认移速
var speed_buff_time_left: float = 0.0
## 射速 Buff 剩余时间（秒），归零后恢复默认射速
var rapid_buff_time_left: float = 0.0
## 形态 Buff 剩余时间（秒），归零后恢复普通形态
var form_buff_time_left: float = 0.0
## 螺旋弹幕的当前相位角（弧度），每次发射后递增 15°
var spiral_phase: float = 0.0

# ——— 掉落道具的临时效果层（全部不写入 GameState，与奖励房永久强化分层）———
## 限时伤害加成（+N 伤害，随 damage_buff_time_left 到期）
var temp_damage_bonus: float = 0.0
var damage_buff_time_left: float = 0.0
## 当前子弹穿透层数（随 pierce_buff_time_left 到期）
var bullet_pierce: int = 0
var pierce_buff_time_left: float = 0.0
## 医疗包改为延迟再生：到期才回血，掉落不再提供即时永久收益
var _regen_pending: float = 0.0
var _regen_time_left: float = 0.0
var _regen_transferable: bool = false ## C052：当前待结算医疗来自自己拾取的主包（广域副本不可转交）。
var last_medkit_transfer: Dictionary = {} ## C052：最近一次余量转交 {target, amount, budget}，测试/调试读取。
const MEDKIT_ROLE_ORDER: Array[String] = ["w", "kingslayer", "skull"] ## C052 同缺血量时的稳定角色顺序。

# ——— 脚步运行时状态 ———
var _step_distance: float = 0.0
var _step_cooldown: float = 0.0
var centurion_stun_left: float = 0.0 ## Disables movement and active attacks.
var status: ActorStatus = ActorStatus.new() ## 隐匿/虚弱等通用状态（奖励房效果池，附录 A5）
var _centurion_wave_window: float = 0.0 ## Two wave hits must land within four seconds.
var _centurion_wave_hits: int = 0 ## Window-local wave counter.
const WAVE_PUSH_DISTANCE: float = 8.0 ## 我方被高台冲击波击退的总距离（px）。旧逐帧公式实际推了约 38px（末帧瞬移 24px），现严格等于本值。
const WAVE_PUSH_DURATION: float = 0.26 ## 击退耗时：ease-out 三次减速，起速最快、平滑停住，不再末帧猛跳。
var _wave_push: Vector2 = Vector2.ZERO ## 本次击退的总位移，由 _update_centurion_control 按减速曲线逐帧发放。
var _wave_push_left: float = 0.0 ## 剩余推力时长（秒）。
var _wave_push_duration: float = WAVE_PUSH_DURATION ## 特种敌人的牵引时长由命中效果指定。
var _forced_movement: bool = false ## 强制位移期间暂停主动移动。
var _ground_layer: TileMapLayer = null
## Vector2i -> bool 缓存：避免每一步都读 TileData（换图时 Player 重建，缓存自然失效）
var _cell_step_cache: Dictionary = {}

# ——— 导出变量（可在编辑器 Inspector 面板中调整） ———
## 基础移动速度（像素/秒）
@export var move_speed: float = 120.0
## 基础射击间隔（秒）
@export var fire_interval: float = 0.18
## 子弹生成时距离玩家中心的偏移（像素）
@export var bullet_spawn_distance: float = 18.0


# =============================================================================
# 生命周期
# =============================================================================

## _ready() — 场景加载后调用一次
## 注册到 "player" 组，初始化射击计时器，播放默认动画
func _ready() -> void:
	## 俯视角：默认 GROUNDED 会把上下墙当成地板/天花板处理，贴墙走到墙角时被"地面"吸住卡住。
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	collision_mask |= 16  ## 地面角色始终碰撞高台层。
	add_to_group(&"player")  # 加入 player 组，供 Enemy 等查找
	shooting_timer.one_shot = true  # 单次触发模式
	shooting_timer.wait_time = _get_effective_fire_interval()

	# === 跨地图状态恢复（GameState autoload）===
	# 从 GameState 恢复上一张地图保存的 HP / 护盾（新游戏 player_hp == -1 不覆盖默认值）
	var gs: Node = get_node_or_null("/root/GameState")
	current_hp = get_max_health()
	if gs != null:
		if gs.get("player_hp") != null and float(gs.get("player_hp")) >= 0:
			current_hp = float(gs.get("player_hp"))
		if gs.get("player_shield") != null and float(gs.get("player_shield")) > 0:
			shield_cells = clampf(float(gs.get("player_shield")), 0.0, float(gs.call("get_max_shield_cells", effect_role())))
		hp_changed.emit(current_hp)
		shield_changed.emit(shield_cells)
		# Solo chapter-one rooms restore the same equipment stock as recruited squad rooms.
		restore_role_state(GameState.w_equipment_state)

	if get_parent().get_node_or_null("MainlineSquad") == null:
		apply_collectible_room_shields([self])
	shooting_timer.wait_time = _get_effective_fire_interval()
	_update_animation()
	_update_armed_effect()
	_install_status_visuals()
	# 出生防墙：延迟两帧检查当前位置是否与墙重叠，若重叠则偏移找安全点
	_ensure_safe_spawn()


## 单人和小队共用状态显示，浮游炮跟随身体升降。
func _install_status_visuals() -> void:
	var visuals: Node2D = preload("res://scene/effects/actor_status_visuals.gd").new() as Node2D
	visuals.setup(self, body_sprite, status, _has_visual_stun, _has_visual_slow, armed_effected_sprite)


## 百夫长冲击波的独立晕眩与通用晕眩共用星圈。
func _has_visual_stun() -> bool:
	return centurion_stun_left > 0.0 or status.is_stunned()


## 区分移动减益与单纯浮空锁定，避免浮空同时显示电流。
func _has_visual_slow() -> bool:
	return air_current_multiplier < 1.0 or currrunt_move_speed_multiplier < base_move_speed_multiplier or OPERATOR_FIELDS.slow_multiplier(self) < 1.0


## 出生防墙：出生点若嵌在墙里（地图重设计后位置可能落墙），四周偏移到安全地板
func _ensure_safe_spawn() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	if space == null:
		return
	var circ: CircleShape2D = CircleShape2D.new()
	circ.radius = 6.0
	var q: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	q.shape = circ
	q.transform = Transform2D(0.0, global_position + $CollisionShape2D.position)
	q.collision_mask = 1
	q.collide_with_bodies = true
	q.collide_with_areas = false
	var hits: Array = space.intersect_shape(q, 4)
	if hits.is_empty():
		return
	# 嵌墙：按距离递增在四方向找安全点
	var attempts: Array[Vector2] = []
	var i: int = 1
	while i <= 6:
		attempts.append(Vector2(0, -i * 16))
		attempts.append(Vector2(i * 16, 0))
		attempts.append(Vector2(-i * 16, 0))
		attempts.append(Vector2(0, i * 16))
		i = i + 1
	for offset in attempts:
		var probe_pos: Vector2 = global_position + offset
		var q2: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
		q2.shape = circ
		q2.transform = Transform2D(0.0, probe_pos + $CollisionShape2D.position)
		q2.collision_mask = 1
		q2.collide_with_bodies = true
		q2.collide_with_areas = false
		if space.intersect_shape(q2, 4).is_empty():
			global_position = probe_pos
			print("[Player] 出生防墙：偏移到 %s" % str(probe_pos.round()))
			return


## _physics_process() — 每物理帧调用（60次/秒）
## 玩家每帧的主循环，按顺序执行：
##   1. 更新无敌帧  2. 更新 Buff 倒计时  3. 处理输入
##   4. 移动        5. 射击             6. 更新动画
func _physics_process(delta: float) -> void:
	_update_centurion_control(delta)
	status.update(delta)
	_sync_stealth_alpha()
	_update_time_bombs(delta)
	# === 第一步：更新计时器 ===
	_update_invincibility(delta)
	_update_pickup_effects(delta)

	# === 第二步：读取输入（AI 托管优先，否则键盘→手柄）===
	var move_input: Vector2 = ai_move_input if ai_enabled else Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var shoot_input: Vector2 = ai_shoot_input if ai_enabled else Input.get_vector("shoot_left", "shoot_right", "shoot_up", "shoot_down")
	var gp_move: Vector2 = Input.get_vector("move_left_2", "move_right_2", "move_up_2", "move_down_2")
	var gp_shoot: Vector2 = Input.get_vector("shoot_left_2", "shoot_right_2", "shoot_up_2", "shoot_down_2")
	# 非 AI 时键盘无输入则用手柄
	if not ai_enabled and move_input.length_squared() < 0.001 and shoot_input.length_squared() < 0.001:
		move_input = gp_move
		shoot_input = gp_shoot

	if centurion_stun_left > 0.0 or status.is_stunned():
		move_input = Vector2.ZERO
		shoot_input = Vector2.ZERO

	if preload("res://scene/chapter5/operator_field_effects.gd").airborne(self):
		move_input = Vector2.ZERO

	# === 第三步：移动 ===
	velocity = move_input * _get_effective_move_spped()
	move_and_slide()
	# 脚步必须在移动之后判定，否则脚下的格子会滞后一帧
	_update_footsteps(delta)

	# === 第四步：射击（螺旋模式自动连射，否则按键才射）===
	if currunt_shot_pattern == PickupConfig.ShotPattern.SPIRAL:
		_try_auto_spiral_shoot()
	elif shoot_input != Vector2.ZERO:
		_try_shoot(shoot_input)

	# === 第五步：更新朝向和动画 ===
	_update_facing(move_input, shoot_input)
	_update_animation()
	_update_w_idle(delta, velocity.length_squared() < 1.0)
	_update_armed_effect()


# =============================================================================
# 动画系统
# =============================================================================

## 更新身体动画 — 拼接"形态前缀_朝向后缀"作为动画名
## 例如 ARMED + right = "armed_right"
## 如果对应动画不存在，回退到普通形态的动画
func _update_animation() -> void:
	var animation_name: StringName = StringName("%s_%s" % [_get_animation_prefix(), facing_suffix])
	var idle_name: StringName = StringName("idle_%s" % facing_suffix)
	if velocity.length_squared() < 1.0 and body_sprite.sprite_frames != null and body_sprite.sprite_frames.has_animation(idle_name):
		animation_name = idle_name

	# 回退逻辑：如果当前形态没有该朝向的动画，用普通形态的
	if body_sprite.sprite_frames == null:
		return
	if not body_sprite.sprite_frames.has_animation(animation_name):
		var fallback_animation_name: StringName = StringName("%s_%s" % [NORMMAL_ANTIMATION_PREFIX, facing_suffix])
		if not body_sprite.sprite_frames.has_animation(fallback_animation_name):
			push_warning("Missing animation: %s" % animation_name)
			return
		animation_name = fallback_animation_name

	if body_sprite.animation != animation_name:
		var old_count: int = body_sprite.sprite_frames.get_frame_count(body_sprite.animation) if body_sprite.is_playing() else 0
		var step: float = (float(body_sprite.frame) + body_sprite.frame_progress) / maxf(float(old_count), 1.0)
		body_sprite.play(animation_name)
		if old_count > 0 and velocity.length_squared() >= 1.0:
			var next_count: int = body_sprite.sprite_frames.get_frame_count(animation_name)
			var cursor: float = fmod(step, 1.0) * float(next_count)
			body_sprite.set_frame_and_progress(int(cursor), fmod(cursor, 1.0))
	if velocity.length_squared() < 1.0:
		body_sprite.pause()
		body_sprite.frame = 0
	elif not body_sprite.is_playing():
		body_sprite.play(animation_name)


## W开火时以脚底为轴快速后仰再收回，步相继续推进，停火后恢复衣发轻摆。
func _update_w_idle(delta: float, idle: bool) -> void:
	var kick: float = 0.0
	if _w_recoil_left > 0.0:
		var progress: float = 1.0 - _w_recoil_left / W_RECOIL_SECONDS
		kick = (1.0 - smoothstep(0.08, 1.0, progress)) * (0.55 + 0.45 * smoothstep(0.0, 0.15, progress))
		_w_recoil_left = maxf(0.0, _w_recoil_left - delta)
		idle = false
	_w_idle_clock = fmod(_w_idle_clock + delta, 1.6) if idle else 0.0
	var idle_breath: float = 1.0 + sin(_w_idle_clock * TAU / 1.6) * 0.012 if idle else 1.0
	body_sprite.scale.y = body_sprite.scale.x * (idle_breath - 0.042 * kick)
	body_sprite.rotation = -0.065 * _w_recoil_dir.x * kick
	body_sprite.position = Vector2(0.0, 12.0) - Vector2(0.0, 32.0 * body_sprite.scale.y).rotated(body_sprite.rotation)
	var idle_material: ShaderMaterial = body_sprite.material as ShaderMaterial
	if idle_material != null:
		idle_material.set_shader_parameter("idle_sway_enabled", idle)
		idle_material.set_shader_parameter("idle_sway_phase", _w_idle_clock * TAU / 1.6)


## 更新朝向 — 螺旋模式跟随移动方向，普通模式射击方向优先
func _update_facing(move_input: Vector2, shoot_input: Vector2) -> void:
	# 螺旋模式：朝移动方向转
	if currunt_shot_pattern == PickupConfig.ShotPattern.SPIRAL:
		if move_input != Vector2.ZERO:
			facing_suffix = _vector_to_facing_suffix(move_input)
		return

	# 普通模式：射击方向优先
	if shoot_input != Vector2.ZERO:
		facing_suffix = _vector_to_facing_suffix(shoot_input)
	elif move_input != Vector2.ZERO:
		facing_suffix = _vector_to_facing_suffix(move_input)


## 获取当前形态对应的动画前缀
func _get_animation_prefix() -> StringName:
	if currunt_form_mode == PickupConfig.PlayFormMode.ARMED:
		return ARMED_ANIMATION_PREFIX
	return NORMMAL_ANTIMATION_PREFIX


## 更新浮游炮特效精灵 — ARMED 形态显示，NORMAL 形态隐藏
func _update_armed_effect() -> void:
	var is_armed: bool = currunt_form_mode == PickupConfig.PlayFormMode.ARMED

	if not is_armed:
		if armed_effected_sprite.visible:
			armed_effected_sprite.visible = false
		if armed_effected_sprite.is_playing():
			armed_effected_sprite.stop()
		return

	if not armed_effected_sprite.visible:
		armed_effected_sprite.visible = true
	if armed_effected_sprite.is_playing():
		return
	if armed_effected_sprite.sprite_frames == null:
		return

	if armed_effected_sprite.sprite_frames.has_animation(&"weapon"):
		armed_effected_sprite.play(&"weapon")


## 把方向向量转成朝向后缀字符串
## x 轴分量大 → "right" / "left"
## y 轴分量大 → "down" / "up"
func _vector_to_facing_suffix(direction: Vector2) -> StringName:
	if abs(direction.x) >= abs(direction.y):
		return &"right" if direction.x > 0.0 else &"left"
	return &"down" if direction.y > 0.0 else &"up"


# =============================================================================
# 射击系统
# =============================================================================

## 攻击朝向统一吸附至最近45度方向，零输入保持零，不影响移动。
func snap_attack_direction(direction: Vector2) -> Vector2:
	if direction == Vector2.ZERO:
		return Vector2.ZERO
	var angle: float = float(roundi(direction.angle() / (PI / 4.0))) * PI / 4.0
	return Vector2(roundf(cos(angle)), roundf(sin(angle))).normalized()

## 尝试按输入方向射击（受射击计时器冷却限制）
func _try_shoot(shoot_input: Vector2) -> void:
	if centurion_stun_left > 0.0 or status.is_stunned():
		return
	shoot_input = snap_attack_direction(shoot_input)
	# 还在冷却中，不能射
	if shooting_timer.time_left > 0.0:
		return
	if shoot_input == Vector2.ZERO:
		return

	# 成功射出子弹 → 启动冷却计时器
	if _fire_bullets(shoot_input):
		shooting_timer.start(_get_effective_fire_interval())
		CollectibleCombat.on_basic_attack(self, shoot_input)


## 发射子弹 — 螺旋模式四个正交方向各一发，普通模式单发
func _fire_bullets(base_direction: Vector2) -> bool:
	## 惊喜IV限制普通枪击；限时浮游炮独立开火，避免成功拾取后只倒计时却没有弹幕。
	if currunt_shot_pattern != PickupConfig.ShotPattern.SPIRAL and effect_role() == "w" and GameState.get_role_series_stat("w", "surprise", "box_blocks_gun") > 0.0:
		for node: Node in get_tree().get_nodes_in_group(&"w_time_bomb"):
			if node.get("source") == self and not node.is_queued_for_deletion():
				return false
	if currunt_shot_pattern == PickupConfig.ShotPattern.SPIRAL:
		var any_fired: bool = false
		for index: int in range(4):
			# 每个方向必须实际调用，不能用短路or跳过后续生成。
			var spoke: Vector2 = base_direction.rotated(float(index) * PI / 2.0)
			var spawned: bool = _spawn_bullet(spoke)
			any_fired = spawned or any_fired
			if spawned:
				COMBAT_FEEDBACK.release(self, spoke, 0, true, false, global_position + spoke * bullet_spawn_distance)
		if any_fired:
			_play_player_shoot_sfx()
		return any_fired
	var fired: bool = _spawn_bullet(base_direction)
	if fired:
		_w_recoil_left = W_RECOIL_SECONDS
		_w_recoil_dir = base_direction.normalized()
		COMBAT_FEEDBACK.release(self, _w_recoil_dir, 0, true, false, _w_muzzle(_w_recoil_dir))
		_play_player_shoot_sfx()
	return fired


## W四向图集的枪口坐标相对128格中心。斜射沿当前侧身的枪管出光，弹体仍沿原射线生成。
func _w_muzzle(direction: Vector2) -> Vector2:
	var point: Vector2
	match _vector_to_facing_suffix(direction):
		&"right":
			point = Vector2(28, 5)
		&"left":
			point = Vector2(-27, 5)
		&"down":
			point = Vector2(4, 9)
		_:
			## 背向时枪口被角色遮住，火光从头顶外侧露出。
			point = Vector2(-4, -31)
	return body_sprite.to_global(point + body_sprite.offset)


## 玩家射击音效默认关闭（高射速下过吵）；开关在 AudioManager 里一键恢复。
func _play_player_shoot_sfx() -> void:
	if not AudioManager.PLAYER_SHOOT_SFX_ENABLED:
		return
	_play_sfx(AudioManager.SFX_SHOOT, -10.0)


## 播放一次性音效（AudioManager autoload）
func _play_sfx(sfx: AudioStream, volume_db: float = -4.0) -> void:
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_sfx"):
		audio.call("play_sfx", sfx, volume_db)


## 生成一颗子弹实例 — 从子弹场景实例化，设置方向和位置
func _spawn_bullet(shoot_direction: Vector2) -> bool:
	shoot_direction = shoot_direction.normalized() if currunt_shot_pattern == PickupConfig.ShotPattern.SPIRAL else snap_attack_direction(shoot_direction)
	if shoot_direction == Vector2.ZERO:
		return false
	if effect_role() == "w" and GameState.get_effect_level("w", "w_wacky_gun") > 0:
		return preload("res://scene/combat/w_random_projectiles.gd").fire(self, shoot_direction, GameState.get_damage_bonus("w") + float(temp_damage_bonus) + w_vigor_basic_damage(), bullet_spawn_distance) != null
	var bullet: Bullet = BULLET_SECNE.instantiate() as Bullet
	if bullet == null:
		return false
	bullet.top_level = true  # 脱离父节点变换，在世界坐标中独立飞行
	bullet.set_damage_source(self)
	if effect_role() == "w":
		bullet.set_meta(&"w_basic_projectile", true)
	bullet.damage = 1.0 + GameState.get_damage_bonus("w") + float(temp_damage_bonus) + w_vigor_basic_damage()
	bullet.pierce_remaining = bullet_pierce
	bullet.setup(shoot_direction)
	var spawn_parent: Node = get_tree().current_scene
	if spawn_parent == null:
		return false
	spawn_parent.add_child(bullet)
	bullet.launch_from(global_position, global_position + shoot_direction.normalized() * bullet_spawn_distance)
	return true


## 螺旋模式自动射击 — 每次发射后旋转相位角 15°
func _try_auto_spiral_shoot() -> void:
	if centurion_stun_left > 0.0 or status.is_stunned():
		return
	if shooting_timer.time_left > 0.0:
		return
	var spiral_direction: Vector2 = Vector2.RIGHT.rotated(spiral_phase)
	var has_spawned_bullet: bool = _fire_bullets(spiral_direction)
	if has_spawned_bullet:
		spiral_phase = wrap(spiral_phase + SPIRAL_PHASE_STEP, 0.0, TAU)
		shooting_timer.start(_get_effective_fire_interval())
		CollectibleCombat.on_basic_attack(self, spiral_direction)


# =============================================================================
# 伤害处理
# =============================================================================

## 攻击来源作用域：同步转交虚拟受伤入口，保证荆棘只反击本次施害者。
## 危机等级只缩放这里进入的敌方攻击并向下取半点；最终扣血盾前另行取整。
func receive_attack(amount: float, damage_kind: StringName, attacker: Node = null) -> void:
	var previous: WeakRef = _incoming_attacker
	_incoming_attacker = weakref(attacker) if is_instance_valid(attacker) else null
	take_damage(CrisisLevel.enemy_damage(amount), damage_kind)
	_incoming_attacker = previous


## 只在扣血或扣盾成立后读取本击来源，分担和环境伤害没有方向。
func _show_party_hit(shielded: bool, broke_shield: bool, damage_kind: StringName, lethal: bool = false) -> void:
	var attacker: Node2D = _incoming_attacker.get_ref() as Node2D if _incoming_attacker != null else null
	var direction: Vector2 = global_position.direction_to(attacker.global_position) if is_instance_valid(attacker) else Vector2.ZERO
	COMBAT_FEEDBACK.hit(self, direction, true, shielded, broke_shield, lethal, false, damage_kind == &"explosion")


## 公开接口 — 被 Enemy 等外部调用，承受 amount 点伤害
## 无敌帧期间直接跳过；HP 归零触发 _die()
func take_damage(amount: float, damage_kind: StringName = &"direct") -> void:
	if damage_kind == &"explosion":
		amount = maxf(0.0, amount - GameState.explosion_resistance)
		# 专家（W 专属）：受到的爆炸伤害上限（I 1 点 / II 0.5 点 / III 0 点，0 即完全免疫）
		if GameState.has_effect(effect_role(), "expert"):
			amount = minf(amount, GameState.get_effect_stat(effect_role(), "explosion_cap"))
	if dev_invincible:
		return
	if is_invincible or collectible_switch_protected:
		return
	if amount <= 0:
		return
	if damage_kind == &"spell":
		amount = CombatRules.damage_after_magic_resistance(amount, get_magic_resistance())
		amount *= 1.0 + GameState.collectible_stat("arts_damage_taken_bonus", effect_role())
	else:
		amount = maxf(0.5, amount - get_defense())
	if amount <= 0.0:
		return
	## 安洁莉娜领域：防御/法抗结算后、护盾前固定+0.5；零伤害与无敌已在上面返回
	amount += OPERATOR_FIELDS.damage_bonus(self)
	amount = preload("res://scene/combat/w_box_effects.gd").redirect(self, amount)
	if amount <= 0.0:
		_start_invincibility()
		return
	# 隐匿在受伤瞬间解除；伏击III 的"抵消这次伤害"读取返回值（P3 接入）
	status.break_stealth()
	amount = CollectibleCombat.reduce_first_blast(self, amount, damage_kind)
	if amount <= 0.0:
		_start_invincibility()
		return
	amount = CombatRules.floor_party_damage(amount)
	if amount <= 0.0:
		return
	# 护盾是伤害池：1 格吸收 1 点（防御已先结算）；溢出部分才进生命值
	var had_shield: bool = shield_cells > 0.0
	var overflow: float = _absorb_damage_with_shields(amount)
	var broke_shield: bool = had_shield and shield_cells <= 0.0
	if overflow <= 0.0:
		_show_party_hit(true, broke_shield, damage_kind)
		PermanentUnlocks.on_party_damaged(self, damage_kind, broke_shield, 0.0, true)
		_start_invincibility()
		return
	# C005：这一次伤害击破护盾时免疫溢出（护盾本来为 0 则不生效）
	if had_shield and has_guardian():
		_show_party_hit(true, broke_shield, damage_kind)
		PermanentUnlocks.on_party_damaged(self, damage_kind, broke_shield, 0.0, true)
		_start_invincibility()
		return
	current_hp = maxf(current_hp - overflow, 0.0)
	_show_party_hit(false, broke_shield, damage_kind, current_hp <= 0.0)
	PermanentUnlocks.on_party_damaged(self, damage_kind, broke_shield, overflow, current_hp > 0.0)
	hp_changed.emit(current_hp)
	if current_hp <= 0:
		player_died.emit()
		_die()
		return
	_start_invincibility()


## 效果访问统一用这个角色 id（碎骨的 role_id 是 skullshatterer，由 GameState 归一成 skull）。
func effect_role() -> String:
	return GameState.role_of(self)


## 护盾吸收伤害，返回需要进生命值的溢出部分；护盾本来就是 0 时原样返回。
func _absorb_damage_with_shields(amount: float) -> float:
	if shield_cells <= 0.0:
		return amount
	var absorbed: float = minf(shield_cells, amount)
	shield_cells = maxf(0.0, shield_cells - absorbed)
	shield_changed.emit(shield_cells)
	return amount - absorbed


## C005：全队护盾被单次伤害击破时免疫该次溢出，不读取旧角色守护效果。
func has_guardian() -> bool:
	return GameState.has_collectible("C005")

## 隐匿：敌方远程无法选中；近战、爆炸与已经在飞的子弹照常生效（附录 A5）。
func apply_stealth(seconds: float) -> void:
	status.apply_stealth(seconds)


## 敌人索敌读取（Enemy._can_target）；受到伤害时自动解除。
func is_stealthed() -> bool:
	return status.is_stealthed()


## 隐匿期间身体与浮游炮半透明；倒地时恢复不透明。
func _sync_stealth_alpha() -> void:
	var alpha: float = STEALTH_BODY_ALPHA if status.is_stealthed() and get("is_downed") != true else 1.0
	if body_sprite != null:
		body_sprite.modulate.a = alpha
	if armed_effected_sprite != null:
		armed_effected_sprite.modulate.a = alpha


## 启动无敌帧 — 开启闪烁着色器
func _start_invincibility() -> void:
	is_invincible = true
	invincible_time_left = INVINCIBLE_DURATION
	_set_blink_enabled(true)


## 每帧递减无敌时间，到期后关闭无敌和闪烁
func _update_invincibility(delta: float) -> void:
	if not is_invincible:
		return
	invincible_time_left = maxf(invincible_time_left - delta, 0.0)
	if invincible_time_left <= 0.0:
		is_invincible = false
		_set_blink_enabled(false)


## 控制身体精灵的闪烁着色器
func _set_blink_enabled(enabled: bool) -> void:
	var material: ShaderMaterial = body_sprite.material as ShaderMaterial
	if material != null:
		material.set_shader_parameter(BLINK_ENABLED_SHADER_PARAMETER, enabled)


## 玩家死亡 — 关闭物理处理，播放死亡动画
func _die() -> void:
	_w_recoil_left = 0.0
	_update_w_idle(0.0, false)
	set_physics_process(false)
	status.clear()
	_step_distance = 0.0
	_play_sfx(AudioManager.SFX_PLAYER_DEAD, -4.0)
	if body_sprite.sprite_frames != null and body_sprite.sprite_frames.has_animation(&"death"):
		body_sprite.play(&"death")


# =============================================================================
# 道具处理（核心系统）
# =============================================================================

## apply_pickup() — 应用道具效果
## 由 Pickup 拾取时调用，根据 config 内容修改玩家属性
## 返回 true 表示成功应用了效果
##
## 四种效果可以叠加（一个道具可能同时有多个效果）：
##   1. 移速 Buff — config.move_speed_multiplier != 1.0 时覆盖
##   2. 射速 Buff — 有独立射速覆盖且不在形态切换时生效
##   3. 形态切换 — 同时修改 form_mode、shot_pattern、form_fire_rate
##   4. Shield  — grants shield cells up to MAX_SHIELD_CELLS
func apply_pickup(config: PickupConfig) -> bool:
	if config == null:
		return false
	config = CollectibleCatalog.enhance_pickup(config)

	if config.pickup_type == PickupConfig.PickupType.REINFORCEMENT_BEACON:
		if not can_apply_support_pickup(config):
			return false
		var battle: Node = get_tree().current_scene.get_node_or_null("WaveSpawner")
		if not bool(battle.call("request_emergency_reinforcements", true)):
			return false
		_publish_pickup_notice(config, "召唤一轮援军")
		return true
	if config.pickup_type == PickupConfig.PickupType.TACTICAL_BATTERY:
		if not can_apply_support_pickup(config) or not restore_one_skill_charge():
			return false
		var restored: int = 1
		for index: int in range(int(CollectibleCatalog.owned_parameter("C057", "battery_extra_charges"))):
			if restore_one_skill_charge():
				restored += 1
		_publish_pickup_notice(config, "自身技能+%d格" % restored)
		return true
	if config.pickup_type >= PickupConfig.PickupType.ALLY_SHIELD:
		var supported: bool = _apply_support_pickup(config)
		return supported
	var applied: bool = false
	var effects: Array[String] = []
	# 医疗包改为延迟再生：拾取后 duration 秒才回血，掉落不再提供即时永久收益
	if config.heal_amount > 0 and config.duration > 0.0:
		var shared_copy: bool = config.has_meta(&"wide_shared")
		## C052：持有时纯医疗包只在自身缺血或96px内有可转交队友时领取，否则地上医疗不消耗。
		if not shared_copy and config.pickup_type == PickupConfig.PickupType.MEDKIT and GameState.has_collectible("C052") and not medkit_pickup_useful():
			return false
		## 来源身份随 max 合并：更大的包决定能否转交，同值时主包优先；广域副本永不成为可转交主包。
		if config.heal_amount > _regen_pending:
			_regen_transferable = not shared_copy
		elif is_equal_approx(config.heal_amount, _regen_pending):
			_regen_transferable = _regen_transferable or not shared_copy
		_regen_pending = maxf(_regen_pending, config.heal_amount)
		_regen_time_left = minf(_regen_time_left, config.duration) if _regen_time_left > 0.0 else config.duration
		effects.append("%.1f秒后恢复%.1f生命" % [config.duration, _regen_pending])
		applied = true
	var should_refresh_shooting_timer: bool = false
	var buff_duration: float = maxf(config.duration, 0.0)
	# 是否包含形态或弹幕切换
	var has_form_override: bool = (
		config.player_form_mode != PickupConfig.PlayFormMode.NORMAL
		or config.shot_pattern != PickupConfig.ShotPattern.NORMAL
	)
	# 是否有独立的射速倍率覆盖（不等于默认值）
	var has_fire_rate_override: bool = not is_equal_approx(
		config.fire_rate_multiplier,
		DEFAULT_FIRE_RATE_MULTIPULIER
	)

	# --- 效果1：移速 Buff ---
	if not is_equal_approx(config.move_speed_multiplier, 1.0):
		currrunt_move_speed_multiplier = base_move_speed_multiplier * maxf(config.move_speed_multiplier, 0.01)
		speed_buff_time_left = buff_duration * (CollectibleCatalog.party_slow_duration_scale() if config.move_speed_multiplier < 1.0 else 1.0)
		effects.append("移速×%.1f（%.1f秒）" % [currrunt_move_speed_multiplier / base_move_speed_multiplier, speed_buff_time_left])
		applied = true

	# --- 效果2：射速 Buff（不与形态覆盖同时生效）---
	if has_fire_rate_override and not has_form_override:
		rapid_fire_rate_multiplier = config.fire_rate_multiplier
		rapid_buff_time_left = buff_duration
		effects.append("射速×%.2f（%.1f秒）" % [rapid_fire_rate_multiplier / DEFAULT_FIRE_RATE_MULTIPULIER, buff_duration])
		should_refresh_shooting_timer = true
		applied = true

	# --- 效果3：形态切换 ---
	if has_form_override:
		currunt_form_mode = config.player_form_mode
		currunt_shot_pattern = config.shot_pattern
		form_fire_rate_multiplier = (
			config.fire_rate_multiplier if has_fire_rate_override else DEFAULT_FIRE_RATE_MULTIPULIER)
		form_buff_time_left = buff_duration
		spiral_phase = 0.0
		effects.append("浮游炮＋自动螺旋弹幕（%.1f秒）" % buff_duration)
		should_refresh_shooting_timer = true
		applied = true

	# --- Effect 4: Shield cells（1 格 = 1 点伤害池）---
	if config.shield_cells > 0 and shield_cells < float(GameState.get_max_shield_cells(effect_role())):
		var shield_before: float = shield_cells
		shield_cells = minf(shield_cells + float(config.shield_cells), float(GameState.get_max_shield_cells(effect_role())))
		shield_changed.emit(shield_cells)
		effects.append("护盾+%.1f" % (shield_cells - shield_before))
		applied = true

	# --- 效果5：限时伤害（掉落全部临时化，不再写 GameState.damage_bonus）---
	if config.temp_damage_bonus > 0:
		temp_damage_bonus = maxf(temp_damage_bonus, config.temp_damage_bonus)
		damage_buff_time_left = maxf(damage_buff_time_left, buff_duration)
		effects.append("弹丸伤害+%.1f（%.1f秒）" % [temp_damage_bonus, damage_buff_time_left])
		applied = true

	# --- 效果6：穿透弹（一发额外穿透 N 个敌人）---
	if config.pierce_count > 0:
		bullet_pierce = maxi(bullet_pierce, config.pierce_count)
		pierce_buff_time_left = maxf(pierce_buff_time_left, buff_duration)
		effects.append("弹丸额外穿透%d人（%.1f秒）" % [bullet_pierce, pierce_buff_time_left])
		applied = true

	# --- 效果7：即时冲击波（拾取瞬间结算，不进倒计时）---
	if _apply_shockwave(config):
		effects.append("对周围敌人造成%.1f伤害" % config.shockwave_damage)
		applied = true

	# --- 效果8：滞缓力场（生成独立节点，随节点自身倒计时销毁）---
	if config.slow_field_radius > 0.0 and config.slow_field_duration > 0.0:
		_spawn_slow_field(config)
		effects.append("周围敌人移速降低%.0f%%（%.1f秒）" % [(1.0 - config.slow_field_multiplier) * 100.0, config.slow_field_duration])
		applied = true

	# 如果射速相关参数变化了，刷新射击计时器
	if should_refresh_shooting_timer:
		_refresh_shooting_timer_wait_time()

	if applied:
		_publish_pickup_notice(config, "；".join(effects))
	return applied


## 角色名字用于实际效果提示，单人默认也是W。
func get_pickup_actor_name() -> String:
	var actor_name: Variant = get("display_name")
	return str(actor_name) if actor_name != null else "W"


## 保留角色信号给剧情监听；共享UI统一显示所有成员的成功结算。
func _publish_pickup_notice(config: PickupConfig, effect: String, recipients: Array[Player] = []) -> void:
	var message: String = "%s：%s，%s" % [get_pickup_actor_name(), config.display_name, effect]
	var scene: Node = get_tree().current_scene
	var ui: Node = scene.get_node_or_null("UI") if scene != null else null
	var has_icons: bool = ui != null and ui.has_method("show_pickup_icons") and config.icon_texture != null
	if has_icons:
		if recipients.is_empty():
			recipients.append(self)
		ui.call("show_pickup_icons", config, recipients, message)
	pickup_received.emit(message)
	if has_icons:
		return
	if ui != null and ui.has_method("show_pickup_notice"):
		ui.call("show_pickup_notice", message)
	elif scene != null and scene.has_method("_show_notice"):
		scene.call("_show_notice", message)


## 即时冲击波：半径内敌人立刻受伤（用 enemy 组 + 距离，不依赖 Area2D 图层配置）
func _apply_shockwave(config: PickupConfig) -> bool:
	if config.shockwave_radius <= 0.0 or config.shockwave_damage <= 0:
		return false
	var radius: float = config.shockwave_radius * CollectibleCatalog.explosion_radius_scale() ## C026 我方爆炸半径
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead:
			continue
		if global_position.distance_to(enemy.global_position) > radius:
			continue
		enemy._take_damage(config.shockwave_damage, self, &"explosion")
	_spawn_shockwave_visual(radius)
	# 即时道具释放成功即消耗，空场不能反复捡起制造冲击波。
	return true


## 冲击波视觉：用独立的青蓝扩张环节点，与爆炸帧（橙、实心、贴图动画）彻底区分
func _spawn_shockwave_visual(radius: float) -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var fx: Node2D = SHOCKWAVE_FX_SCRIPT.new() as Node2D
	if fx == null:
		return
	fx.set("config", SHOCKWAVE_FX_CONFIG)
	fx.set("radius", radius)
	scene.add_child(fx)
	fx.global_position = global_position


## 生成滞缓力场：挂在当前场景根（不跟随玩家），由自身倒计时销毁
func _spawn_slow_field(config: PickupConfig) -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var field: Node2D = SLOW_FIELD_SCRIPT.new() as Node2D
	if field == null:
		return
	field.set("slow_multiplier", config.slow_field_multiplier)
	field.set("radius", config.slow_field_radius)
	field.set("duration", config.slow_field_duration)
	scene.add_child(field)
	field.global_position = global_position


# =============================================================================
# 脚步声（只在特殊地板触发）
# =============================================================================

## 特殊地板脚步声：按"走过的距离"触发（绝不每帧播），并做间隔节流。
## 用位移而不是 velocity 判定，贴墙蹭时位移为 0 不会踩出"原地踏步"。
func _update_footsteps(delta: float) -> void:
	if _step_cooldown > 0.0:
		_step_cooldown = maxf(_step_cooldown - delta, 0.0)
	if velocity.length_squared() < 1.0:
		_step_distance = 0.0
		return
	if not _is_on_special_floor():
		_step_distance = 0.0
		return
	_step_distance += velocity.length() * delta
	if _step_distance < STEP_DISTANCE or _step_cooldown > 0.0:
		return
	_step_distance = 0.0
	_step_cooldown = STEP_MIN_INTERVAL
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_footstep"):
		audio.call("play_footstep", -16.0, randf_range(0.92, 1.08))


## 脚下是否特殊地板：(source_id, atlas_coords) 白名单，结果按格缓存。
## 第一层各图没有这些瓦片，所以脚步声天然只出现在第二层工业区。
func _is_on_special_floor() -> bool:
	var layer: TileMapLayer = _get_ground_layer()
	if layer == null:
		return false
	var feet: Vector2 = global_position + Vector2(0.0, FOOT_OFFSET_Y)
	var cell: Vector2i = layer.local_to_map(layer.to_local(feet))
	if _cell_step_cache.has(cell):
		return bool(_cell_step_cache[cell])
	var on_special: bool = false
	if layer.get_cell_source_id(cell) == FOOTSTEP_SOURCE_ID:
		on_special = FOOTSTEP_ATLAS.has(layer.get_cell_atlas_coords(cell))
	_cell_step_cache[cell] = on_special
	return on_special


## 地面层查找（关卡根直挂 GroundTileMapLayer；找不到本局就没有特殊地板）
func _get_ground_layer() -> TileMapLayer:
	if _ground_layer != null and is_instance_valid(_ground_layer):
		return _ground_layer
	var scene: Node = get_tree().current_scene
	if scene == null:
		return null
	_ground_layer = scene.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	return _ground_layer


# =============================================================================
# Buff 计时管理
# =============================================================================

## _update_pickup_effects() — 每帧递减所有 Buff 倒计时
## 到期后恢复对应属性的默认值
##
## 三个独立分支互不干扰：
##   speed — 移速到期 → 恢复到 base_move_speed_multiplier
##   rapid — 射速到期 → 恢复 DEFAULT_FIRE_RATE_MULTIPULIER
##   form  — 形态到期 → 恢复 NORMAL + NORMAL，停止螺旋弹幕
func _update_pickup_effects(delta: float) -> void:
	_collect_extended_pickups()
	# --- 移速 Buff ---
	if speed_buff_time_left > 0.0:
		speed_buff_time_left = maxf(speed_buff_time_left - delta, 0.0)
		if speed_buff_time_left <= 0.0:
			currrunt_move_speed_multiplier = base_move_speed_multiplier

	# --- 速射 Buff ---
	if rapid_buff_time_left > 0.0:
		rapid_buff_time_left = maxf(rapid_buff_time_left - delta, 0.0)
		if rapid_buff_time_left <= 0.0:
			rapid_fire_rate_multiplier = DEFAULT_FIRE_RATE_MULTIPULIER
			_refresh_shooting_timer_wait_time()

	# --- 形态 Buff ---
	if form_buff_time_left > 0.0:
		form_buff_time_left = maxf(form_buff_time_left - delta, 0.0)
		if form_buff_time_left <= 0.0:
			currunt_form_mode = PickupConfig.PlayFormMode.NORMAL
			currunt_shot_pattern = PickupConfig.ShotPattern.NORMAL
			form_fire_rate_multiplier = DEFAULT_FIRE_RATE_MULTIPULIER
			spiral_phase = 0.0
			if shooting_timer.time_left > 0.0:
				shooting_timer.stop()
			shooting_timer.wait_time = _get_effective_fire_interval()

	# --- 限时伤害（掉落层，到期归零）---
	if damage_buff_time_left > 0.0:
		damage_buff_time_left = maxf(damage_buff_time_left - delta, 0.0)
		if damage_buff_time_left <= 0.0:
			temp_damage_bonus = 0

	# --- 穿透弹（到期收回穿透层数）---
	if pierce_buff_time_left > 0.0:
		pierce_buff_time_left = maxf(pierce_buff_time_left - delta, 0.0)
		if pierce_buff_time_left <= 0.0:
			bullet_pierce = 0

	# --- 医疗再生（医疗包改为延迟结算，不再即时回血）---
	if _regen_time_left > 0.0:
		_regen_time_left = maxf(_regen_time_left - delta, 0.0)
		if _regen_time_left <= 0.0 and _regen_pending > 0:
			## C052：主预算 B 只计算一次加成；自疗用掉的部分之外，余量在帧末转交（同来源广域副本先结算）。
			var transferable: bool = _regen_transferable and can_receive_healing()
			var budget: float = GameState.collectible_heal_amount(_regen_pending, true)
			var restored: float = receive_healing(_regen_pending)
			if restored > 0.0:
				var audio: Node = get_node_or_null("/root/AudioManager")
				if audio != null and audio.has_method("play_sfx"):
					audio.call("play_sfx", AudioManager.SFX_POWERUP, -8.0)
			if transferable and budget - restored > 0.0001 and CollectibleCatalog.medkit_overflow_radius() > 0.0:
				_settle_medkit_overflow.call_deferred(budget - restored, budget)
			_regen_pending = 0
			_regen_transferable = false


# =============================================================================
# 属性计算（所有"有效值"的计算都集中在这里）
# =============================================================================

## 有效移动速度 = 基础速度 × 当前移速倍率 × 气流 × C071冲锋 × 轻装（技能未满时提高）
func _get_effective_move_spped() -> float:
	if is_being_displaced():
		return 0.0
	return move_speed * currrunt_move_speed_multiplier * air_current_multiplier * CollectibleCombat.forward_multiplier(self) * (1.0 + GameState.get_speed_bonus(effect_role())) * light_foot_multiplier() * CollectibleCatalog.normal_move_multiplier() * OPERATOR_FIELDS.move_multiplier(self) * (1.0 + w_room_kill_bonus())


## 轻装：技能储存未满时移速小幅提高；未获得该效果时恒为 1.0（旧行为不变）。
func light_foot_multiplier() -> float:
	var bonus: float = GameState.get_role_series_stat(effect_role(), "lightfoot", "move_speed_bonus")
	if bonus <= 0.0:
		return 1.0
	var stock: Variant = get("bomb_cells")
	if stock == null:
		return 1.0
	if int(stock) >= GameState.get_skill_capacity(effect_role()):
		return 1.0
	return 1.0 + bonus


## 有效射击间隔 = 基础间隔 ÷ 射速倍率（最小 0.01 防止除零）
func _get_effective_fire_interval() -> float:
	var fixation: float = GameState.get_role_series_stat("w", "fixation", "fixation_fire_bonus") if effect_role() == "w" and w_fixation_target() != null else 0.0
	var stealth_scale: float = _stealth_fire_rate_scale()
	return fire_interval / maxf(_get_effective_fire_rate_mutiplier() * stealth_scale * (1.0 + GameState.get_fire_bonus(effect_role()) + fixation + w_vigor_fire_bonus() + w_room_kill_bonus() + CollectibleCombat.full_shield_attack_speed(self)), 0.01)


## 奇袭：隐匿期间攻速按效果表缩放（0.85）；未持有该系列或已移除其负面时为1.0。
## 数值与净化状态都走 GameState，战斗脚本不另抄一份常数；解除隐匿即恢复。
func _stealth_fire_rate_scale() -> float:
	if effect_role() != "w" or not is_stealthed():
		return 1.0
	var scale: float = GameState.get_role_series_stat("w", "sneak_shot", "stealth_fire_rate_scale")
	## 未持有该系列时读取结果为0，按无代价处理，避免把射速乘成0。
	return scale if scale > 0.0 else 1.0


## 获取当前有效射速倍率（优先级：形态覆盖 > 速射 Buff）
## W 的大招（状态强化：浮游炮＋自动螺旋弹幕）在这套倍率上再降 25%（用户要求）。
func _get_effective_fire_rate_mutiplier() -> float:
	if _has_active_form_override():
		var form_rate: float = form_fire_rate_multiplier
		if currunt_shot_pattern == PickupConfig.ShotPattern.SPIRAL:
			form_rate *= SPIRAL_FIRE_RATE_SCALE
		return maxf(form_rate, 0.01)
	return maxf(rapid_fire_rate_multiplier, 0.01)


## 是否处于形态或弹幕覆盖状态（非 NORMAL）
func _has_active_form_override() -> bool:
	return (
		currunt_form_mode != PickupConfig.PlayFormMode.NORMAL
		or currunt_shot_pattern != PickupConfig.ShotPattern.NORMAL
	)


## 刷新射击计时器的间隔时间
## 如果当前剩余冷却 > 新间隔，直接重启计时器
func _refresh_shooting_timer_wait_time() -> void:
	var new_interval: float = _get_effective_fire_interval()
	shooting_timer.wait_time = new_interval
	if shooting_timer.is_stopped():
		return
	if shooting_timer.time_left > new_interval:
		shooting_timer.start(new_interval)


## 预测未来短窗口可输出伤害：依据武器、CD、距离/接近时间和墙视线。
func estimate_threat_damage(target: Vector2, window: float) -> float:
	if current_hp <= 0 or window <= 0.0 or not is_inside_tree():
		return 0.0
	var role: Variant = get("role_id")
	if role == null or str(role) != "kingslayer":
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, target, 1)
		if not get_world_2d().direct_space_state.intersect_ray(query).is_empty():
			return 0.0
	var distance: float = global_position.distance_to(target)
	if role != null and str(role) == "kingslayer":
		var boosted: bool = float(get("sprint_time_left")) > 0.0
		var reach: float = float(call("get_attack_radius")) if has_method("get_attack_radius") else (float(get("sprint_range")) if boosted else float(get("melee_range")))
		var hit_damage: float = float(call("get_attack_damage")) if has_method("get_attack_damage") else (int(get("sprint_damage")) if boosted else int(get("melee_damage"))) + temp_damage_bonus
		var speed: float = _get_effective_move_spped() * (float(get("sprint_speed_multiplier")) if boosted else float(get("normal_speed_multiplier")))
		var approach: float = maxf(0.0, distance - reach) / maxf(speed, 1.0)
		var ready: float = maxf(approach, float(get("_attack_cooldown"))) + 0.14
		if ready > window:
			return 0.0
		var interval: float = float(call("get_attack_interval")) if has_method("get_attack_interval") else float(get("melee_interval"))
		var attacks: float = 1.0 + floorf((window - ready) / maxf(interval, 0.05))
		return attacks * float(hit_damage)
	## 子弹实际320px/s、2秒存活；跨墙或射程外不会凭空算威胁。
	if distance > 640.0:
		return 0.0
	var ready: float = shooting_timer.time_left + distance / 320.0
	if ready > window:
		return 0.0
	var attacks: float = 1.0 + floorf((window - ready) / maxf(_get_effective_fire_interval(), 0.05))
	return attacks * (1.0 + GameState.get_damage_bonus("w") + float(temp_damage_bonus))

## 默认角色无防御；奖励房"防御"系列按角色加在这里（0.5 步进，所以返回 float）。
## C027 非主控惩罚直接减去，允许负防御（受伤结算 amount - defense 自然放大）。
func get_defense() -> float:
	return GameState.get_defense_bonus(effect_role()) - GameState.collectible_defense_penalty(effect_role())


## 开口帆布包扩大主控的有效拾取边缘，实际领取仍走接触优先与去重。
func _collect_extended_pickups() -> void:
	var scale_bonus: float = pickup_reach_scale()
	if scale_bonus <= 1.0 or current_hp <= 0.0 or get("is_downed") == true:
		return
	var shape_node: CollisionShape2D = $CollisionShape2D
	var body_shape: CircleShape2D = shape_node.shape as CircleShape2D
	if body_shape == null or shape_node.disabled:
		return
	var body_radius: float = body_shape.radius * absf(shape_node.global_scale.x)
	for node: Node in get_tree().get_nodes_in_group(&"pickup"):
		if node.has_method("try_collect_extended"):
			node.call("try_collect_extended", self, shape_node.global_position, body_radius, scale_bonus)

## 载具、高台或效果扩大的独立拾取入口可共用主控倍率。
func pickup_reach_scale() -> float:
	if not CollectibleCatalog.has_owned("C077") or not CollectibleCombat.is_controlled_member(self):
		return 1.0
	return 1.0 + CollectibleCatalog.owned_parameter("C077", "pickup_reach_bonus")

## 护盾上限因藏品降低时把当前护盾截到新上限；不补满、不改生命。
func clamp_shield_to_capacity() -> void:
	var maximum: float = float(GameState.get_max_shield_cells(effect_role()))
	if shield_cells > maximum:
		shield_cells = maximum
		shield_changed.emit(shield_cells)


## C021：缩短当前正在充能的主动技能（W 小丑盒子一格），返回实际缩短秒数；满格或未解锁时为 0。
func reduce_skill_cooldown(seconds: float) -> float:
	if seconds <= 0.0 or not GameState.w_bomb_unlocked:
		return 0.0
	if get("role_id") != null and str(get("role_id")) != "w":
		return 0.0
	if bomb_cells >= GameState.get_skill_capacity("w") or bomb_recharge_left <= 0.0:
		return 0.0
	var reduced: float = minf(seconds, bomb_recharge_left)
	bomb_recharge_left -= reduced
	return reduced


## 三名角色共用每角色法抗访问器；不受物理防御或站台影响。
## 艾雅法拉大火球的法抗降低在此扣减；负值由 damage_after_magic_resistance 按0结算。
func get_magic_resistance() -> float:
	return GameState.get_magic_resistance_bonus(effect_role()) - OPERATOR_FIELDS.resist_penalty(self)

## 净化孤注只解除恢复禁令，仍需真正获得治疗才能恢复正生命。
func last_stand_can_recover() -> bool:
	return has_method("is_last_stand_active") and bool(call("is_last_stand_active")) and GameState.effect_drawbacks_removed("ks_last_stand")

## 所有治疗、护盾与支援拾取共用孤注的恢复限制。
func last_stand_blocks_recovery() -> bool:
	return has_method("is_last_stand_active") and bool(call("is_last_stand_active")) and not GameState.effect_drawbacks_removed("ks_last_stand")

## 已通过治疗恢复正生命时结束零血倒计时，避免稍后无条件强制倒地。
func _finish_last_stand_recovery() -> void:
	if current_hp > 0.0 and last_stand_can_recover():
		set("last_stand_left", 0.0)
		set("last_stand_rescue_penalty", false)

## 医疗恢复使用角色真实生命上限；队伍角色可覆写。
func get_max_health() -> int:
	return MAX_HP + GameState.get_max_health_bonus(effect_role())

## 接受一次治疗事件，统一应用藏品加成并返回实际恢复量；倒地与孤注失控期间无效。
func receive_healing(amount: float, in_combat: bool = true) -> float:
	if amount <= 0.0 or (current_hp <= 0.0 and not last_stand_can_recover()):
		return 0.0
	if get("is_downed") != null and bool(get("is_downed")):
		return 0.0
	if last_stand_blocks_recovery():
		return 0.0
	var healing: float = maxf(0.0, GameState.collectible_heal_amount(amount, in_combat))
	var before: float = current_hp
	current_hp = minf(float(get_max_health()), current_hp + healing)
	var restored: float = maxf(0.0, current_hp - before)
	if restored > 0.0:
		_finish_last_stand_recovery()
		COMBAT_FEEDBACK.restore(self)
		hp_changed.emit(current_hp)
	return restored

## 与 receive_healing 相同的受治保护：死亡、倒地、孤注失控都不能接受治疗。
func can_receive_healing() -> bool:
	if current_hp <= 0.0 and not last_stand_can_recover():
		return false
	if get("is_downed") != null and bool(get("is_downed")):
		return false
	if last_stand_blocks_recovery():
		return false
	return true

## C052 专用：应用已算好加成的治疗量，不再乘加任何治疗增益、不转护盾、不复活，返回实际恢复量。
func apply_computed_healing(amount: float) -> float:
	if amount <= 0.0 or not can_receive_healing():
		return 0.0
	var before: float = current_hp
	current_hp = minf(float(get_max_health()), current_hp + amount)
	var restored: float = maxf(0.0, current_hp - before)
	if restored > 0.0:
		_finish_last_stand_recovery()
		COMBAT_FEEDBACK.restore(self)
		hp_changed.emit(current_hp)
	return restored

## C052：按当前位置与实时缺口选余量接收者——其他三人队员中存活、未倒地、非孤注且真实缺血者，
## 取缺血绝对值最多的一名，同值按固定角色顺序；临时援军不在 squad_member 组内，天然排除。
func medkit_overflow_target() -> Player:
	var radius: float = CollectibleCatalog.medkit_overflow_radius()
	if radius <= 0.0 or not is_inside_tree():
		return null
	var best: Player = null
	var best_missing: float = 0.0
	var best_order: int = 99
	for node: Node in get_tree().get_nodes_in_group(&"squad_member"):
		var ally: Player = node as Player
		if ally == null or ally == self or not ally.can_receive_healing():
			continue
		if global_position.distance_to(ally.global_position) > radius:
			continue
		var missing: float = float(ally.get_max_health()) - ally.current_hp
		if missing <= 0.0001:
			continue
		var order: int = MEDKIT_ROLE_ORDER.find(GameState.role_of(ally))
		if order < 0:
			order = 98
		if best == null or missing > best_missing + 0.0001 or (absf(missing - best_missing) <= 0.0001 and order < best_order):
			best = ally
			best_missing = missing
			best_order = order
	return best

## 纯医疗包是否值得领取：自身缺血，或持有C052且96px内有可转交的缺血队友。
func medkit_pickup_useful() -> bool:
	return current_hp < float(get_max_health()) or medkit_overflow_target() != null

## C052：主包余量在帧末结算——同帧到期的广域副本已先恢复，再按剩余缺口选一人；无人可用则作废，不跨帧保存。
func _settle_medkit_overflow(amount: float, budget: float) -> void:
	last_medkit_transfer = {}
	if not is_inside_tree() or not can_receive_healing():
		return
	var target: Player = medkit_overflow_target()
	if target == null:
		return
	var restored: float = target.apply_computed_healing(amount)
	last_medkit_transfer = {"target": GameState.role_of(target), "amount": restored, "budget": budget}

## 支援排除拾取者与倒地队友；治疗只选择支援半径内的缺血队友。
func _support_targets(config: PickupConfig) -> Array[Player]:
	var result: Array[Player] = []
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		var ally: Player = node as Player
		if ally == null or ally == self or (ally.current_hp <= 0.0 and not ally.last_stand_can_recover()):
			continue
		if ally.get("is_downed") != null and bool(ally.get("is_downed")):
			continue
		if ally.last_stand_blocks_recovery():
			continue
		if config.pickup_type == PickupConfig.PickupType.ALLY_SHIELD:
			if global_position.distance_to(ally.global_position) <= config.support_radius and ally.shield_cells < GameState.get_max_shield_cells(GameState.role_of(ally)):
				result.append(ally)
		elif global_position.distance_to(ally.global_position) <= config.support_radius and ally.current_hp < ally.get_max_health():
			result.append(ally)
	return result

## Preview used by ground pickups and AI to avoid consuming ineffective support.
func can_apply_support_pickup(config: PickupConfig) -> bool:
	if config == null:
		return false
	if config.pickup_type in [PickupConfig.PickupType.REINFORCEMENT_BEACON, PickupConfig.PickupType.TACTICAL_BATTERY]:
		var room: Node = get_tree().current_scene
		if not ReinforcementCatalog.available_in(room) or current_hp <= 0.0 or get("is_downed") == true:
			return false
		if config.pickup_type == PickupConfig.PickupType.TACTICAL_BATTERY:
			return skill_charge_missing()
		var battle: Node = room.get_node_or_null("WaveSpawner")
		return battle != null and battle.has_method("request_emergency_reinforcements") and battle.get("enabled") == true and battle.get("completed") != true
	return config.pickup_type == PickupConfig.PickupType.SILENCE_FIELD or not _support_targets(config).is_empty()

## Apply shared support at collection time; field remains where the collector stood.
func _apply_support_pickup(config: PickupConfig) -> bool:
	if config.pickup_type == PickupConfig.PickupType.SILENCE_FIELD:
		var scene: Node = get_tree().current_scene
		if scene == null:
			return false
		var field: Node2D = load("res://scene/effects/silence_field.gd").new() as Node2D
		field.set("radius", config.support_radius)
		field.set("duration", config.duration)
		field.position = global_position
		scene.add_child(field)
		_publish_pickup_notice(config, "周围敌人无法攻击（%.1f秒）" % config.duration)
		return true
	var allies: Array[Player] = _support_targets(config)
	if allies.is_empty():
		return false
	var effects: Array[String] = []
	if config.pickup_type == PickupConfig.PickupType.ALLY_SHIELD:
		for ally: Player in allies:
			var before: float = ally.shield_cells
			var maximum: float = float(GameState.get_max_shield_cells(GameState.role_of(ally)))
			ally.shield_cells = minf(maximum, before + float(config.get_meta(&"collectible_support_amount", 1.0)))
			ally.shield_changed.emit(ally.shield_cells)
			effects.append("%s护盾+%.1f" % [ally.get_pickup_actor_name(), ally.shield_cells - before])
	else:
		var closest: Player = allies[0]
		for ally: Player in allies:
			var ratio: float = ally.current_hp / float(ally.get_max_health())
			var best_ratio: float = closest.current_hp / float(closest.get_max_health())
			if ratio < best_ratio or (is_equal_approx(ratio, best_ratio) and global_position.distance_squared_to(ally.global_position) < global_position.distance_squared_to(closest.global_position)):
				closest = ally
		var hp_before: float = closest.current_hp
		closest.receive_healing(float(config.get_meta(&"collectible_support_amount", 1.0)))
		effects.append("%s恢复%.1f生命" % [closest.get_pickup_actor_name(), closest.current_hp - hp_before])
		allies = [closest]
	_publish_pickup_notice(config, "；".join(effects), allies)
	return true

## ===== W满储与房间击杀成长 =====
## 只在角色存活且实际技能储存全满时累计，空储或失去效果立即取消。
func _update_w_vigor(delta: float) -> void:
	var hold: float = GameState.get_role_series_stat("w", "vigor", "vigor_seconds")
	if effect_role() != "w" or current_hp <= 0.0 or get("is_downed") == true or hold <= 0.0 or bomb_cells < GameState.get_skill_capacity("w"):
		w_vigor_elapsed = 0.0
		return
	w_vigor_elapsed = minf(hold, w_vigor_elapsed + maxf(delta, 0.0))

## 阈值判定同时检查实时储存，避免扣储至下一帧之间仍保留增益。
func w_vigor_active() -> bool:
	var hold: float = GameState.get_role_series_stat("w", "vigor", "vigor_seconds")
	return effect_role() == "w" and current_hp > 0.0 and get("is_downed") != true and hold > 0.0 and bomb_cells >= GameState.get_skill_capacity("w") and w_vigor_elapsed >= hold

## 射速与面板可共用的满储攻速加成。
func w_vigor_fire_bonus() -> float:
	return GameState.get_role_series_stat("w", "vigor", "vigor_fire_bonus") if w_vigor_active() else 0.0

## III只加普通攻击投射物，不提高盒子、破片与藏品追加伤害。
func w_vigor_basic_damage() -> float:
	return GameState.get_role_series_stat("w", "vigor", "vigor_basic_damage") if w_vigor_active() else 0.0

## 队伍击杀总线向下转发；清单只认本人完成的击杀，同一敌人不重复入账。
func record_w_room_kill(enemy: Node, killer: Node) -> void:
	if effect_role() != "w" or killer != self or not is_instance_valid(enemy):
		return
	var limit: int = int(GameState.get_role_series_stat("w", "checklist", "kill_stack_cap"))
	var identity: int = enemy.get_instance_id()
	if limit <= 0 or _w_counted_kills.has(identity):
		return
	_w_counted_kills[identity] = true
	w_room_kills = mini(limit, w_room_kills + 1)

## 测试重置与新房间初始化共用，不把清单层数写入跨房设备记录。
func reset_w_room_effects() -> void:
	w_room_kills = 0
	_w_counted_kills.clear()
	w_vigor_elapsed = 0.0

## 清单的攻速和移速共用百分比，离开房间时不携带层数。
func w_room_kill_bonus() -> float:
	if effect_role() != "w":
		return 0.0
	var limit: int = int(GameState.get_role_series_stat("w", "checklist", "kill_stack_cap"))
	return float(clampi(w_room_kills, 0, limit)) * GameState.get_role_series_stat("w", "checklist", "kill_stack_bonus")

## Recharge equipment even while downed; human E is ignored by non-W roles and UI captures.
func _update_time_bombs(delta: float) -> void:
	_update_w_vigor(delta)
	_box_swap_left = maxf(0.0, _box_swap_left - delta)
	if get("role_id") != null and str(get("role_id")) != "w":
		return
	if not GameState.w_bomb_unlocked:
		return
	if bomb_cells < GameState.get_skill_capacity("w"):
		bomb_recharge_left -= delta
		if bomb_recharge_left <= 0.0:
			bomb_cells += 1
			bomb_recharge_left = _bomb_recharge_duration() if bomb_cells < GameState.get_skill_capacity("w") else 0.0
	var pressed: bool = Input.is_action_pressed("skill")
	var human_controlled: bool = bool(get("is_controlled")) if get("is_controlled") != null else not ai_enabled
	if pressed and not _bomb_key_held and human_controlled:
		try_place_time_bomb()
	_bomb_key_held = pressed
	## 回收：R 键把最近的、尚未触发的盒子收回来（只在持有效果时占用按键边沿）
	var recall: bool = Input.is_action_pressed("recall")
	if recall and not _recycle_key_held and human_controlled:
		if GameState.get_effect_level("w", "w_shapeshift") > 0:
			try_swap_time_bomb()
		else:
			try_recycle_time_bomb()
	_recycle_key_held = recall


## 换形的公共入口供输入与回归测试共用。
func try_swap_time_bomb() -> bool:
	return preload("res://scene/combat/w_box_effects.gd").swap(self)


## 回收（W，R 键）：把最近的、尚未触发的小丑盒子收回，并返还一格技能储存。
## 没持有该效果 / 附近没有盒子时返回 false；技能储存按上限 clamp（满了也不会超发）。
func try_recycle_time_bomb() -> bool:
	if centurion_stun_left > 0.0 or status.is_stunned():
		return false
	if get("role_id") != null and str(get("role_id")) != "w":
		return false
	if get("is_downed") != null and bool(get("is_downed")):
		return false
	if GameState.get_effect_level("w", "w_shapeshift") > 0:
		return false
	var radius: float = GameState.get_role_series_stat("w", "recycle", "recycle_radius")
	if radius <= 0.0:
		return false
	var nearest: Node2D = null
	var best: float = radius
	for node: Node in get_tree().get_nodes_in_group(&"w_time_bomb"):
		var bomb: Node2D = node as Node2D
		if bomb == null or bomb.is_queued_for_deletion() or bomb.get("source") != self:
			continue
		if bomb.get("_exploded") == true or bomb.get("_finished") == true:
			continue
		var gap: float = global_position.distance_to(bomb.global_position)
		if gap > best:
			continue
		nearest = bomb
		best = gap
	if nearest == null or not bool(nearest.call("try_recycle")):
		return false
	var capacity: int = GameState.get_skill_capacity("w")
	if bomb_cells < capacity:
		bomb_cells += 1
		bomb_recharge_left = _bomb_recharge_duration() if bomb_cells < capacity else 0.0
	GameState.w_equipment_state = capture_role_state()
	return true


## 奇袭（W）：隐匿状态下子弹命中敌人时按概率产生一次小爆炸。
## 概率来自 `w_sneak_shot`（I 15% / II 30%），掷骰用 CombatRules 的确定性 RNG。
func on_bullet_hit_enemy(enemy: Node, point: Vector2) -> void:
	if not is_stealthed() or not is_instance_valid(enemy):
		return
	var chance: float = GameState.get_role_series_stat("w", "sneak_shot", "sneak_shot_chance")
	if chance <= 0.0:
		return
	if CombatRules.rng().randf() >= chance:
		return
	_spawn_sneak_blast(point)


## 生成一次奇袭小爆炸（参数按等级；不占技能储存、不走盒子回执）。
func _spawn_sneak_blast(point: Vector2) -> void:
	var blast: Node2D = SNEAK_BLAST_SCRIPT.new() as Node2D
	blast.set("source", self)
	blast.set("radius", GameState.get_role_series_stat("w", "sneak_shot", "sneak_shot_radius"))
	blast.set("damage", GameState.get_role_series_stat("w", "sneak_shot", "sneak_shot_damage"))
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	scene.add_child(blast)
	blast.global_position = point


## 大奖：小丑盒子爆炸后随机获得一种掉落道具 Buff（池子见 JACKPOT_POOL）。
func _roll_jackpot_config() -> PickupConfig:
	var paths: Array[String] = _jackpot_drop_paths()
	if paths.is_empty():
		return null
	var index: int = CombatRules.rng().randi_range(0, paths.size() - 1)
	return load(paths[index]) as PickupConfig


## 奖励池大小（UI/测试读；没有该效果时为 0）。
func jackpot_pool_size() -> int:
	if GameState.get_role_series_stat("w", "jackpot", "jackpot_pool_size") <= 0.0:
		return 0
	return _jackpot_drop_paths().size()

## 偏执：候选与标记只引用本房敌人，不进入角色存档。
var _w_fixation_target: WeakRef = null
var _w_fixation_hits: int = 0
var _w_fixation_mark: WeakRef = null

## 只返回仍存活的标记目标。
func w_fixation_target() -> Enemy:
	var target: Enemy = _w_fixation_mark.get_ref() as Enemy if _w_fixation_mark != null else null
	if is_instance_valid(target) and not target.is_dead and not target.is_queued_for_deletion():
		return target
	return null

## 友方普通投射物从角色处进入W的普通命中结算。
func apply_w_basic_hit(projectile: Node, enemy: Enemy, damage: float, kind: StringName, defense_scale: float = 1.0) -> void:
	preload("res://scene/combat/w_box_effects.gd").hit_basic(projectile, enemy, self, damage, kind, defense_scale)

## 同一颗投射物只贡献一次进度；击杀目标的命中可以结束上一条连击。
func record_w_fixation_hit(enemy: Enemy) -> void:
	var required: int = int(GameState.get_role_series_stat("w", "fixation", "fixation_hits"))
	if required <= 0 or w_fixation_target() != null:
		return
	if _w_fixation_target == null or _w_fixation_target.get_ref() != enemy:
		_w_fixation_target = weakref(enemy)
		_w_fixation_hits = 0
	_w_fixation_hits += 1
	if enemy.is_dead or _w_fixation_hits < required:
		return
	_w_fixation_mark = weakref(enemy)
	_w_fixation_hits = 0
	_w_fixation_target = null
	var marker: Node2D = preload("res://scene/effects/prey_mark.gd").new()
	marker.modulate = Color(0.5, 1.0, 0.6)
	marker.position = Vector2(0.0, -16.0)
	enemy.add_child.call_deferred(marker)
	enemy.set_meta(&"w_fixation_marker", marker)

## Place one bomb without friendly fire; the caller and scene own equipment lifetime.
## 小丑盒子实体的初始半径；w_time_bomb._ready 入树时会再乘一次全局爆炸缩放。
func _time_bomb_spawn_radius() -> float:
	var scale_value: float = GameState.get_effect_stat("w", "blast_radius_scale")
	return W_BOMB_BASE_RADIUS * (scale_value if scale_value > 0.0 else 1.0)


## 爆炸实际生效半径：伤害、冲击波、AI收益评估与准心圈共用同一份乘链。
func time_bomb_radius() -> float:
	return _time_bomb_spawn_radius() * CollectibleCatalog.explosion_radius_scale()


func try_place_time_bomb() -> bool:
	if centurion_stun_left > 0.0 or status.is_stunned():
		return false
	if not GameState.w_bomb_unlocked or bomb_cells <= 0 or current_hp <= 0.0 or get_tree().paused:
		return false
	if get("role_id") != null and str(get("role_id")) != "w":
		return false
	if get("is_downed") != null and bool(get("is_downed")):
		return false
	var scene: Node = get_tree().current_scene
	if scene == null:
		return false
	var event_controller: Node = scene.get_node_or_null("Chapter4Event")
	if event_controller != null and not bool(event_controller.call("combat_is_active")):
		return false
	var squad: Node = scene.get_node_or_null("MainlineSquad")
	if squad != null and bool(squad.get("cinematic")):
		return false
	var drop_point: Vector2 = _time_bomb_point()
	if not drop_point.is_finite():
		return false
	if GameState.get_effect_level("w", "w_wacky_gun") > 0 and not GameState.effect_drawbacks_removed("w_wacky_gun") and preload("res://scene/combat/w_box_effects.gd").nearest_box(self) != null:
		return false
	_spawn_clown_box(scene, drop_point, true)
	bomb_cells -= 1
	w_vigor_elapsed = 0.0
	if bomb_recharge_left <= 0.0:
		bomb_recharge_left = _bomb_recharge_duration()
	GameState.w_equipment_state = capture_role_state()
	return true


## 实体创建供主动放置和套娃共用，部署时快照当前盒子参数。
func _spawn_clown_box(scene: Node, drop_point: Vector2, allow_attachment: bool, is_nested: bool = false) -> void:
	var bomb: Node2D = load("res://scene/effects/w_time_bomb.gd").new() as Node2D
	bomb.set("source", self)
	bomb.set("shrapnel_count", int(GameState.get_role_series_stat("w", "shrapnel", "shrapnel_count")))
	var arts: int = GameState.get_effect_level("w", "w_arts_infusion")
	bomb.set("arts_level", arts)
	## 白色引线：盒子开启时间缩短，至少保留0.5秒。
	var nested_delay: float = GameState.get_role_series_stat("w", "nested_box", "nested_fuse_penalty") if is_nested else 0.0
	bomb.set("fuse", maxf(0.5, (3.0 + GameState.get_role_series_stat("w", "arts_infusion", "detonation_delay")) - GameState.get_role_series_stat("w", "white_fuse", "fuse_time_reduction")) + nested_delay)
	bomb.set("center_stealth", GameState.get_role_series_stat("w", "surprise", "blast_center_stealth_seconds") > 0.0)
	bomb.set("afterwave_attack_scale", 0.75 if GameState.get_effect_level("w", "w_aftermath") >= 2 else 1.0)
	## 惊喜系列参数：I 才有盒子（半径 60%）、II 半径回满并 +1 伤害、
	## III 半径升到基础值的117% 且爆炸施加破防、IV 再 +1 且连续 3 段伤害。
	var surprise_level: int = GameState.get_effect_level("w", "w_surprise")
	bomb.set("radius", _time_bomb_spawn_radius())
	bomb.set("damage", 3.0 + GameState.get_damage_bonus("w") + GameState.get_effect_stat("w", "blast_damage") - GameState.get_role_series_stat("w", "shock", "box_damage_penalty"))
	bomb.set("break_levels", int(round(GameState.get_effect_stat("w", "blast_break_levels"))) if surprise_level > 0 else 0)
	bomb.set("hits", maxi(1, int(round(GameState.get_effect_stat("w", "blast_hits")))) if surprise_level > 0 else 1)
	## 震荡（爆炸晕眩）与余波（爆炸后减速区）都是"有没有 惊喜"无关的独立效果
	bomb.set("stun_seconds", GameState.get_role_series_stat("w", "shock", "stun_seconds"))
	bomb.set("slow_seconds", GameState.get_role_series_stat("w", "aftermath", "field_seconds"))
	var slow_multiplier: float = GameState.get_role_series_stat("w", "aftermath", "slow_multiplier")
	bomb.set("slow_multiplier", slow_multiplier if slow_multiplier > 0.0 else 0.6)
	## 诱饵：盒子自己持续吸引附近敌人（没有该效果时为 0，盒子行为逐位不变）
	bomb.set("decoy_radius", GameState.get_role_series_stat("w", "decoy", "decoy_radius"))
	bomb.set("decoy_seconds", GameState.get_role_series_stat("w", "decoy", "decoy_seconds"))
	var decoy_interval: float = GameState.get_role_series_stat("w", "decoy", "decoy_hit_interval")
	bomb.set("decoy_hit_interval", decoy_interval if decoy_interval > 0.0 else 0.75)
	## 引信：阈值与命中半径在部署时快照——房内升级只影响之后放下的新盒子，旧盒子不会自动达标
	bomb.set("fuse_hits_required", int(round(GameState.get_role_series_stat("w", "fuse", "fuse_hits_required"))))
	var fuse_radius: float = GameState.get_role_series_stat("w", "fuse", "fuse_bullet_radius")
	bomb.set("fuse_hit_radius", fuse_radius if fuse_radius > 0.0 else 10.0)
	bomb.set("decoy_limit", int(GameState.get_role_series_stat("w", "decoy", "decoy_limit")))
	bomb.set("decoy_hp_bonus", GameState.get_role_series_stat("w", "decoy", "decoy_hp_bonus"))
	bomb.set("magnetic", allow_attachment and GameState.get_effect_level("w", "w_magnetic_bomb") > 0)
	bomb.position = scene.to_local(drop_point) if scene is Node2D else drop_point
	scene.add_child(bomb)

## 套娃在原地生成新盒子，保留妙妙枪的单盒限制。
func spawn_nested_boxes(point: Vector2) -> void:
	var odds: float = GameState.get_role_series_stat("w", "nested_box", "nested_chance")
	if odds <= 0.0 or CombatRules.rng().randf() >= odds:
		return
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var count: int = 2 if CombatRules.rng().randf() < GameState.get_role_series_stat("w", "nested_box", "nested_double_chance") else 1
	for index: int in range(count):
		if GameState.get_effect_level("w", "w_wacky_gun") > 0 and not GameState.effect_drawbacks_removed("w_wacky_gun") and preload("res://scene/combat/w_box_effects.gd").nearest_box(self) != null:
			break
		_spawn_clown_box(scene, point, false, true)


## 小丑盒子投放点：默认脚下；SquadActor 在揭瓦台上改为准心，返回非有限值表示本次不能投放。
func _time_bomb_point() -> Vector2:
	return global_position


## W 每格小丑盒子的补充时间：充能系列（-1/-3 秒）按角色缩短。
func _bomb_recharge_duration() -> float:
	return maxf(0.5, 6.0 - GameState.get_recharge_reduction("w") + GameState.get_role_series_stat("w", "surprise", "box_recharge_penalty")) * GameState.skill_cooldown_multiplier("w")


## 小丑盒子爆炸后的回执（盒子只负责伤害/破防/晕眩/减速区，隐匿交给 W 的效果等级决定）：
##   烟尘：一次炸到多个敌人 → W 短暂隐匿；
##   支援阿尔法：W + 弑君者 5 秒隐匿；支援贝塔：W + 碎骨 5 秒隐匿。
func on_clown_box_detonated(hit_count: int, point: Vector2 = Vector2(INF, INF), blast_radius: float = INF) -> void:
	PermanentUnlocks.on_box_detonated(hit_count)
	var smoke_threshold: float = GameState.get_role_series_stat("w", "smoke", "multi_hit_threshold")
	if smoke_threshold > 0.0 and float(hit_count) >= smoke_threshold:
		apply_stealth(GameState.get_role_series_stat("w", "smoke", "stealth_seconds"))
	var origin: Vector2 = global_position if point.x == INF else point
	for entry: Array in [["support_alpha", "kingslayer"], ["support_beta", "skull"]]:
		if GameState.get_effect_level("w", "w_" + str(entry[0])) <= 0:
			continue
		for node: Node in get_tree().get_nodes_in_group(&"player"):
			var actor: Player = node as Player
			if actor == null or actor.current_hp <= 0.0 or actor.global_position.distance_to(origin) > blast_radius:
				continue
			var role: String = GameState.role_of(actor)
			if role != "w" and role != str(entry[1]):
				continue
			actor.apply_stealth(5.0)
			if actor != self and actor.global_position.distance_to(origin) <= blast_radius * 0.3:
				actor.status.apply_stun(GameState.get_role_series_stat("w", str(entry[0]), "support_center_stun_seconds"))
	if GameState.get_role_series_stat("w", "shelter", "support_allies") > 0.0:
		var support_stealth: bool = GameState.get_effect_level("w", "w_support_alpha") > 0 or GameState.get_effect_level("w", "w_support_beta") > 0
		var smoke: bool = smoke_threshold > 0.0 and float(hit_count) >= smoke_threshold
		for node: Node in get_tree().get_nodes_in_group(&"chapter4_support"):
			var unit: Enemy = node as Enemy
			if unit == null or unit.is_dead or unit.get("team") == "enemy" or unit.global_position.distance_to(origin) > blast_radius:
				continue
			if support_stealth:
				unit.apply_stealth(5.0)
				if unit.global_position.distance_to(origin) <= blast_radius * 0.3:
					if not GameState.effect_drawbacks_removed("w_shelter"):
						var stun: float = maxf(GameState.get_role_series_stat("w", "support_alpha", "support_center_stun_seconds"), GameState.get_role_series_stat("w", "support_beta", "support_center_stun_seconds"))
						unit.apply_stun(stun)
			elif smoke:
				unit.apply_stealth(GameState.get_role_series_stat("w", "smoke", "stealth_seconds"))
	## 引信/接力引爆发生在子弹碰撞回调里，此时新增 Area2D/敌人会被物理服务器拒绝改状态；
	## 推迟到本帧查询结束后再生成大奖，保证道具与精英是完整可交互的实体。
	if jackpot_pool_size() > 0:
		_spawn_jackpot.call_deferred(origin)

## 大奖在爆炸位置掉落道具或生成一名精英，其死亡固定掉两件。
func _spawn_jackpot(point: Vector2) -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	if CombatRules.rng().randf() >= GameState.get_role_series_stat("w", "jackpot", "jackpot_elite_chance"):
		var bonus: PickupConfig = _roll_jackpot_config()
		if bonus == null:
			return
		var pickup: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
		pickup.set("config", bonus)
		scene.add_child(pickup)
		pickup.global_position = point
	else:
		var enemy: Enemy = preload("res://scene/combat/w_box_effects.gd").jackpot_enemy(CollectibleCatalog.current_chapter(), CollectibleCatalog.content_chapter())
		enemy.nav_mode = Enemy.NavMode.CHASE_PLAYER
		enemy.set_meta(&"jackpot_elite", true)
		enemy.set_meta(&"jackpot_drop_pool", _jackpot_drop_paths())
		enemy.position = scene.to_local(point + Vector2(20.0, 0.0)) if scene is Node2D else point + Vector2(20.0, 0.0)
		scene.add_child(enemy)


## Equipment carry is distinct from temporary pickup buffs.
func capture_role_state() -> Dictionary:
	return {"bomb_cells": bomb_cells, "bomb_recharge_left": bomb_recharge_left, "w_vigor_elapsed": w_vigor_elapsed}

## Restore the exact recharge progress when entering or retrying a room.
func restore_role_state(state: Dictionary) -> void:
	reset_w_room_effects()
	w_vigor_elapsed = clampf(float(state.get("w_vigor_elapsed", 0.0)), 0.0, GameState.get_role_series_stat("w", "vigor", "vigor_seconds"))
	bomb_cells = clampi(int(state.get("bomb_cells", GameState.get_skill_capacity("w"))), 0, GameState.get_skill_capacity("w"))
	bomb_recharge_left = clampf(float(state.get("bomb_recharge_left", _bomb_recharge_duration() if bomb_cells < GameState.get_skill_capacity("w") else 0.0)), 0.0, _bomb_recharge_duration())
	_bomb_key_held = false

## Harmless platform shockwaves push safely and stun after two recent hits.
func receive_centurion_wave(origin: Vector2, push_distance: float = WAVE_PUSH_DISTANCE) -> void:
	if current_hp <= 0.0 or get("is_downed") == true:
		return
	var platform_node: TacticalPlatform = (self as SkullActor).platform if self is SkullActor else null
	var can_push: bool = true
	if is_instance_valid(platform_node):
		can_push = platform_node.force_dismount(self)
	var direction: Vector2 = origin.direction_to(global_position)
	if direction.is_zero_approx():
		direction = Vector2.DOWN
	if can_push:
		# 不再瞬移：只记下位移量，由 _update_centurion_control 逐帧推走（丝滑位移且仍走碰撞）。
		_begin_displacement(direction * minf(maxf(push_distance, 0.0), WAVE_PUSH_DISTANCE) * CollectibleCatalog.party_knockback_scale(), WAVE_PUSH_DURATION)
	if _centurion_wave_window <= 0.0:
		_centurion_wave_hits = 0
	_centurion_wave_window = 4.0
	_centurion_wave_hits += 1
	if _centurion_wave_hits >= 2:
		centurion_stun_left = maxf(centurion_stun_left, 1.2)
		_centurion_wave_hits = 0
		_centurion_wave_window = 0.0
		velocity = Vector2.ZERO
		if get("_attack_elapsed") != null:
			set("_attack_elapsed", -1.0)
		if get("dodge_time_left") != null:
			set("dodge_time_left", 0.0)

## 特种敌人命中后使用既有逐帧位移，推拉过程中暂停主动移速和翻滚位移。
func receive_forced_displacement(offset: Vector2, duration: float, knockback: bool = true) -> void:
	if current_hp <= 0.0 or get("is_downed") == true or offset.is_zero_approx():
		return
	_begin_displacement(offset * (CollectibleCatalog.party_knockback_scale() if knockback else 1.0), duration)
	_forced_movement = true
	if self is SquadActor:
		(self as SquadActor).dodge_time_left = 0.0

## 供移动与上下台入口判断当前是否处于推拉中。
func is_being_displaced() -> bool:
	return _forced_movement and _wave_push_left > 0.0

## 百夫长冲击波和特种兵命中共用减速曲线。
func _begin_displacement(offset: Vector2, duration: float) -> void:
	_wave_push = offset
	_wave_push_duration = duration
	_wave_push_left = duration
	_forced_movement = false

## Shared status clock used by the single-player and all three squad actors.
func _update_centurion_control(delta: float) -> void:
	centurion_stun_left = maxf(0.0, centurion_stun_left - delta)
	_centurion_wave_window = maxf(0.0, _centurion_wave_window - delta)
	if _centurion_wave_window <= 0.0:
		_centurion_wave_hits = 0
	if _wave_push_left > 0.0:
		# 按 ease-out 三次曲线发放：每帧只走曲线上这一帧对应的那一小段，总和恰好等于 _wave_push。
		var before: float = _wave_push_curve(1.0 - _wave_push_left / _wave_push_duration)
		_wave_push_left = maxf(0.0, _wave_push_left - delta)
		var after: float = _wave_push_curve(1.0 - _wave_push_left / _wave_push_duration)
		var step: Vector2 = _wave_push * (after - before)
		if _wave_push_left <= 0.0:
			_wave_push = Vector2.ZERO
		var hit: KinematicCollision2D = move_and_collide(step)
		if hit != null:
			# 顶到墙/障碍时沿表面滑开剩余量，而不是硬停或卡住。
			move_and_collide(hit.get_remainder().slide(hit.get_normal()))

## 击退位移曲线：0→1，起步最快、末端速度归零（ease-out cubic）。
static func _wave_push_curve(t: float) -> float:
	var rest: float = 1.0 - clampf(t, 0.0, 1.0)
	return 1.0 - rest * rest * rest

## Defeat, rescue and explicit retry reset discard old stun and wave-hit windows.
func _clear_centurion_control() -> void:
	centurion_stun_left = 0.0
	_centurion_wave_window = 0.0
	_centurion_wave_hits = 0
	_wave_push = Vector2.ZERO
	_wave_push_left = 0.0
	_forced_movement = false


## 永久基础攻击加成；技艺灌注不包含临时道具与暴击倍率。
func get_base_effect_attack_bonus() -> float:
	return GameState.get_damage_bonus(effect_role())


## C043在跨房状态恢复后给站立成员补盾；房间标记与入房记录阻止初始化、重试重复发放。
func apply_collectible_room_shields(actors: Array) -> void:
	var room: Node = get_parent()
	if room == null or room.has_meta(&"collectible_entry_shields"):
		return
	if room.get("reward_room") == true or room.get_node_or_null("WaveSpawner") == null:
		return
	var amount: float = CollectibleCatalog.owned_parameter("C043", "room_shield")
	if amount <= 0.0:
		return
	room.set_meta(&"collectible_entry_shields", true)
	if not GameState.claim_collectible_entry_shield(room.scene_file_path):
		return
	for actor: Node in actors:
		if actor.get("is_downed") == true or float(actor.get("current_hp")) <= 0.0:
			continue
		var maximum: float = float(GameState.get_max_shield_cells(GameState.role_of(actor)))
		actor.set("shield_cells", minf(maximum, float(actor.get("shield_cells")) + amount))
		actor.emit_signal("shield_changed", float(actor.get("shield_cells")))


## 战术电池只补拾取者的有限储能；满格、未解锁W装备或无限榴弹均不可消耗。
func skill_charge_missing() -> bool:
	var role: String = effect_role()
	var capacity: int = GameState.get_skill_capacity(role)
	if role == "kingslayer":
		return int(get("dodge_charges")) < capacity
	if role == "skull":
		return get("_infinite_grenades") != true and int(get("grenade_charges")) >= 0 and int(get("grenade_charges")) < capacity
	return GameState.w_bomb_unlocked and bomb_cells < capacity


## 增加完整一格，保留下一格已有充能进度；补满后清空无用的充能计时。
func restore_one_skill_charge() -> bool:
	if not skill_charge_missing():
		return false
	var role: String = effect_role()
	var capacity: int = GameState.get_skill_capacity(role)
	if role == "kingslayer":
		set("dodge_charges", mini(capacity, int(get("dodge_charges")) + 1))
		if int(get("dodge_charges")) >= capacity:
			set("recharge_elapsed", 0.0)
	elif role == "skull":
		set("grenade_charges", mini(capacity, int(get("grenade_charges")) + 1))
		if int(get("grenade_charges")) >= capacity:
			set("grenade_recharge", 0.0)
	else:
		bomb_cells = mini(capacity, bomb_cells + 1)
		if bomb_cells >= capacity:
			bomb_recharge_left = 0.0
	return true


## 以当前真实章节扩展大奖目录；不修改常量与旧章节的六项顺序。
func _jackpot_drop_paths() -> Array[String]:
	var paths: Array[String] = JACKPOT_POOL.duplicate()
	paths.append_array(ReinforcementCatalog.extra_jackpot_paths(get_tree().current_scene))
	return paths
