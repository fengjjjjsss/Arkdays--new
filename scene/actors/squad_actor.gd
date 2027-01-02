extends Player
class_name SquadActor

const THRUST_START: float = 0.04 ## 刀锋从身后起刺。
const THRUST_HIT: float = 0.18 ## 刀尖到达最大攻击距离；前进全程进行扫掠命中。
const THRUST_PIXEL_MARGIN: float = 1.5 ## 2px刀光栅格边缘与扫掠采样容差。
const MELEE_HIT_MARGIN: float = 4.0 ## 刀扇与刀圈在敌人身体半径外的额外擦中容差。
const REVIVE_PROTECTION_SECONDS: float = 1.5 ## 被救起/清场起身的基础无敌时长；C047在此基础上延长。
const PREY_MARK_SCRIPT: Script = preload("res://scene/effects/prey_mark.gd") ## 追猎标记（敌人身上的叉）
const RANGED_BULLET_SCENE: PackedScene = preload("res://scene/ranged_bullet.tscn") ## 防反反射弹

## ===== 双人测试角色：独立输入、近战、储能闪避与可救援倒地 =====
signal member_downed(member: Node)
signal member_revived(member: Node)

@export var role_id: String = "w" ## 角色身份。
@export var display_name: String = "W" ## HUD名字。
@export var melee_damage: float = 2 ## 普通匕首伤害。
@export var melee_range: float = 36.0 ## 普通匕首半径。
@export var melee_interval: float = 0.55 ## 每刀间隔。
@export var normal_speed_multiplier: float = 1.1 ## 弑君者常态比W略快。
@export var sprint_speed_multiplier: float = 1.75 ## 强化移速。
@export var sprint_damage: float = 3 ## 强化匕首伤害。
@export var sprint_range: float = 51.2 ## 强化匕首半径。
@export var kingslayer_visual_scale: float = 1.0 ## 默认与可玩碎骨同体型，脚底保持原位置。
enum AttackOverride { NORMAL, SPIN, THRUST }
var attack_override: AttackOverride = AttackOverride.NORMAL
var attack_override_left: float = 0.0
var _spin_hit_left: float = 0.0
@export var spin_hit_interval: float = 0.4074074074 ## 兼容旧场景字段；刀圈实际按当前普攻间隔除以1.35结算。
var is_controlled: bool = false ## 当前真人控制。
var squad_manager: Node = null ## 测试场景队伍管理器。
var ai_allow_melee: bool = true ## AI可阻止在爆炸范围内击杀自爆敌人。
var ai_attack_target: Enemy = null ## AI本帧指定的起刀目标；执行层不再自行重选。
var ai_attack_dir: Vector2 = Vector2.ZERO ## AI本帧指定的起刀方向（未指定目标时使用，已吸附八向）。
var is_rescuing: bool = false ## 正在救援倒地队友；仅作状态标记，不限制任何操作。
var is_downed: bool = false ## 倒地节点仍留在场景。
## 状态容器 status 继承自 Player（SquadActor extends Player），此处不再重复声明。
var max_hp: int = 3 ## 各角色生命上限。
var dodge_charges: int = 2 ## 两次顺序储能。
var recharge_elapsed: float = 0.0 ## 当前一格充能进度。
var sprint_time_left: float = 0.0 ## 黑雾强化剩余时间。
var dodge_time_left: float = 0.0 ## 位移剩余时间。
var dodge_protection_left: float = 0.0 ## 位移后余雾保护。
var _dodge_dir: Vector2 = Vector2.ZERO
var _dodge_duration: float = 0.4
var _quickstep_distance_scale: float = 1.0 ## 本次翻滚位移倍率。
var _bloodthirst_kills: int = 0 ## 尚未触发回复的暴击击杀数。
var _attack_elapsed: float = -1.0
var _attack_cooldown: float = 0.0
var _attack_dir: Vector2 = Vector2.RIGHT
var _attack_hit: bool = false
var manual_attack_input: Vector2 = Vector2.ZERO ## 主控弑君者方向键攻击输入；AI托管时保持零并自动索敌。
var _thrust_hit_ids: Dictionary = {} ## 一次突刺每名敌人仅结算一次。
var _down_elapsed: float = 0.0
var _effects: Node2D = null
var visual_facing: StringName = &"right" ## 仅动画使用，不改攻击与输入方向。
var _pending_visual_facing: StringName = &"right"
var _visual_facing_time: float = 0.0
var _saved_walk_phase: float = 0.0 ## 一次攻击之前的步相，不从攻击帧游标反推。
var _idle_clock: float = 0.0 ## 原地呼吸周期，不播放走路循环。
## ——— 弑君者效果链的运行时状态（未获得对应效果时全部保持中性值）———
var unscathed_hp_elapsed: float = 0.0 ## 无伤：连续满生命秒数。
var unscathed_shield_elapsed: float = 0.0 ## 无伤III：连续满护盾秒数。
var blade_charge_elapsed: float = 0.0 ## 蓄力进度，以普通攻击间隔折算层数。
var _attack_charge_multiplier: float = 1.0 ## 本刀起手消耗整层后固定的直接伤害倍率。
var next_attack_crit_bonus: float = 0.0 ## 绕袭/暗杀：下一次攻击的额外暴击率
var next_attack_crit_damage_bonus: float = 0.0 ## 绕袭II：下一次攻击的额外暴击伤害
var _blood_ledger_kills: int = 0 ## 血账本房间本人击杀计数，不跨房保存。
var _ledger_kill_ids: Dictionary = {} ## 同一敌人击杀事件只记一次。
var _nightfall_through_ids: Dictionary = {} ## 同次翻滚不重复夺取同一单位隐匿。
var _roll_through_ids: Dictionary = {} ## 本次翻滚已经触发过的敌人（同一次翻滚每人只算一次）
var prey_id: int = 0 ## 追猎：当前「猎物」的实例 id（0 = 没有）
var next_dodge_scale: float = 1.0 ## 余势：下一次翻滚的距离倍率
var kill_speed_bonus: float = 0.0 ## 收刀：击杀后的移速加成
var kill_speed_left: float = 0.0 ## 收刀剩余时间
var stolen_defense_bonus: float = 0.0 ## 尖锋II本房间偷取的防御；不带入下一房。
var execution_crit_penalty_left: float = 0.0 ## 处决后普通暴击率短暂下降。
var temporary_blood_shield: float = 0.0 ## 血盾实际尚未消耗的临时点数。
var temporary_blood_shield_left: float = 0.0 ## 临时血盾剩余寿命。
var last_stand_left: float = 0.0 ## 孤注II零血行动剩余时间。
var last_stand_used: bool = false ## 每次倒地前最多触发一次，救援后重置。
var last_stand_rescue_penalty: bool = false ## 孤注结束倒地后的救援惩罚。
var dodge_cd_discount_left: float = 0.0 ## 擦弹：下一格翻滚充能的减免秒数
var intercept_bonus_left: float = 0.0 ## 截击II：下一次成功受理的直接近战+1的剩余时间（不累计，重复成功刷新）。
var intercept_bonus_damage: float = 0.0 ## 截击II：令牌对应的原始攻击值加成。
var intercept_successes: int = 0 ## 截击：累计成功打断次数（测试/HUD读取）。
var laceration_harvests: int = 0 ## 裂伤III：累计提前收割次数（测试读取）。
var _relay_box_ref: WeakRef = null ## 接力：本次主控定向起手锁定的小丑盒子（命中帧再复核）。
var relay_detonations: int = 0 ## 接力：本角色累计成功点爆的盒子数。
## ——— 地图高台（碎骨架枪 / W揭瓦共用；字段名沿用碎骨，敌人索敌与毁台流程按 is_elevated 读取）———
const W_MOUNT_TIME: float = 0.3 ## 揭瓦：W登台动作时长，与碎骨一致。
const W_DISMOUNT_TIME: float = 0.2 ## 揭瓦：W下台动作时长，与碎骨一致。
const W_AIM_SPEED: float = 120.0 ## 揭瓦：台上WASD移动盒子准心的速度，沿用碎骨榴弹准心。
const W_AIM_RANGE: float = 160.0 ## 揭瓦：准心离W的最远距离，沿用碎骨榴弹准心。
const ROOFTOP_STEALTH_HOLD: float = 0.25 ## 揭瓦III：条件满足期间维持的隐匿余量；条件失效时最多残留此值并被收回。
var is_elevated: bool = false ## 正占用地图高台（碎骨架枪 / W揭瓦）。
var platform: TacticalPlatform = null ## 实际占用的地图高台。
var mount_cooldown: float = 0.0 ## 上下台共享冷却；碎骨疾行期间可跳过。
var _transition_left: float = 0.0 ## 上下台动作剩余时间，期间身体与投放锁定。
var w_box_aim: Vector2 = Vector2.ZERO ## 揭瓦：W台上的小丑盒子投放准心（全局坐标）。
var _w_reticle: Node2D = null ## 揭瓦：主控W台上的准心绘制节点。
var rooftop_dodges: int = 0 ## 揭瓦II：台上闪避成功次数（测试/HUD读取）。
var rooftop_roll_source: Callable = Callable() ## 揭瓦II：可注入的 [0,1) 掷骰来源；未设置时用本角色独立随机源。
var _rooftop_rng: RandomNumberGenerator = null ## 揭瓦II独立随机源，不消耗奖励池与战斗共用随机数。
var rooftop_stealth_active: bool = false ## 揭瓦III：本系列提供的隐匿当前是否有效（不代表其他来源的隐匿）。
var rooftop_stealth_wait: float = 0.0 ## 揭瓦III：本系列隐匿结束后再次生效的剩余等待秒数。
var handoff_count: int = 0 ## 交接：成功交换次数（测试读取）。

## 独立初始化，不读取单人GameState快照。
func _ready() -> void:
	## 俯视角浮动模式：不把墙当地板/天花板，沿墙滑到墙角不被吸住（与敌人一致）。
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	add_to_group(&"player")
	add_to_group(&"squad_member")
	add_to_group(&"kill_listener") ## 击杀事件总线（收刀/血盾/余势…）
	collision_mask = 1 | 16
	shooting_timer.one_shot = true
	if body_sprite.material != null:
		body_sprite.material = body_sprite.material.duplicate()
	armed_effected_sprite.hide()
	configure_role(role_id)
	hp_changed.connect(_on_unscathed_resource_changed)
	shield_changed.connect(_on_unscathed_resource_changed)
	_install_status_visuals()

## 安装64px动作资源，浮游炮继续独立绘制。
func configure_role(role: String) -> void:
	role_id = role
	$CollisionShape2D.position = Vector2(0, 5 if role == "kingslayer" else 6)
	display_name = "弑君者" if role == "kingslayer" else "W"
	max_hp = 4 if role == "kingslayer" else 3
	current_hp = get_max_health()
	var path: String = "res://resources/animation/squad/kingslayer_frames.tres"
	if role == "kingslayer" and ResourceLoader.exists(path):
		body_sprite.sprite_frames = load(path) as SpriteFrames
	elif role == "w":
		body_sprite.sprite_frames = load("res://resources/animation/squad/w_frames.tres") as SpriteFrames
	if role == "kingslayer" and _effects == null:
		_effects = load("res://scene/actors/kingslayer_effects.gd").new() as Node2D
		add_child(_effects)
		_effects.set("actor", self)
	visual_facing = facing_suffix
	_update_body_breath(0.0, false)
	hp_changed.emit(current_hp)

## 驱动计时、输入、位移、挥刀和精灵状态。
func _physics_process(delta: float) -> void:
	_update_kingslayer_overhaul(delta)
	if is_downed:
		_sync_stealth_alpha()
		_update_body_breath(delta, false)
		_down_elapsed += delta
		_sync_pose(&"down" if _down_elapsed < 0.5 else &"downed", _down_elapsed / 0.5 if _down_elapsed < 0.5 else 0.0)
		return
	_update_centurion_control(delta)
	status.update(delta)
	_sync_stealth_alpha()
	_update_invincibility(delta)
	_update_pickup_effects(delta)
	if role_id == "w":
		_update_time_bombs(delta)
	sprint_time_left = maxf(sprint_time_left - delta, 0.0)
	dodge_protection_left = maxf(dodge_protection_left - delta, 0.0)
	kill_speed_left = maxf(kill_speed_left - delta, 0.0)
	_update_blade_charge(delta)
	_attack_cooldown = maxf(_attack_cooldown - delta, 0.0)
	_update_recharge(delta)
	if role_id == "w":
		_update_w_rooftop(delta)
	var move_input: Vector2 = ai_move_input
	var shoot_input: Vector2 = ai_shoot_input
	if is_controlled:
		move_input = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if move_input == Vector2.ZERO:
			move_input = Input.get_vector("move_left_2", "move_right_2", "move_up_2", "move_down_2")
		shoot_input = Input.get_vector("shoot_left", "shoot_right", "shoot_up", "shoot_down")
	if centurion_stun_left > 0.0 or status.is_stunned():
		move_input = Vector2.ZERO
		shoot_input = Vector2.ZERO
		dodge_time_left = 0.0
		_attack_elapsed = -1.0
		_attack_charge_multiplier = 1.0
	manual_attack_input = shoot_input if is_controlled else Vector2.ZERO
	if role_id == "w" and (is_elevated or _transition_left > 0.0):
		_steer_w_box_aim(move_input, delta) ## 揭瓦：台上身体不动，WASD只移动盒子准心
		move_input = Vector2.ZERO
	var move_speed: float = _get_effective_move_spped() * (sprint_speed_multiplier if sprint_time_left > 0.0 else (normal_speed_multiplier if role_id == "kingslayer" else 1.0)) * kill_speed_multiplier() * (1.0 + w_room_kill_bonus() if role_id == "w" else 1.0)
	var dodging: bool = dodge_time_left > 0.0
	if dodging:
		var travel_delta: float = minf(delta, dodge_time_left)
		## 只叠加实际移动输入；静止保持48px翻滚，余势/孤注只放大翻滚位移。
		velocity = move_input * move_speed + _dodge_dir * (48.0 / _dodge_duration) * next_dodge_scale * _quickstep_distance_scale * (travel_delta / delta)
		dodge_time_left = maxf(dodge_time_left - delta, 0.0)
		_check_roll_through()
		if dodge_time_left <= 0.0:
			next_dodge_scale = 1.0 ## 余势/孤注只作用于这一次翻滚
	else:
		velocity = move_input * move_speed
	var movement_origin: Vector2 = global_position
	move_and_slide()
	if dodging:
		_check_nightfall_through(movement_origin, global_position)
	_update_footsteps(delta)
	if role_id == "w":
		if not status.is_stunned() and centurion_stun_left <= 0.0 and currunt_shot_pattern == PickupConfig.ShotPattern.SPIRAL:
			_try_auto_spiral_shoot()
		elif shoot_input != Vector2.ZERO:
			_try_shoot(shoot_input)
		_update_facing(move_input, shoot_input)
		## 射击瞬间按真实弹道转身，短点射也能完整露出起手；移动输入不改弹向。
		var firing: bool = _w_recoil_left > W_RECOIL_SECONDS * 0.45
		var pose_facing: StringName = _vector_to_facing_suffix(_w_recoil_dir) if firing else facing_suffix
		_update_visual_facing(delta, pose_facing, is_controlled or firing)
		_update_animation()
		_update_body_breath(delta, velocity.length_squared() < 1.0)
		_update_armed_effect()
	else:
		if not dodging and centurion_stun_left <= 0.0 and not status.is_stunned():
			_update_melee(delta)
		_update_bullet_deflect()
		if dodging:
			facing_suffix = _vector_to_facing_suffix(_dodge_dir)
		elif _attack_elapsed >= 0.0:
			facing_suffix = _vector_to_facing_suffix(_attack_dir)
		elif move_input != Vector2.ZERO:
			facing_suffix = _vector_to_facing_suffix(move_input)
		var prefix: String = "sprint" if sprint_time_left > 0.0 else "normal"
		var progress: float = -1.0
		if dodging:
			prefix = "sprint_dodge" if sprint_time_left > 0.0 else "dodge"
			progress = 1.0 - dodge_time_left / _dodge_duration
		elif _attack_elapsed >= 0.0:
			prefix = "attack"
			progress = _attack_elapsed / 0.32
		elif velocity.length_squared() < 1.0:
			prefix = "idle"
			progress = 0.0
		_update_visual_facing(delta, facing_suffix, is_controlled or dodging or _attack_elapsed >= 0.0)
		_sync_pose(StringName("%s_%s" % [prefix, visual_facing]), progress)
		_update_body_breath(delta, not dodging and _attack_elapsed < 0.0 and velocity.length_squared() < 1.0)

## 待机呼吸与出刀共用脚锚，前摇蓄势、刀锋通过时前倾，收招回到站姿。
func _update_body_breath(delta: float, idle: bool) -> void:
	if role_id == "w":
		body_sprite.scale = Vector2.ONE * (23.4 / 64.0)
		_update_w_idle(delta, idle)
		return
	if role_id != "kingslayer":
		return
	_idle_clock = fmod(_idle_clock + delta, 1.0) if idle else 0.0
	var breath: float = 1.0 + sin(_idle_clock * TAU / 1.0) * 0.035 if idle else 1.0
	var base_scale: float = kingslayer_visual_scale * (23.4 / 64.0)
	var lean: float = 0.0
	if _attack_elapsed >= 0.0 and not is_downed and dodge_time_left <= 0.0:
		var strike: float = THRUST_HIT if attack_override == AttackOverride.THRUST else 0.14
		var load_weight: float = sin(PI * clampf(_attack_elapsed / strike, 0.0, 1.0))
		var follow: float = smoothstep(strike * 0.45, strike, _attack_elapsed) * (1.0 - smoothstep(strike, 0.32, _attack_elapsed))
		lean = _attack_dir.x * (0.072 * follow - 0.036 * load_weight)
		breath -= 0.036 * load_weight
	body_sprite.scale = Vector2(base_scale, base_scale * breath)
	body_sprite.rotation = lean
	body_sprite.position = Vector2(0.0, 11.0) - Vector2(0.0, 32.0 * body_sprite.scale.y).rotated(lean)

## 主控空格／E翻滚：朝当前移动方向叠加在移速上，无移动输入时朝当前面向。
func request_manual_dodge() -> bool:
	var direction: Vector2 = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if direction == Vector2.ZERO:
		direction = Input.get_vector("move_left_2", "move_right_2", "move_up_2", "move_down_2")
	if direction == Vector2.ZERO:
		direction = {&"right": Vector2.RIGHT, &"left": Vector2.LEFT, &"up": Vector2.UP, &"down": Vector2.DOWN}.get(visual_facing, Vector2.RIGHT) as Vector2
	return request_dodge(direction)

## 消耗一格闪避；打断刀动作，位移由碰撞体截停。
func request_dodge(dir: Vector2) -> bool:
	if centurion_stun_left > 0.0 or status.is_stunned() or is_being_displaced() or role_id != "kingslayer" or is_downed or dodge_charges <= 0 or dodge_time_left > 0.0 or dir.length_squared() < 0.01:
		return false
	if OPERATOR_FIELDS.airborne(self):
		return false ## 安洁莉娜浮空：不能翻滚。
	dodge_charges -= 1
	_dodge_dir = dir.normalized()
	_dodge_duration = 0.25 if sprint_time_left > 0.0 else 0.4
	_dodge_duration /= maxf(1.0, _ks_stat("quickstep", "roll_speed_scale"))
	_quickstep_distance_scale = maxf(1.0, _ks_stat("quickstep", "roll_distance_scale"))
	dodge_time_left = _dodge_duration
	dodge_protection_left = 0.8 if sprint_time_left > 0.0 else 0.4
	_roll_through_ids.clear()
	_nightfall_through_ids.clear()
	## 孤注：生命值 ≤1 时翻滚的无敌时间与位移距离大幅增加
	if current_hp <= 1.0:
		var stand_scale: float = _ks_stat("last_stand", "low_hp_dodge_scale")
		if stand_scale > 1.0:
			next_dodge_scale = maxf(next_dodge_scale, stand_scale)
			dodge_protection_left *= maxf(1.0, _ks_stat("last_stand", "low_hp_protection_scale"))
	_attack_elapsed = -1.0
	_attack_charge_multiplier = 1.0
	return true

## 两格按顺序补充，转换形态时保留当前已积累时间；擦弹会减免下一格的充能时间。
func _update_recharge(delta: float) -> void:
	if dodge_charges >= GameState.get_skill_capacity(effect_role()):
		recharge_elapsed = 0.0
		dodge_cd_discount_left = 0.0
		return
	recharge_elapsed += delta
	## 充能系列（弑君者 -0.5/-1.5 秒）按角色缩短每格补充时间
	var duration: float = get_dodge_recharge_duration()
	while recharge_elapsed >= duration and dodge_charges < GameState.get_skill_capacity(effect_role()):
		recharge_elapsed -= duration
		dodge_charges += 1
		dodge_cd_discount_left = 0.0 ## 减免只作用于这一格
		duration = get_dodge_recharge_duration()

## 下一次翻滚的真实位移标量：未起手时读取当前构筑，滚动中保持起手快照。
## 孤注与余势按执行层的 max 合并，不能在 AI 里把孤注再乘一遍。
func dodge_travel_distance() -> float:
	var quickstep: float = _quickstep_distance_scale if dodge_time_left > 0.0 else maxf(1.0, _ks_stat("quickstep", "roll_distance_scale"))
	var scale: float = maxf(1.0, next_dodge_scale)
	if dodge_time_left <= 0.0 and current_hp <= 1.0:
		scale = maxf(scale, _ks_stat("last_stand", "low_hp_dodge_scale"))
	return 48.0 * scale * quickstep

## 主控按方向键朝该方向挥刀，AI托管按最近刀圈内敌人起刀；允许穿墙，命中锁定在动画中段。
func _update_melee(delta: float) -> void:
	if status.is_stunned() or centurion_stun_left > 0.0:
		return
	if attack_override == AttackOverride.SPIN:
		_attack_elapsed = -1.0
		_spin_hit_left -= delta
		if _spin_hit_left <= 0.0:
			_spin_hit_left += get_attack_interval()
			_consume_blade_charge()
			_resolve_slash()
			_attack_charge_multiplier = 1.0
		return
	if not is_controlled and not ai_allow_melee:
		_attack_elapsed = -1.0
		return
	if _attack_elapsed >= 0.0:
		var previous_elapsed: float = _attack_elapsed
		_attack_elapsed += delta
		if attack_override == AttackOverride.THRUST:
			_resolve_thrust(previous_elapsed, _attack_elapsed)
		var hit_time: float = THRUST_HIT if attack_override == AttackOverride.THRUST else 0.14
		if not _attack_hit and _attack_elapsed >= hit_time:
			_attack_hit = true
			if attack_override != AttackOverride.THRUST:
				_resolve_slash()
			_resolve_relay_box()
		if _attack_elapsed >= 0.32:
			_attack_elapsed = -1.0
			_attack_charge_multiplier = 1.0
		return
	if _attack_cooldown > 0.0:
		return
	## 接力：主控按住攻击方向且扇区内有合法盒子时，这一刀优先朝盒子起手（方向锁定在起手）。
	if _begin_relay_attack():
		return
	_relay_box_ref = null
	if is_controlled:
		var aim: Vector2 = snap_attack_direction(manual_attack_input)
		if aim != Vector2.ZERO:
			_begin_attack(aim)
		return
	var radius: float = get_attack_radius()
	var nearest: Enemy = null
	var distance: float = radius
	## AI已指定目标时按它的选择起手：执行层自行挑"最近敌人"会绕过隐匿过滤，导致方向与决策不一致。
	if is_instance_valid(ai_attack_target) and not ai_attack_target.is_dead and not ai_attack_target.is_queued_for_deletion() and can_attack_enemy(ai_attack_target):
		var chosen_gap: float = global_position.distance_to(ai_attack_target.global_position)
		var chosen_reach: float = get_thrust_target_radius(ai_attack_target) if attack_override == AttackOverride.THRUST else _melee_body_reach(ai_attack_target)
		if chosen_gap <= radius + chosen_reach:
			nearest = ai_attack_target
			distance = chosen_gap
	if nearest == null:
		for node: Node in get_tree().get_nodes_in_group(&"enemy"):
			var enemy: Enemy = node as Enemy
			if enemy == null or enemy.is_dead or not can_attack_enemy(enemy) or enemy.reflects_attacks():
				continue
			var candidate: float = global_position.distance_to(enemy.global_position)
			var extra_reach: float = get_thrust_target_radius(enemy) if attack_override == AttackOverride.THRUST else _melee_body_reach(enemy)
			if candidate <= radius + extra_reach and (nearest == null or candidate <= distance):
				nearest = enemy
				distance = candidate
	if nearest == null:
		## 没有可砍目标时仍允许按 AI 指定的方向起手（刀圈/空中等形态）。
		var wanted: Vector2 = snap_attack_direction(ai_attack_dir) if ai_attack_dir != Vector2.ZERO else Vector2.ZERO
		if wanted == Vector2.ZERO:
			return
		_begin_attack(wanted)
		return
	var direction: Vector2 = snap_attack_direction(global_position.direction_to(nearest.global_position))
	_begin_attack(direction if direction != Vector2.ZERO else Vector2.RIGHT)

## 朝已吸附的方向起一刀，主控与AI共用起手计时。
func _begin_attack(direction: Vector2) -> void:
	_consume_blade_charge()
	_attack_dir = direction
	facing_suffix = _vector_to_facing_suffix(_attack_dir)
	_attack_elapsed = 0.0
	_attack_hit = false
	_thrust_hit_ids.clear()
	_attack_cooldown = get_attack_interval()
	CollectibleCombat.on_basic_attack(self, direction)

## 按真实普通刀扇、刀圈或突刺范围结算一次伤害，墙体不挡刀光。
func _resolve_slash() -> void:
	if not is_controlled and not ai_allow_melee:
		return
	## 队员按持械动画画完整刀光，命中只触发目标自身反馈。
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or not can_attack_enemy(enemy) or _slash_skips_enemy(enemy):
			continue
		var offset: Vector2 = enemy.global_position - global_position
		if _attack_contains(offset, _melee_body_reach(enemy)):
			_attack_enemy(enemy)
	## 第五层持久残骸：刀光按残骸表面最近点判定，只扣耐久，不触发击杀/吸血/充能。
	for node: Node in get_tree().get_nodes_in_group(&"chapter5_wreck"):
		if node.has_method(&"nearest_point") and _attack_contains((node.call("nearest_point", global_position) as Vector2) - global_position):
			node.call(&"receive_wreck_damage", get_attack_damage() * _attack_charge_multiplier, &"direct", "player")

## 刀光跳过判定：默认不跳过。碎骨托管覆盖为跳过反伤体，避免 AI 把刀留给会被反噬的目标。
func _slash_skips_enemy(_enemy: Enemy) -> bool:
	return false

## Height is independent from wall penetration; only empowered thrust reaches drones.
func can_attack_enemy(enemy: Enemy) -> bool:
	return enemy != null and enemy.can_receive_melee(self, role_id == "kingslayer" and attack_override == AttackOverride.THRUST)

## Save role-specific stocks through the same checkpoint forwarding hook as Skull.
func capture_role_state() -> Dictionary:
	if role_id == "w":
		return super.capture_role_state()
	return {"dodge_charges": dodge_charges, "recharge_elapsed": recharge_elapsed,
		"bloodthirst_kills": _bloodthirst_kills,
		"temporary_blood_shield": minf(temporary_blood_shield, shield_cells),
		"temporary_blood_shield_left": temporary_blood_shield_left,
		"last_stand_left": last_stand_left, "last_stand_used": last_stand_used,
		"last_stand_rescue_penalty": last_stand_rescue_penalty,
		"unscathed_hp_elapsed": unscathed_hp_elapsed, "unscathed_shield_elapsed": unscathed_shield_elapsed,
		"blade_charge_elapsed": blade_charge_elapsed}

## Restore the true room-entry stock against the current shared capacity.
func restore_role_state(state: Dictionary) -> void:
	_reset_blood_ledger()
	stolen_defense_bonus = 0.0
	if role_id == "w":
		super.restore_role_state(state)
	else:
		dodge_charges = clampi(int(state.get("dodge_charges", GameState.get_skill_capacity(effect_role()))), 0, GameState.get_skill_capacity(effect_role()))
		recharge_elapsed = maxf(0.0, float(state.get("recharge_elapsed", 0.0)))
		_bloodthirst_kills = maxi(0, int(state.get("bloodthirst_kills", 0)))
		temporary_blood_shield = clampf(float(state.get("temporary_blood_shield", 0.0)), 0.0, shield_cells)
		temporary_blood_shield_left = maxf(0.0, float(state.get("temporary_blood_shield_left", 0.0)))
		if temporary_blood_shield_left <= 0.0:
			_clear_temporary_blood_shield()
		last_stand_left = maxf(0.0, float(state.get("last_stand_left", 0.0)))
		last_stand_used = bool(state.get("last_stand_used", false))
		last_stand_rescue_penalty = bool(state.get("last_stand_rescue_penalty", false))
		var hold: float = _ks_stat("unscathed", "unscathed_seconds")
		unscathed_hp_elapsed = clampf(float(state.get("unscathed_hp_elapsed", 0.0)), 0.0, hold)
		unscathed_shield_elapsed = clampf(float(state.get("unscathed_shield_elapsed", 0.0)), 0.0, hold)
		blade_charge_elapsed = clampf(float(state.get("blade_charge_elapsed", 0.0)), 0.0, _ks_stat("charge", "charge_max_stacks"))
		_attack_charge_multiplier = 1.0
		_update_unscathed(0.0)

## 保留World射线查询供地图检查使用；近战不再以此限制伤害。
func _has_line_to(point: Vector2) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, point, 1)
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## 翻滚可打断挥刀，两者都保留进入动作前的步相。
func _is_blade_pose(animation: StringName) -> bool:
	var key: String = str(animation)
	return key.begins_with("attack_") or key.begins_with("dodge_") or key.begins_with("sprint_dodge_")


## 手动设置一次性动画帧，移动循环交给AnimatedSprite2D。
func _sync_pose(animation: StringName, progress: float) -> void:
	if body_sprite.sprite_frames == null or not body_sprite.sprite_frames.has_animation(animation):
		return
	if body_sprite.animation != animation:
		var previous_locomotion: bool = _is_locomotion_animation(body_sprite.animation)
		var next_locomotion: bool = _is_locomotion_animation(animation)
		var returning_from_action: bool = _is_blade_pose(body_sprite.animation)
		if previous_locomotion:
			var previous_count: int = body_sprite.sprite_frames.get_frame_count(body_sprite.animation)
			_saved_walk_phase = (float(body_sprite.frame) + body_sprite.frame_progress) / maxf(float(previous_count), 1.0)
		elif _is_blade_pose(animation) and not returning_from_action:
			_saved_walk_phase = 0.0
		body_sprite.play(animation)
		if progress < 0.0 and next_locomotion and (previous_locomotion or returning_from_action):
			var count: int = body_sprite.sprite_frames.get_frame_count(animation)
			var cursor: float = _saved_walk_phase * float(count)
			body_sprite.set_frame_and_progress(mini(int(cursor), count - 1), fmod(cursor, 1.0))
		else:
			body_sprite.set_frame_and_progress(0, 0.0)
	if progress >= 0.0:
		body_sprite.pause()
		var count: int = body_sprite.sprite_frames.get_frame_count(animation)
		var cursor: float = clampf(progress, 0.0, 0.999) * float(count)
		body_sprite.set_frame_and_progress(mini(int(cursor), count - 1), fmod(cursor, 1.0))
	elif not body_sprite.is_playing():
		body_sprite.play(animation)

## 开启或延长黑雾冲刺形态，同时附带扳机过载的360°刀圈并与冲刺同步结束。
func activate_sprint(duration: float = 6.0) -> void:
	if not is_downed and role_id == "kingslayer":
		sprint_time_left = maxf(sprint_time_left, duration)
		var was_spinning: bool = attack_override == AttackOverride.SPIN and attack_override_left > 0.0
		attack_override = AttackOverride.SPIN
		attack_override_left = maxf(attack_override_left, sprint_time_left) if was_spinning else sprint_time_left
		if not was_spinning:
			_spin_hit_left = 0.0
			_attack_elapsed = -1.0
			_attack_cooldown = 0.0

## 状态强化按角色转换：弑君者冲刺并带刀圈，W沿用浮游炮。
func apply_pickup(config: PickupConfig) -> bool:
	if is_downed or config == null:
		return false
	config = CollectibleCatalog.enhance_pickup(config)
	if last_stand_blocks_recovery() and (config.heal_amount > 0 or config.shield_cells > 0):
		return false
	if role_id == "kingslayer" and config.pickup_type == PickupConfig.PickupType.SPIRAL:
		activate_sprint(config.duration)
		_publish_pickup_notice(config, "黑雾冲刺＋360°刀圈（%.1f秒）" % sprint_time_left)
		return true
	if role_id == "kingslayer" and config.pickup_type in [PickupConfig.PickupType.RAPID, PickupConfig.PickupType.PIERCE]:
		## 状态强化已含刀圈：期间扳机过载与穿甲弹不叠加，道具留在地上。
		if sprint_time_left > 0.0:
			return false
		attack_override = AttackOverride.SPIN if config.pickup_type == PickupConfig.PickupType.RAPID else AttackOverride.THRUST
		attack_override_left = (5.0 if attack_override == AttackOverride.SPIN else 6.0) * float(config.get_meta(&"collectible_duration_scale", 1.0)) * (float(config.get_meta(&"wide_share_scale", 0.5)) if config.has_meta(&"wide_shared") else 1.0)
		_spin_hit_left = 0.0
		_attack_elapsed = -1.0
		_attack_cooldown = 0.0
		_publish_pickup_notice(config, ("持续360°刀圈（%.1f秒）" if attack_override == AttackOverride.SPIN else "强化突刺，伤害+1（%.1f秒）") % attack_override_left)
		return true
	var applied: bool = super.apply_pickup(config)
	if applied:
		_share_wide_pickup(config)
		_on_pickup_collected()
	return applied


## 广域II：拾取成功时把同一效果共享给附近队友（支援类道具自己会选受益者，跳过）。
## 队员读的是各自角色的 `wide` 系列，所以不会互相递归转发。
func _share_wide_pickup(config: PickupConfig) -> void:
	if config == null or config.pickup_type >= PickupConfig.PickupType.ALLY_SHIELD:
		return
	var radius: float = _role_stat("wide", "pickup_share_radius")
	if radius <= 0.0:
		return
	for node: Node in get_tree().get_nodes_in_group(&"squad_member"):
		var ally: Player = node as Player
		if ally == null or ally == self or bool(ally.get("is_downed")):
			continue
		if global_position.distance_to(ally.global_position) > radius:
			continue
		ally.apply_pickup(config)


## 拾取成功后的钩子（SkullActor 覆写：搜刮——短时间进一步扩大拾取范围）。
func _on_pickup_collected() -> void:
	pass


## 自己击杀敌人后的钩子（SkullActor 覆写：猎场；其他角色无该系列，天然不反应）。
func _on_own_kill(_enemy: Node) -> void:
	pass

## 队伍受击不发射单人player_died；倒地与闪避保护过滤。
func take_damage(amount: float, damage_kind: StringName = &"direct") -> void:
	if damage_kind == &"explosion":
		amount = maxf(0.0, amount - GameState.explosion_resistance)
		# 专家（W 专属）：受到的爆炸伤害上限（I 1 点 / II 0.5 点 / III 0 点）
		if GameState.has_effect(effect_role(), "expert"):
			amount = minf(amount, GameState.get_effect_stat(effect_role(), "explosion_cap"))
	if squad_manager != null and squad_manager.get("cinematic") == true:
		return
	if is_last_stand_active():
		return
	if is_downed or dev_invincible or is_invincible or collectible_switch_protected or amount <= 0:
		return
	if dodge_protection_left > 0.0:
		## 翻滚余雾期间挨到的攻击算一次"成功躲避"：擦弹减免下一格翻滚冷却
		_on_dodge_success()
		return
	if _try_thorns(amount, damage_kind):
		return
	if damage_kind == &"spell":
		amount = CombatRules.damage_after_magic_resistance(amount, get_magic_resistance())
		amount *= 1.0 + GameState.collectible_stat("arts_damage_taken_bonus", effect_role())
	else:
		amount = maxf(0.5, amount - get_defense())
	if amount <= 0.0:
		return
	## 安洁莉娜领域：防御/法抗结算后、回避与护盾前固定+0.5（倒地/无敌/翻滚保护已在上面返回）
	amount += OPERATOR_FIELDS.damage_bonus(self)
	amount = CombatRules.floor_party_damage(amount)
	if amount <= 0.0:
		return
	## 子类回避钩子（碎骨迷彩）：到这里已过滤无敌/倒地/翻滚保护且伤害已结算为正，只判定一次；
	## 回避成功时不扣血盾、不破隐匿、不报受伤事件、不进无敌帧，失败才继续伏击III与护盾流程。
	if _evade_resolved_hit(amount, damage_kind):
		return
	amount = preload("res://scene/combat/w_box_effects.gd").redirect(self, amount)
	if amount <= 0.0:
		_start_invincibility()
		return
	# 隐匿在受伤瞬间解除；伏击III 用它的返回值判定"这一击被完全抵消"
	if status.break_stealth() and _role_stat("ambush", "ambush_negate_damage") > 0.0:
		## 抵消 = 护盾与生命都不掉，也不进无敌帧（否则会白送一段无敌）
		return
	amount = CollectibleCombat.reduce_first_blast(self, amount, damage_kind)
	if amount <= 0.0:
		_start_invincibility()
		return
	amount = CombatRules.floor_party_damage(amount)
	if amount <= 0.0:
		return
	amount = _share_resolved_damage(amount, damage_kind)
	_apply_resolved_party_damage(amount, damage_kind)

## W与弑君者只向存活碎骨分担；碎骨自身受击由子类选择存活队友。
func _share_resolved_damage(amount: float, damage_kind: StringName) -> float:
	if effect_role() not in ["w", "kingslayer"]:
		return amount
	for member: Node in get_tree().get_nodes_in_group(&"squad_member"):
		if member == self or member.is_queued_for_deletion() or not member.has_method("effect_role") or str(member.call("effect_role")) != "skull":
			continue
		if member.has_method("share_ally_damage"):
			return float(member.call("share_ally_damage", self, amount, damage_kind))
	return amount

## 队友分担伤害直接扣血盾，避免再次判定防御、回避或连心递归。
func receive_shared_damage(amount: float, damage_kind: StringName = &"direct") -> void:
	amount = CombatRules.floor_party_damage(amount)
	if is_downed or current_hp <= 0.0 or is_last_stand_active() or amount <= 0.0:
		return
	status.break_stealth()
	_apply_resolved_party_damage(amount, damage_kind)

## 已结算的实际伤害共用护盾、免死、倒地与受伤事件入口。
func _apply_resolved_party_damage(amount: float, damage_kind: StringName) -> void:
	if amount <= 0.0:
		return
	# 护盾是伤害池：1 格吸收 1 点（防御已先结算）；溢出部分才进生命值
	var had_shield: bool = shield_cells > 0.0
	## C059 免死需要还原受击前的护盾与血盾。
	var shield_before: float = shield_cells
	var blood_shield_before: float = temporary_blood_shield
	var overflow: float = _absorb_damage_with_shields(amount)
	var broke_shield: bool = had_shield and shield_cells <= 0.0
	if overflow <= 0.0 or (had_shield and has_guardian()):
		_show_party_hit(true, broke_shield, damage_kind)
		PermanentUnlocks.on_party_damaged(self, damage_kind, broke_shield, 0.0, true)
		_start_invincibility()
		return
	if overflow >= current_hp and _guard_lethal_hit(shield_before, blood_shield_before):
		return
	current_hp = maxf(0.0, current_hp - overflow)
	PermanentUnlocks.on_party_damaged(self, damage_kind, broke_shield, overflow, current_hp > 0.0)
	hp_changed.emit(current_hp)
	if current_hp <= 0:
		var standing: bool = _begin_last_stand()
		_show_party_hit(false, broke_shield, damage_kind, not standing)
		if not standing:
			force_down()
	else:
		_show_party_hit(false, broke_shield, damage_kind)
		_start_invincibility()

## 荆棘按原始攻击严格小于防御判断，II才覆盖法术；反伤只归真实攻击者。
var _thorns_reflecting: bool = false ## 同步反伤链只回击一次，避免与星熊荆棘无限互反。

## 免伤仍可作用于反伤链，反击仅在最外层发起。
func _try_thorns(amount: float, kind: StringName) -> bool:
	var level: int = GameState.get_effect_level(effect_role(), "ks_thorns")
	if role_id != "kingslayer" or level <= 0 or amount <= 0.0 or amount >= get_defense() or (kind == &"spell" and level < 2):
		return false
	var attacker: Enemy = _incoming_attacker.get_ref() as Enemy if _incoming_attacker != null else null
	if not _thorns_reflecting and is_instance_valid(attacker) and not attacker.is_dead and attacker.get("team") != "support":
		_thorns_reflecting = true
		attacker._take_damage(GameState.get_role_series_stat("kingslayer", "thorns", "thorns_damage"), self, &"spell")
		_thorns_reflecting = false
	return true

## C059：当前主控受到致命伤害时免疫整次伤害（还原受击前生命与护盾），并获得无敌；
## 先于孤注等角色保命效果判断，事件决斗不触发。成功返回 true。
func _guard_lethal_hit(shield_before: float, blood_shield_before: float) -> bool:
	if not is_controlled or squad_manager == null or squad_manager.has_meta(&"event_duel") or not CollectibleCatalog.has_owned("C059"):
		return false
	var tree: SceneTree = get_tree()
	var room_path: String = tree.current_scene.scene_file_path if tree != null and tree.current_scene != null else ""
	if not CollectibleCatalog.consume_lethal_guard(GameState.collectible_room_key(room_path)):
		return false
	shield_cells = shield_before
	temporary_blood_shield = blood_shield_before
	shield_changed.emit(shield_cells)
	is_invincible = true
	invincible_time_left = maxf(invincible_time_left, float(CollectibleCatalog.parameter("C059", "lethal_guard_invulnerability", 3.0)))
	_set_blink_enabled(true)
	return true

## 已结算正伤害的回避判定：W 揭瓦II 台上闪避；SkullActor（迷彩）覆写。
## 调用前已过滤无敌/倒地/翻滚保护与0伤害，每次有效伤害只掷一次；成功不扣血盾、不破隐、不报受伤。
func _evade_resolved_hit(_amount: float, _damage_kind: StringName) -> bool:
	if role_id != "w" or not is_elevated:
		return false
	var chance: float = GameState.get_role_series_stat("w", "rooftop", "elevated_dodge_chance")
	if chance <= 0.0:
		return false
	var roll: float = 0.0
	if rooftop_roll_source.is_valid():
		roll = float(rooftop_roll_source.call())
	else:
		if _rooftop_rng == null:
			_rooftop_rng = RandomNumberGenerator.new()
			_rooftop_rng.randomize()
		roll = _rooftop_rng.randf()
	if roll >= chance:
		return false
	rooftop_dodges += 1
	return true

## 留下倒地身体和静态贴图，交给队伍管理器判断失败。
func force_down() -> void:
	if is_downed:
		return
	if role_id == "w":
		## 揭瓦倒地时同时清除高台占位和射击后坐。
		_w_recoil_left = 0.0
		_w_leave_platform()
	_clear_centurion_control()
	_reset_blade_effects()
	last_stand_left = 0.0
	_clear_temporary_blood_shield()
	if role_id == "kingslayer":
		_clear_prey()
	intercept_bonus_left = 0.0
	_relay_box_ref = null
	is_downed = true
	is_rescuing = false
	current_hp = 0
	_down_elapsed = 0.0
	_update_body_breath(0.0, false)
	_sync_pose(&"down", 0.0)
	velocity = Vector2.ZERO
	ai_move_input = Vector2.ZERO
	ai_shoot_input = Vector2.ZERO
	dodge_time_left = 0.0
	dodge_protection_left = 0.0
	attack_override = AttackOverride.NORMAL
	attack_override_left = 0.0
	_spin_hit_left = 0.0
	sprint_time_left = 0.0
	_attack_elapsed = -1.0
	_set_blink_enabled(false)
	armed_effected_sprite.hide()
	hp_changed.emit(0)
	member_downed.emit(self)

## 救援和清房默认恢复一滴血（C060 救援、C058 全队复起由调用方传入），并给短暂复活保护（基础1.5秒 + C047延长）；非倒地调用不续时。
func revive(hp: float = 1.0) -> void:
	if not is_downed:
		return
	_clear_centurion_control()
	last_stand_used = false
	last_stand_rescue_penalty = false
	last_stand_left = 0.0
	status.clear()
	is_downed = false
	is_rescuing = false
	current_hp = clampf(hp, 1.0, float(get_max_health()))
	is_invincible = true
	invincible_time_left = REVIVE_PROTECTION_SECONDS + CollectibleCatalog.stat("revive_invulnerability_bonus")
	hp_changed.emit(current_hp)
	member_revived.emit(self)

## 测试重置还原生命、闪避和形态。
func reset_member() -> void:
	_reset_blood_ledger()
	if role_id == "w":
		reset_w_room_effects()
	stolen_defense_bonus = 0.0
	_reset_blade_effects()
	if role_id == "w":
		_w_leave_platform()
		mount_cooldown = 0.0
		rooftop_stealth_wait = 0.0
	_clear_centurion_control()
	last_stand_left = 0.0
	last_stand_used = false
	last_stand_rescue_penalty = false
	execution_crit_penalty_left = 0.0
	execution_chain_running = false
	intercept_bonus_left = 0.0
	_relay_box_ref = null
	_clear_temporary_blood_shield()
	status.clear()
	if role_id == "kingslayer":
		_clear_prey()
	visual_facing = facing_suffix
	_pending_visual_facing = facing_suffix
	_visual_facing_time = 0.0
	ai_allow_melee = true
	ai_attack_target = null
	ai_attack_dir = Vector2.ZERO
	velocity = Vector2.ZERO
	is_downed = false
	is_rescuing = false
	current_hp = get_max_health()
	dodge_charges = GameState.get_skill_capacity(effect_role())
	bomb_cells = GameState.get_skill_capacity(effect_role())
	bomb_recharge_left = 0.0
	recharge_elapsed = 0.0
	attack_override = AttackOverride.NORMAL
	attack_override_left = 0.0
	_spin_hit_left = 0.0
	sprint_time_left = 0.0
	dodge_time_left = 0.0
	dodge_protection_left = 0.0
	_attack_elapsed = -1.0
	_attack_cooldown = 0.0
	manual_attack_input = Vector2.ZERO
	is_invincible = false
	invincible_time_left = 0.0
	shield_cells = 0.0
	speed_buff_time_left = 0.0
	rapid_buff_time_left = 0.0
	form_buff_time_left = 0.0
	damage_buff_time_left = 0.0
	pierce_buff_time_left = 0.0
	temp_damage_bonus = 0
	bullet_pierce = 0
	_regen_pending = 0
	_regen_time_left = 0.0
	currunt_form_mode = PickupConfig.PlayFormMode.NORMAL
	currunt_shot_pattern = PickupConfig.ShotPattern.NORMAL
	currrunt_move_speed_multiplier = base_move_speed_multiplier
	rapid_fire_rate_multiplier = DEFAULT_FIRE_RATE_MULTIPULIER
	form_fire_rate_multiplier = DEFAULT_FIRE_RATE_MULTIPULIER
	shooting_timer.stop()
	ai_move_input = Vector2.ZERO
	ai_shoot_input = Vector2.ZERO
	_set_blink_enabled(false)
	hp_changed.emit(current_hp)
	shield_changed.emit(0.0)
## 队伍恢复使用各自生命上限；其余临时效果仍复用父类。
func _update_pickup_effects(delta: float) -> void:
	if is_last_stand_active():
		_regen_pending = 0
		_regen_time_left = 0.0
	if attack_override_left > 0.0:
		attack_override_left = maxf(0.0, attack_override_left - delta)
		if attack_override_left <= 0.0:
			attack_override = AttackOverride.NORMAL
			_attack_elapsed = -1.0
			_attack_cooldown = 0.0
			_attack_charge_multiplier = 1.0
	## 父类使用虚拟 get_max_health 与统一 receive_healing，不截获同一治疗事件。
	super._update_pickup_effects(delta)
## W为3心、弑君者为4心，医疗不降低或截断队员生命。
func get_max_health() -> int:
	return max_hp + GameState.get_max_health_bonus(effect_role())

## 特化攻击的真实纵向范围同时供AI、视觉与伤害判定使用。
func get_attack_radius() -> float:
	var radius: float = sprint_range if sprint_time_left > 0.0 else melee_range
	if role_id == "kingslayer":
		radius *= 1.0 + _ks_stat("long_blade", "blade_range_bonus") + blood_ledger_bonus()
	return radius * 2.0 if attack_override == AttackOverride.THRUST else radius

## 刀圈持续伤害节奏与普通起刀节奏统一供威胁估算使用。
func get_attack_interval() -> float:
	return get_normal_attack_interval() / 1.35 if attack_override == AttackOverride.SPIN else get_normal_attack_interval()

## 蓄力每层使用当前普通攻击间隔，刀圈额外频率不加速蓄力。
func get_normal_attack_interval() -> float:
	if role_id == "kingslayer":
		return melee_interval / maxf(0.01, 1.0 + GameState.collectible_stat("attack_speed_bonus", effect_role()) + CollectibleCombat.full_shield_attack_speed(self) + blood_ledger_bonus() - _ks_stat("long_blade", "blade_attack_penalty"))
	return melee_interval

## 当前每次近战伤害，突刺期间额外+1，供结算与AI共用。
func get_attack_damage() -> float:
	var base: float = sprint_damage if sprint_time_left > 0.0 else melee_damage
	var penalty: float = _ks_stat("assassin", "nonstealth_attack_penalty") if not status.is_stealthed() else 0.0
	return maxf(0.0, base + _ks_stat("unscathed", "unscathed_damage") * get_unscathed_multiplier() + GameState.get_damage_bonus(effect_role()) + GameState.get_challenger_damage(effect_role()) + temp_damage_bonus + (1 if attack_override == AttackOverride.THRUST else 0) - penalty)

## 近战结算的防御系数：只有碎骨的穿甲弹会无视部分防御，其余角色完全遵守。
func get_defense_scale() -> float:
	return 1.0

## 贴图和逐段命中共用后移量、伸展长度、半宽，收招不再扩大命中区。
func thrust_dimensions(elapsed: float) -> Vector3:
	var progress: float = clampf((elapsed - THRUST_START) / (THRUST_HIT - THRUST_START), 0.0, 1.0)
	var extension: float = 1.0 - pow(1.0 - progress, 2.0)
	var length: float = lerpf(18.0, get_attack_radius(), extension)
	var advance: float = lerpf(-24.0, 0.0, extension)
	var width: float = 16.0 if sprint_time_left > 0.0 else 12.0
	return Vector3(advance, length, width)

## 保留原有的刀锋扫掠判定，采样精度与画面帧数独立。
func get_thrust_blade_polygon(elapsed: float, inner_ratio: float = 0.88, outer_ratio: float = 1.0, half_angle: float = 50.0) -> PackedVector2Array:
	var dimensions: Vector3 = thrust_dimensions(elapsed)
	var advance: float = dimensions.x
	var length: float = dimensions.y
	var width: float = dimensions.z
	var base: float = sprint_range if sprint_time_left > 0.0 else melee_range
	var stretch: Vector2 = Vector2(length / (base * (1.0 - cos(deg_to_rad(50.0)))), width / (base * sin(deg_to_rad(50.0))))
	var shift: Vector2 = Vector2(advance - base * cos(deg_to_rad(50.0)) * stretch.x, 0.0)
	var points: PackedVector2Array = PackedVector2Array()
	var inside: PackedVector2Array = PackedVector2Array()
	var steps: int = maxi(16, int(ceil(half_angle * 2.0 / 6.0)))
	for index: int in range(steps + 1):
		var fraction: float = float(index) / float(steps)
		var direction: Vector2 = Vector2.from_angle(deg_to_rad(lerpf(-half_angle, half_angle, fraction)))
		var inner_radius: float = base * outer_ratio - base * (outer_ratio - inner_ratio) * sin(fraction * PI)
		points.append(direction * base * outer_ratio * stretch + shift)
		inside.append(direction * inner_radius * stretch + shift)
	inside.reverse()
	points.append_array(inside)
	return points

## 沿推进过程采样，刀尖每步不超过1.5px，覆盖低帧率跨越。
func _thrust_sweep_polygons(from_time: float, to_time: float) -> Array[PackedVector2Array]:
	var polygons: Array[PackedVector2Array] = []
	if to_time < THRUST_START or from_time > THRUST_HIT:
		return polygons
	var begin: float = clampf(from_time, THRUST_START, THRUST_HIT)
	var finish: float = clampf(to_time, THRUST_START, THRUST_HIT)
	var first_progress: float = (begin - THRUST_START) / (THRUST_HIT - THRUST_START)
	var last_progress: float = (finish - THRUST_START) / (THRUST_HIT - THRUST_START)
	var tip_delta: float = (get_attack_radius() + 6.0) * (pow(1.0 - first_progress, 2.0) - pow(1.0 - last_progress, 2.0))
	var steps: int = maxi(1, int(ceil(tip_delta / THRUST_PIXEL_MARGIN)))
	for index: int in range(steps + 1):
		polygons.append(get_thrust_blade_polygon(lerpf(begin, finish, float(index) / float(steps))))
	return polygons

## AI读取完整月牙推进包络，不再使用与刀光不符的倒V三角。
func get_thrust_polygon() -> PackedVector2Array:
	var points: PackedVector2Array = PackedVector2Array()
	for polygon: PackedVector2Array in _thrust_sweep_polygons(THRUST_START, THRUST_HIT):
		points.append_array(polygon)
	return Geometry2D.convex_hull(points)

## 使用敌人真实身体碰撞半径；不借用触碰伤害或爆炸范围放大目标。
func get_thrust_target_radius(enemy: Enemy) -> float:
	var collider: CollisionShape2D = enemy.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collider != null and collider.shape is CircleShape2D:
		return (collider.shape as CircleShape2D).radius * maxf(absf(collider.global_scale.x), absf(collider.global_scale.y))
	return 0.0

## 月牙栅格与敌人身体圆相交即命中，尖端不要求敌人中心压在线上。
func _thrust_polygon_contains(polygon: PackedVector2Array, point: Vector2, radius: float) -> bool:
	if Geometry2D.is_point_in_polygon(point, polygon):
		return true
	for index: int in range(polygon.size()):
		var closest: Vector2 = Geometry2D.get_closest_point_to_segment(point, polygon[index], polygon[(index + 1) % polygon.size()])
		if point.distance_squared_to(closest) <= radius * radius:
			return true
	return false

## 供AI对线与起刀预估使用实际扫掠几何，方向仍吸附八向。
func can_thrust_hit(offset: Vector2, radius: float = 0.0, direction: Vector2 = Vector2.ZERO) -> bool:
	var heading: Vector2 = _attack_dir if direction == Vector2.ZERO else direction
	var local_point: Vector2 = offset.rotated(-heading.angle())
	for polygon: PackedVector2Array in _thrust_sweep_polygons(THRUST_START, THRUST_HIT):
		if _thrust_polygon_contains(polygon, local_point, radius + THRUST_PIXEL_MARGIN):
			return true
	return false

## 前进的刀锋逐帧扫掠，每次刺击可贯穿多个敌人但每人最多受伤一次。
func _resolve_thrust(from_time: float, to_time: float) -> void:
	if not is_controlled and not ai_allow_melee:
		return
	var polygons: Array[PackedVector2Array] = _thrust_sweep_polygons(from_time, to_time)
	if polygons.is_empty():
		return
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or not can_attack_enemy(enemy) or _thrust_hit_ids.has(enemy.get_instance_id()):
			continue
		var point: Vector2 = (enemy.global_position - global_position).rotated(-_attack_dir.angle())
		var radius: float = get_thrust_target_radius(enemy) + THRUST_PIXEL_MARGIN
		for polygon: PackedVector2Array in polygons:
			if _thrust_polygon_contains(polygon, point, radius):
				_thrust_hit_ids[enemy.get_instance_id()] = true
				_attack_enemy(enemy)
				break

## 刀圈覆盖360度，刺击使用真实月牙扫掠，普通攻击保留100度刀扇。
## reach 为目标身体余量：弑君者按敌人身体圆与刀扇／刀圈相交命中，其余角色传0保持中心判定。
func _attack_contains(offset: Vector2, reach: float = 0.0) -> bool:
	if attack_override == AttackOverride.THRUST:
		return can_thrust_hit(offset, reach)
	var distance: float = offset.length()
	if distance > get_attack_radius() + reach:
		return false
	if attack_override == AttackOverride.SPIN or distance < 1.0 or distance <= reach:
		return true
	var half_angle: float = deg_to_rad(50.0)
	var angle: float = _attack_dir.angle_to(offset)
	if absf(angle) <= half_angle:
		return true
	## 扇区之外：身体圆到最近刀扇边缘线段的距离不超过余量也算擦中。
	var edge: Vector2 = _attack_dir.rotated(half_angle * signf(angle))
	var along: float = clampf(offset.dot(edge), 0.0, get_attack_radius())
	return offset.distance_to(edge * along) <= reach

## 弑君者普通刀扇与刀圈的目标余量：敌人身体半径加擦中容差；其他角色与刺击（自带身体扫掠）不放宽。
func _melee_body_reach(enemy: Enemy) -> float:
	if role_id != "kingslayer" or attack_override == AttackOverride.THRUST:
		return 0.0
	return get_thrust_target_radius(enemy) + MELEE_HIT_MARGIN

## AI跑步朝向持续0.12秒才切换，真人、挥刀和翻滚始终即时显示。
func _update_visual_facing(delta: float, candidate: StringName, immediate: bool) -> void:
	if immediate:
		visual_facing = candidate
		_pending_visual_facing = candidate
		_visual_facing_time = 0.0
		return
	if candidate == visual_facing:
		_pending_visual_facing = candidate
		_visual_facing_time = 0.0
		return
	if candidate != _pending_visual_facing:
		_pending_visual_facing = candidate
		_visual_facing_time = 0.0
	_visual_facing_time += delta
	if _visual_facing_time >= 0.12:
		visual_facing = candidate
		_visual_facing_time = 0.0

## 只有移动循环保留步相，一次性攻击和倒地仍按真实动作计时。
func _is_locomotion_animation(animation: StringName) -> bool:
	var name_value: String = str(animation)
	return name_value.begins_with("normal_") or name_value.begins_with("armed_") or (name_value.begins_with("sprint_") and not name_value.begins_with("sprint_dodge_"))

## W动画采用稳定显示朝向，射击方向仍由原输入独立决定。
func _update_animation() -> void:
	var animation: StringName = StringName("%s_%s" % [_get_animation_prefix(), visual_facing])
	if velocity.length_squared() < 1.0:
		animation = StringName("idle_%s" % visual_facing)
	if body_sprite.sprite_frames == null:
		return
	if not body_sprite.sprite_frames.has_animation(animation):
		animation = StringName("normal_%s" % visual_facing)
	_sync_pose(animation, 0.0 if velocity.length_squared() < 1.0 else -1.0)


# =============================================================================
# 弑君者效果链：暴击 → 狼牙（破防/处决/连击）→ 击杀触发（血盾/收刀/余势/擦弹）
# =============================================================================

## 收刀的短时移速（未获得该效果或已过期时恒为 1.0）。
func kill_speed_multiplier() -> float:
	if kill_speed_left <= 0.0:
		return 1.0
	return 1.0 + kill_speed_bonus


## 一次成功的躲避（翻滚余雾期间挨到攻击）：擦弹减免充能、绕袭提升下次暴击、挑衅吸引攻击来源。
func _on_dodge_success() -> void:
	var discount: float = _ks_stat("grace", "dodge_cd_discount")
	if discount > 0.0:
		dodge_cd_discount_left = maxf(dodge_cd_discount_left, discount)
	## 绕袭I/II/III：成功躲避后提高下一次攻击的暴击（III 也提高得更多）
	var crit_bonus: float = _ks_stat("raid", "dodge_crit_chance")
	if crit_bonus > 0.0:
		next_attack_crit_bonus = maxf(next_attack_crit_bonus, crit_bonus)
		next_attack_crit_damage_bonus = maxf(next_attack_crit_damage_bonus, _ks_stat("raid", "dodge_crit_damage"))
	## 挑衅：让附近敌人短时间优先攻击弑君者
	var taunt_radius: float = _ks_stat("provoke", "taunt_radius")
	var taunt_seconds: float = _ks_stat("provoke", "taunt_seconds")
	if taunt_radius > 0.0 and taunt_seconds > 0.0:
		for node: Node in get_tree().get_nodes_in_group(&"enemy"):
			var enemy: Enemy = node as Enemy
			if enemy == null or enemy.is_dead:
				continue
			if global_position.distance_to(enemy.global_position) <= taunt_radius and enemy.has_method("taunt"):
				enemy.call("taunt", self, taunt_seconds)


## 翻滚穿过敌人：绕袭（暴击收益/晕眩）、踏敌（击退）、追猎（标记猎物 / 延长隐匿）。
func _check_roll_through() -> void:
	var radius: float = _collision_reach()
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead:
			continue
		if _roll_through_ids.has(enemy.get_instance_id()):
			continue
		if global_position.distance_to(enemy.global_position) > radius:
			continue
		_roll_through_ids[enemy.get_instance_id()] = true
		_on_roll_through(enemy)


## 本角色的判定半径（敌人碰撞半径 + 自身半径），穿敌判定比"贴身"宽松一点。
func _collision_reach() -> float:
	return 14.0


func _on_roll_through(enemy: Enemy) -> void:
	if enemy == null:
		return
	## 永久解锁「追猎」：记录穿过时刻，3 秒内击杀才计数（只认弑君者，不依赖追猎本身）。
	PermanentUnlocks.on_roll_through(self, enemy)
	## 截击先于绕袭III晕眩结算：打断准备是独立结果，失败也不影响后面的既有控制。
	_try_intercept(enemy)
	## 绕袭：翻滚穿过敌人也提高下一次攻击的暴击；III 额外让被穿过的敌人晕眩
	var crit_bonus: float = _ks_stat("raid", "dodge_crit_chance")
	if crit_bonus > 0.0:
		next_attack_crit_bonus = maxf(next_attack_crit_bonus, crit_bonus)
		next_attack_crit_damage_bonus = maxf(next_attack_crit_damage_bonus, _ks_stat("raid", "dodge_crit_damage"))
	var stun_seconds: float = _ks_stat("raid", "dodge_stun_seconds")
	if stun_seconds > 0.0 and enemy.has_method("apply_stun"):
		enemy.call("apply_stun", stun_seconds)
	## 踏敌：穿过时轻微击退
	var knockback: float = _ks_stat("tread", "roll_knockback")
	if knockback > 0.0 and enemy.has_method("knock_back"):
		var direction: Vector2 = global_position.direction_to(enemy.global_position)
		enemy.call("knock_back", direction if direction != Vector2.ZERO else Vector2.RIGHT, knockback)
	## 追猎II穿过当前猎物停狂暴；III只穿过当前猎物才延长隐匿。
	var was_prey: bool = is_prey(enemy)
	if _ks_stat("hunt", "prey_on_roll") > 0.0:
		if not was_prey:
			_mark_prey(enemy)
		elif _ks_stat("hunt", "suppress_enrage_seconds") > 0.0:
			enemy.call("suppress_prey_enrage", _ks_stat("hunt", "suppress_enrage_seconds"))
	var extend: float = _ks_stat("hunt", "stealth_extend_seconds")
	if was_prey and extend > 0.0 and status.is_stealthed():
		apply_stealth(status.stealth_time_left + extend)


## 标记猎物（会清掉上一个猎物的标记与它身上的叉）。
func _mark_prey(enemy: Enemy) -> void:
	_clear_prey()
	if enemy == null or not is_instance_valid(enemy):
		return
	prey_id = enemy.get_instance_id()
	enemy.set_meta(&"prey", true)
	enemy.call("set_prey_enrage", _ks_stat("hunt", "prey_enrage") > 0.0)
	_attach_prey_mark(enemy)


## 给猎物挂上「叉」标记（月牙缩小交叉；作为敌人子节点跟随，死亡一起消失）。
func _attach_prey_mark(enemy: Enemy) -> void:
	if enemy == null or not is_instance_valid(enemy) or enemy.get_node_or_null("PreyMark") != null:
		return
	var mark: Node2D = PREY_MARK_SCRIPT.new() as Node2D
	mark.name = "PreyMark"
	enemy.add_child(mark)


## 清除猎物标记与记录。
func _clear_prey() -> void:
	var previous_id: int = prey_id
	prey_id = 0
	if previous_id == 0 or not is_instance_id_valid(previous_id):
		return
	var node: Node = instance_from_id(previous_id) as Node
	if node == null:
		return
	if node.has_meta(&"prey"):
		node.remove_meta(&"prey")
	if node.has_method("set_prey_enrage"):
		node.call("set_prey_enrage", false)
	var mark: Node = node.get_node_or_null("PreyMark")
	if mark != null:
		mark.queue_free()


## 该敌人是不是**自己**当前的猎物（prey_id 是每个成员各自的归属，meta 只是共享的显示标记）。
func is_prey(enemy: Node) -> bool:
	return enemy != null and is_instance_valid(enemy) and int(prey_id) != 0 \
		and int(prey_id) == enemy.get_instance_id()


## 弑君者的攻击结算：暴击（狼牙I/绕袭/暗杀加成）→ 狼牙II/III/IV → 乘危贝塔。
func _attack_enemy(enemy: Enemy) -> void:
	if enemy == null or enemy.is_dead:
		return
	var role: String = effect_role()
	var chance_bonus: float = next_attack_crit_bonus + GameState.get_crit_chance_bonus(role) + get_unscathed_crit_bonus() + backstab_crit_bonus(enemy) ## 看破/挑战者：统一暴击读取链
	if execution_crit_penalty_left > 0.0:
		chance_bonus -= _ks_stat("wolf_fang", "execution_crit_penalty")
	var damage_bonus_flat: float = 0.0
	## 暗杀：隐匿状态下的攻击与暴击收益
	if status.is_stealthed():
		damage_bonus_flat = _ks_stat("assassin", "stealth_damage")
		chance_bonus += _ks_stat("assassin", "stealth_crit_chance")
	var damage_bonus_crit: float = next_attack_crit_damage_bonus + GameState.get_crit_damage_bonus(role) + (
		_ks_stat("assassin", "stealth_crit_damage") if status.is_stealthed() else 0.0)
	## 狼牙I：攻击破防状态的敌人时提高暴击率
	var target_broken: bool = enemy.has_method("has_defense_break") and bool(enemy.call("has_defense_break"))
	if target_broken:
		chance_bonus += _ks_stat("wolf_fang", "crit_chance_vs_break")
	var is_crit: bool = CombatRules.roll_crit(role, chance_bonus)
	next_attack_crit_bonus = 0.0
	next_attack_crit_damage_bonus = 0.0
	var multiplier: float = CombatRules.crit_damage(role, damage_bonus_crit) if is_crit else 1.0
	## 截击II令牌 / 裂伤II：都进入本次近战原始攻击值，再走原暴击与防御公式（不另外扣生命）。
	## 裂伤只读命中前已存在的流血，首次施加的这一刀不追溯加成。
	var pre_bleed: bool = enemy.has_bleed()
	var intercept_bonus: float = intercept_bonus_damage if intercept_bonus_left > 0.0 else 0.0
	var bleed_bonus: float = _ks_stat("laceration", "bleed_melee_bonus") if pre_bleed else -_ks_stat("laceration", "unbled_melee_penalty")
	var damage: float = maxf(0.0, get_attack_damage() + damage_bonus_flat + intercept_bonus + bleed_bonus) * _attack_charge_multiplier * multiplier
	var initial_break: bool = _melee_initial_break_ready(enemy)
	var receipt: int = enemy.damage_receipt_serial
	_deal_melee_damage(enemy, damage, is_crit)
	## 暴击击杀只认这一刀本身致死；之后的裂伤收割/处决等派生伤害致死不能冒充暴击击杀。
	var killed_by_hit: bool = enemy.is_dead
	if enemy.damage_receipt_serial != receipt:
		if attack_override == AttackOverride.NORMAL and is_instance_valid(_effects):
			_effects.call("play_contact_chip", enemy.global_position)
		if intercept_bonus > 0.0:
			intercept_bonus_left = 0.0 ## 只消费在第一个实际受理的目标上；无敌/无效命中不消费
		_apply_laceration(enemy, pre_bleed)
	## 骨斩（碎骨核心）：近战攻击施加破防与减速（其他角色该系列为 0，天然不生效）
	var bone_break: int = int(round(_ks_stat("bone_slash", "break_levels")))
	if bone_break > 0 and not enemy.is_dead and enemy.has_method("apply_defense_break"):
		enemy.call("apply_defense_break", bone_break)
		_apply_break_slow(enemy)
		_on_defense_break_applied()
	_try_execution(enemy)
	_apply_melee_initial_break(enemy, initial_break, receipt)
	if is_crit and killed_by_hit:
		_mark_crit_kill(enemy) ## 处决致死在 _try_execution 内自行标记（处决本身必定暴击）


## C050：只看本次近战伤害前的状态——持有藏品、弑君者/碎骨直接近战、目标存活且尚未破防。
func _melee_initial_break_ready(enemy: Enemy) -> bool:
	if role_id != "kingslayer" and role_id != "skullshatterer":
		return false
	return CollectibleCatalog.melee_initial_break_levels() > 0 and is_instance_valid(enemy) and not enemy.is_dead and not enemy.has_defense_break()


## C050：本次伤害被目标实际受理（回执递增）、目标存活且本次未被其他效果破防时施加一次；
## 已破防不加层不续时，不触发骨斩回调或处决，盾吸收/无敌拒绝由回执区分。
func _apply_melee_initial_break(enemy: Enemy, eligible: bool, receipt: int) -> void:
	if not eligible or not is_instance_valid(enemy) or enemy.is_dead:
		return
	if enemy.damage_receipt_serial == receipt or enemy.has_defense_break():
		return
	enemy.apply_defense_break(CollectibleCatalog.melee_initial_break_levels())


## 裂伤I~III：仅在直接近战被实际受理后调用。III 对"命中前已流血"的目标且本目标冷却就绪时，
## 先消耗旧流血并按未结算跳点×0.5固定结算，再开始每敌2秒冷却；目标仍存活才重新施加5秒流血。
## 收割本身不是新的一次近战，不再触发收割、暴击链或命中类藏品。
func _apply_laceration(enemy: Enemy, pre_bleed: bool) -> void:
	var seconds: float = _ks_stat("laceration", "bleed_seconds")
	if seconds <= 0.0 or not is_instance_valid(enemy) or enemy.is_dead:
		return
	var tick: float = _ks_stat("laceration", "bleed_tick_damage")
	var harvest_cooldown: float = _ks_stat("laceration", "bleed_harvest_cooldown")
	if pre_bleed and harvest_cooldown > 0.0 and enemy.bleed_harvest_left <= 0.0 and enemy.has_bleed():
		var total: float = enemy.consume_bleed()
		enemy.bleed_harvest_left = harvest_cooldown
		laceration_harvests += 1
		if total > 0.0:
			enemy.take_bleed_damage(total, self)
		if enemy.is_dead:
			return
	enemy.apply_bleed(self, seconds, tick)


## 截击I~III：翻滚真实穿过敌人时尝试打断其普通攻击准备；只有打断成功才开始同敌4秒冷却与II/III收益。
func _try_intercept(enemy: Enemy) -> void:
	var cooldown: float = _ks_stat("intercept", "intercept_cooldown")
	if cooldown <= 0.0 or enemy.is_dead or enemy.intercept_cooldown_left > 0.0:
		return
	if not enemy.try_interrupt_basic_attack():
		return
	enemy.intercept_cooldown_left = cooldown
	intercept_successes += 1
	var bonus_seconds: float = _ks_stat("intercept", "intercept_bonus_seconds")
	if bonus_seconds > 0.0:
		intercept_bonus_left = bonus_seconds
		intercept_bonus_damage = _ks_stat("intercept", "intercept_damage_bonus")
	var delay: float = _ks_stat("intercept", "intercept_windup_delay")
	if delay > 0.0:
		enemy.mark_next_windup_delay(delay)


# =============================================================================
# 揭瓦 / 交接（W 效果）：W 登上地图高台，台上移动准心投放小丑盒子；主控W与碎骨交换台上台下
# =============================================================================

## 高台准入：碎骨始终可以登台；W 需持有揭瓦I。台体只认此入口，不按角色名硬编码。
func can_mount_platform() -> bool:
	if role_id == "skullshatterer":
		return true
	return role_id == "w" and GameState.get_effect_level("w", "w_rooftop") >= 1

## 碎骨覆写：高台强化榴弹储能模式；W 没有该模式（台体强制下台时统一调用）。
func _sync_grenade_mode() -> void:
	pass

## 碎骨覆写（转进记录离开的高台）；W 离台无额外记录。
func note_platform_left(_from: Node) -> void:
	pass

## 揭瓦：完成上下台动作后的共享冷却（8秒），沿用上下台冷却倍率口径。
func w_platform_cooldown() -> float:
	var seconds: float = GameState.get_role_series_stat("w", "rooftop", "rooftop_platform_cd")
	return (seconds if seconds > 0.0 else 8.0) * GameState.platform_cooldown_multiplier("w")

## 主控 W 空格只响应新按下，持有揭瓦才占用这个键；主控弑君者空格／E翻滚。
func _unhandled_input(event: InputEvent) -> void:
	if not is_controlled or is_downed or not event is InputEventKey or not event.is_pressed() or event.is_echo():
		return
	if role_id == "kingslayer" and (InputActions.pressed(event, &"platform") or InputActions.pressed(event, &"skill")):
		request_manual_dodge()
		get_viewport().set_input_as_handled()
		return
	if role_id != "w":
		return
	if InputActions.pressed(event, &"platform") and can_mount_platform():
		request_w_platform_toggle()
		get_viewport().set_input_as_handled()

## W 上下台入口（主控与 AI 共用）；同时满足时优先尝试交接，交接失败再走普通上下台。
func request_w_platform_toggle() -> bool:
	if role_id != "w" or not can_mount_platform():
		return false
	if is_downed or is_being_displaced() or centurion_stun_left > 0.0 or status.is_stunned() or _transition_left > 0.0 or mount_cooldown > 0.0:
		return false
	if OPERATOR_FIELDS.airborne(self):
		return false ## 浮空中不能上下台或交接。
	if try_handoff():
		return true
	if is_elevated:
		if not is_instance_valid(platform) or not platform.try_dismount(self):
			return false
		_w_exit_platform()
		_transition_left = W_DISMOUNT_TIME
		return true
	var nearest: TacticalPlatform = _nearest_free_platform()
	if nearest == null or not nearest.try_mount(self):
		return false
	_w_enter_platform(nearest)
	return true

## 最近的空置高台；台体自己再校验可达距离、毁台与准入。
func _nearest_free_platform() -> TacticalPlatform:
	var nearest: TacticalPlatform = null
	var distance: float = INF
	for node: Node in get_tree().get_nodes_in_group(&"tactical_platform"):
		var candidate: TacticalPlatform = node as TacticalPlatform
		if candidate == null or (candidate.occupant != null and is_instance_valid(candidate.occupant.get_ref())):
			continue
		var gap: float = candidate.global_position.distance_to(global_position)
		if gap < distance:
			nearest = candidate
			distance = gap
	return nearest

## W 进入台上状态（台体已完成占位与落位）。
func _w_enter_platform(stand: TacticalPlatform) -> void:
	platform = stand
	is_elevated = true
	collision_mask &= ~16
	w_box_aim = global_position + Vector2(0.0, 48.0)
	_transition_left = W_MOUNT_TIME
	velocity = Vector2.ZERO

## W 离开台上状态（台体已释放占位）；同时收回本系列隐匿。
func _w_exit_platform() -> void:
	platform = null
	is_elevated = false
	collision_mask |= 16
	if rooftop_stealth_active:
		_end_rooftop_stealth(true)

## 倒地/重置/退出时尽量落在安全点并释放占位，不进入冷却。
func _w_leave_platform() -> void:
	if is_instance_valid(platform):
		var exit: Vector2 = platform.find_exit(self)
		if exit.is_finite():
			global_position = exit
		platform.release(self)
	if is_elevated or platform != null:
		_w_exit_platform()
	_transition_left = 0.0

## 场景卸载时不留下高台占位（碎骨有自己的覆写）。
func _exit_tree() -> void:
	if role_id == "w" and is_instance_valid(platform):
		platform.release(self)

## 揭瓦每帧：动作完成才进冷却并刷新III再次生效等待；然后维护隐匿状态机与准心。
func _update_w_rooftop(delta: float) -> void:
	mount_cooldown = maxf(0.0, mount_cooldown - delta)
	if _transition_left > 0.0:
		_transition_left = maxf(0.0, _transition_left - delta)
		if _transition_left <= 0.00001:
			_transition_left = 0.0
			mount_cooldown = w_platform_cooldown()
			rooftop_stealth_wait = 0.0 ## 成功完成上下台刷新揭瓦III的再次生效等待
	_update_rooftop_stealth(delta)
	_update_w_reticle()

## 台上 WASD 只移动准心（主控）；AI 直接写 w_box_aim，统一限制在准心射程内。
func _steer_w_box_aim(move: Vector2, delta: float) -> void:
	if not is_elevated:
		return
	if is_controlled:
		w_box_aim += move * W_AIM_SPEED * delta
	w_box_aim = global_position + (w_box_aim - global_position).limit_length(W_AIM_RANGE)

## 揭瓦III条件：W 在台上、未倒地，弑君者与碎骨都存活且中心距不超过半径（6身位）。
func rooftop_stealth_condition() -> bool:
	var radius: float = GameState.get_role_series_stat("w", "rooftop", "rooftop_stealth_radius")
	if radius <= 0.0 or not is_elevated or is_downed:
		return false
	var found: Dictionary = {}
	for node: Node in get_tree().get_nodes_in_group(&"squad_member"):
		var member: SquadActor = node as SquadActor
		if member == null or member == self or member.is_downed or member.current_hp <= 0.0:
			continue
		if (member.role_id == "kingslayer" or member.role_id == "skullshatterer") and member.global_position.distance_to(global_position) <= radius:
			found[member.role_id] = true
	return found.size() >= 2

## 揭瓦III状态机：条件满足且等待结束才生效；受伤（隐匿被打破）或条件失效即结束并开始5秒等待。
## 有效期间只维持一小段余量，不覆盖、不清除其他效果给的更长隐匿。
func _update_rooftop_stealth(delta: float) -> void:
	rooftop_stealth_wait = maxf(0.0, rooftop_stealth_wait - delta)
	var eligible: bool = rooftop_stealth_condition()
	if rooftop_stealth_active:
		if not status.is_stealthed():
			_end_rooftop_stealth(false)
		elif not eligible:
			_end_rooftop_stealth(true)
		else:
			status.apply_stealth(ROOFTOP_STEALTH_HOLD)
	elif eligible and rooftop_stealth_wait <= 0.0:
		rooftop_stealth_active = true
		status.apply_stealth(ROOFTOP_STEALTH_HOLD)

## 结束本系列隐匿：revoke 时只收回本系列维持的余量（剩余不超过余量才视为本系列的）。
func _end_rooftop_stealth(revoke: bool) -> void:
	rooftop_stealth_active = false
	var wait: float = GameState.get_role_series_stat("w", "rooftop", "rooftop_stealth_cooldown")
	rooftop_stealth_wait = wait if wait > 0.0 else 5.0
	if revoke and status.stealth_time_left <= ROOFTOP_STEALTH_HOLD + 0.001:
		status.break_stealth()

## 主控 W 台上显示盒子准心：合法落点青色、非法红色，圈为当前盒子爆炸半径。
func _update_w_reticle() -> void:
	var visible_now: bool = is_controlled and is_elevated and not is_downed
	if _w_reticle == null:
		if not visible_now:
			return
		_w_reticle = Node2D.new()
		_w_reticle.top_level = true
		_w_reticle.z_index = 9
		_w_reticle.draw.connect(_draw_w_reticle)
		add_child(_w_reticle)
	_w_reticle.visible = visible_now
	if visible_now:
		_w_reticle.global_position = w_box_aim
		_w_reticle.queue_redraw()

## 准心绘制。
func _draw_w_reticle() -> void:
	var color: Color = Color("70e0cf") if _valid_drop_floor(w_box_aim) else Color("ec6574")
	var radius: float = time_bomb_radius() ## 与实体爆炸半径同一份乘链，含全局爆炸缩放。
	_w_reticle.draw_arc(Vector2.ZERO, radius, 0, TAU, 32, Color(color, 0.5), 1)
	_w_reticle.draw_line(Vector2(-5, 0), Vector2(5, 0), color, 1)
	_w_reticle.draw_line(Vector2(0, -5), Vector2(0, 5), color, 1)

## 投放/榴弹落点必须是地图内合法地面（碎骨榴弹与W台上盒子共用）。
func _valid_drop_floor(point: Vector2) -> bool:
	if not point.is_finite():
		return false
	var ground: TileMapLayer = _get_ground_layer()
	if ground != null:
		var cell: Vector2i = ground.local_to_map(ground.to_local(point))
		if ground.get_cell_source_id(cell) < 0:
			return false
	var query: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
	query.position = point
	query.collision_mask = 1
	return get_world_2d().direct_space_state.intersect_point(query, 1).is_empty()

## 揭瓦：台上投到准心（动作中或非法落点不投、不消耗）；地面仍放在脚下。
func _time_bomb_point() -> Vector2:
	if role_id == "w" and (is_elevated or _transition_left > 0.0):
		if _transition_left > 0.0 or not _valid_drop_floor(w_box_aim):
			return Vector2(INF, INF)
		return w_box_aim
	return global_position

## 交接：只由主控 W 发起；W 与碎骨一人台上一人地面，地面者在能正常上该台的距离内，原子交换位置。
## 失败时任何一方都不移动、不消耗冷却；成功只让 W 进入上下台冷却，碎骨保留原有剩余冷却。
func try_handoff() -> bool:
	if role_id != "w" or not is_controlled or GameState.get_role_series_stat("w", "handoff", "handoff") <= 0.0:
		return false
	var skull: SquadActor = _handoff_partner()
	if skull == null or skull.is_elevated == is_elevated:
		return false
	var high: SquadActor = self if is_elevated else skull
	var low: SquadActor = skull if is_elevated else self
	var stand: TacticalPlatform = high.platform
	if not is_instance_valid(stand) or stand.destroyed or stand.occupant == null or stand.occupant.get_ref() != high:
		return false
	if not low.can_mount_platform() or low.global_position.distance_to(stand.global_position) > stand.interaction_radius:
		return false
	if not bool(skull.call("handoff_ready", not skull.is_elevated)):
		return false
	var landing: Vector2 = low.global_position
	stand.release(high)
	if not stand.try_mount(low):
		stand.try_mount(high) ## 回滚：台上者仍在台心，原样占回，不产生半交换
		return false
	high.global_position = landing
	if high == self:
		_w_exit_platform()
		_transition_left = W_DISMOUNT_TIME
		skull.call("handoff_mount", stand, landing)
	else:
		skull.call("handoff_dismount", stand)
		_w_enter_platform(stand)
	handoff_count += 1
	return true

## 交接对象：在队且存活的碎骨。
func _handoff_partner() -> SquadActor:
	for node: Node in get_tree().get_nodes_in_group(&"squad_member"):
		var member: SquadActor = node as SquadActor
		if member != null and member != self and member.role_id == "skullshatterer" and not member.is_downed and member.current_hp > 0.0:
			return member
	return null

# =============================================================================
# 接力（W 效果）：主控弑君者 / 地面碎骨定向近战点爆小丑盒子
# =============================================================================

## 接力资格读W的本局等级：I 只给弑君者，II 加上碎骨；引爆者本人不需要另外持有效果。
func _relay_allowed() -> bool:
	var key: String = "relay_kingslayer" if role_id == "kingslayer" else ("relay_skull" if role_id == "skullshatterer" else "")
	return not key.is_empty() and GameState.get_role_series_stat("w", "relay", key) > 0.0


## 盒子仍未爆、未被拆/回收/引信终结，才可以作为接力目标。
func _relay_box_valid(box: Node2D) -> bool:
	return box != null and is_instance_valid(box) and not box.is_queued_for_deletion() and box.get("_exploded") != true and box.get("_finished") != true


## 只有主控按住攻击方向（八向吸附）时才找盒子：输入±22.5°内、实际近战半径内、无墙遮挡，取最近一只。
func _relay_box_target() -> Node2D:
	if not is_controlled or is_downed or not _relay_allowed():
		return null
	var input: Vector2 = Input.get_vector("shoot_left", "shoot_right", "shoot_up", "shoot_down")
	if input == Vector2.ZERO:
		return null
	var direction: Vector2 = snap_attack_direction(input)
	var best: Node2D = null
	var best_gap: float = get_attack_radius()
	for node: Node in get_tree().get_nodes_in_group(&"w_time_bomb"):
		var box: Node2D = node as Node2D
		if not _relay_box_valid(box):
			continue
		var offset: Vector2 = box.global_position - global_position
		var gap: float = offset.length()
		if gap > best_gap:
			continue
		if gap > 0.5 and absf(direction.angle_to(offset)) > deg_to_rad(22.5):
			continue
		if not _has_line_to(box.global_position):
			continue
		best = box
		best_gap = gap
	if best != null:
		_attack_dir = direction
	return best


## 起手一次朝盒子的原近战动作；返回 false 时调用方照常自动索敌（没有输入方向就不点爆盒子）。
func _begin_relay_attack() -> bool:
	var box: Node2D = _relay_box_target()
	if box == null:
		return false
	_relay_box_ref = weakref(box)
	facing_suffix = _vector_to_facing_suffix(_attack_dir)
	_attack_elapsed = 0.0
	_attack_hit = false
	_thrust_hit_ids.clear()
	_attack_cooldown = get_attack_interval()
	CollectibleCombat.on_basic_attack(self, _attack_dir)
	return true


## 命中帧复核主控身份、范围、刀形、遮挡与盒子状态；只有抢到盒子的唯一终结结果才发放接力收益。
func _resolve_relay_box() -> void:
	var box: Node2D = _relay_box_ref.get_ref() as Node2D if _relay_box_ref != null else null
	_relay_box_ref = null
	if not _relay_box_valid(box) or not is_controlled or is_downed or not _relay_allowed():
		return
	var offset: Vector2 = box.global_position - global_position
	if offset.length() > get_attack_radius() or not _attack_contains(offset) or not _has_line_to(box.global_position):
		return
	if not bool(box.call("detonate_by_relay")):
		return
	relay_detonations += 1
	var protection: float = GameState.get_role_series_stat("w", "relay", "relay_protection_seconds")
	if protection > 0.0:
		is_invincible = true
		invincible_time_left = maxf(invincible_time_left, protection)
		_set_blink_enabled(true)
	var recharge_scale: float = GameState.get_role_series_stat("w", "relay", "relay_recharge_scale")
	if recharge_scale > 0.0:
		_relay_shorten_recharge(recharge_scale)


## 接力II：当前正在恢复的一格翻滚剩余时间 × scale；满格不发、不储存，也不递推到下一格。
func _relay_shorten_recharge(scale: float) -> void:
	if role_id != "kingslayer" or dodge_charges >= GameState.get_skill_capacity(effect_role()):
		return
	var remaining: float = maxf(0.0, get_dodge_recharge_duration() - recharge_elapsed)
	recharge_elapsed += remaining * (1.0 - scale)


const CRIT_HIT_STOP_SECONDS: float = 0.05 ## 主控暴击命中的细微卡肉（真实秒数，0 即关闭）
const EXECUTION_HIT_STOP_SECONDS: float = 0.12 ## 处决命中的明显卡肉，约为暴击的两倍多


## 狼牙III：这次攻击把目标破防推到阈值以上时，按破防等级发动一次处决（必定暴击）。
func _try_execution(enemy: Enemy) -> void:
	if enemy == null or enemy.is_dead or not enemy.has_method("defense_break_level"):
		return
	var role: String = effect_role()
	var threshold: int = int(round(GameState.get_role_series_stat(role, "wolf_fang", "execution_threshold")))
	if threshold <= 0:
		return
	var level: int = int(enemy.call("defense_break_level"))
	if level < threshold:
		return
	var raw_damage: float = get_attack_damage() * float(level) * CombatRules.crit_damage(role, GameState.get_crit_damage_bonus(role))
	if raw_damage <= 0.0:
		return
	_deal_melee_damage(enemy, raw_damage, true, true)
	execution_crit_penalty_left = _ks_stat("wolf_fang", "execution_crit_penalty_seconds")
	_play_execution_visual(enemy)
	if enemy.is_dead:
		_mark_crit_kill(enemy)
		_chain_execution(enemy, raw_damage)


## 处决的视觉：红色十字斩（复用强化态月牙，交叉先后出两次）。
func _play_execution_visual(enemy: Enemy) -> void:
	if _effects == null or not is_instance_valid(enemy) or not _effects.has_method("play_execution_cross"):
		return
	var direction: Vector2 = global_position.direction_to(enemy.global_position)
	_effects.call("play_execution_cross", direction, get_attack_radius(), enemy.global_position)


## 瞬移残影：在当前位置留一帧 0.5 秒的姿势残影（不跟随角色）。
func _spawn_teleport_afterimage() -> void:
	if _effects != null and _effects.has_method("spawn_afterimage"):
		_effects.call("spawn_afterimage")


const EXECUTION_CHAIN_HOP_SECONDS: float = 0.2 ## 连锁处决每跳之间的间隔，让每一下十字斩都看得见
var execution_chain_running: bool = false ## 连锁进行中：同一时间只跑一条链
var execution_chain_hop_seconds: float = EXECUTION_CHAIN_HOP_SECONDS ## 每跳间隔；测试置0即回到同步结算


## 狼牙IV：处决击杀后逐跳瞬移处决下一名敌人，每跳之间留 EXECUTION_CHAIN_HOP_SECONDS。
## 每跳伤害 = 首跳处决伤害逐跳衰减（×75%）＋ 本跳目标被消耗的破防按处决算法折算的伤害；
## 衰减基数只认首跳原始伤害，本跳新增的破防伤害不会滚进下一跳；各目标独立结算防御或法抗。
## 逐跳途中倒地／晕眩／被位移／换房即中断，不留下未结算的伤害。
func _chain_execution(origin: Enemy, raw_damage: float) -> void:
	if _ks_stat("wolf_fang", "execution_chain") <= 0.0 or execution_chain_running:
		return
	if not is_instance_valid(origin):
		return
	execution_chain_running = true
	var scale: float = _ks_stat("wolf_fang", "execution_chain_scale")
	var crit_multiplier: float = CombatRules.crit_damage(effect_role(), GameState.get_crit_damage_bonus(effect_role()))
	var carried: float = raw_damage ## 首跳原始伤害，只按它逐跳衰减
	var scene: Node = get_tree().current_scene
	## 逐跳是异步的：原目标可能在自己的死亡动画里被释放，只记实例ID与坐标，不持有节点引用。
	var exclude_id: int = origin.get_instance_id()
	var current: Vector2 = origin.global_position
	## 当前敌人数为自然上限，保证每个死亡目标最多经过一次而不限制连跳玩法。
	for step: int in range(get_tree().get_nodes_in_group(&"enemy").size()):
		## 先等一拍再落地：首跳的十字斩也要播完，否则四跳会挤在同一帧里。
		if execution_chain_hop_seconds > 0.0:
			await get_tree().create_timer(execution_chain_hop_seconds, false).timeout
		if not _chain_can_continue(scene):
			break
		var next_target: Enemy = _nearest_enemy_excluding(current, exclude_id)
		if next_target == null:
			break
		carried *= scale
		## 这一跳要消耗目标全部破防，所以把它的层数按处决算法折算成伤害加进来，不然层数等于白烧。
		var target_level: int = int(next_target.call("defense_break_level"))
		var hop_damage: float = carried
		if target_level > 0:
			hop_damage += get_attack_damage() * float(target_level) * crit_multiplier
		_spawn_teleport_afterimage()
		global_position = next_target.global_position
		_deal_melee_damage(next_target, hop_damage, true, true)
		_play_execution_visual(next_target)
		if not next_target.is_dead:
			break
		_mark_crit_kill(next_target)
		current = next_target.global_position
	execution_chain_running = false


## 逐跳期间的继续条件：还在场景、仍是同一房间、未倒地、未晕眩、未被位移。
func _chain_can_continue(scene: Node) -> bool:
	if not is_inside_tree() or get_tree().current_scene != scene:
		return false
	if is_downed:
		return false
	if status.is_stunned() or centurion_stun_left > 0.0:
		return false
	if is_being_displaced():
		return false
	return true


## 最近的、可打的敌人（排除自己刚处决掉的那个）。
func _nearest_enemy(from: Vector2, exclude: Enemy) -> Enemy:
	return _nearest_enemy_excluding(from, exclude.get_instance_id() if is_instance_valid(exclude) else 0)


## 按实例ID排除的同一套就近选择：异步连跳期间原目标可能已被释放，不能拿节点引用做比较。
func _nearest_enemy_excluding(from: Vector2, exclude_id: int) -> Enemy:
	var best: Enemy = null
	var best_distance: float = INF
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or enemy.get_instance_id() == exclude_id or not can_attack_enemy(enemy):
			continue
		var distance: float = from.distance_squared_to(enemy.global_position)
		if distance < best_distance:
			best_distance = distance
			best = enemy
	return best


## 处决与暴击击杀都算"暴击击杀"（处决必定暴击），供击杀事件总线读取。
func _mark_crit_kill(enemy: Enemy) -> void:
	if enemy != null and is_instance_valid(enemy):
		enemy.set_meta(&"killed_by_crit", true)


## 击杀事件总线回调（Enemy._die() 延迟调用）：收刀 / 追猎 / 乘危阿尔法 / 血盾 / 余势。
func on_enemy_killed(enemy: Node, killer: Node) -> void:
	record_w_room_kill(enemy, killer)
	_record_blood_ledger_kill(enemy, killer)
	if enemy == null or not is_instance_valid(enemy):
		return
	## 骨斩IV：任意破防敌人死亡（不分击杀者）→ 向其他破防敌人各射一枚榴弹。
	## 只有碎骨的 sk_bone_slash 带这个数值项，其他角色读出来恒为 0，天然不生效。
	if enemy.has_method("has_defense_break") and bool(enemy.call("has_defense_break")):
		_chain_grenades_on_break_death(enemy)
	if killer != self:
		return
	## 击杀钩子（SkullActor 覆写：猎场——位于高台时击杀敌人，在尸体处生成聚拢区）
	_on_own_kill(enemy)
	if is_last_stand_active():
		last_stand_left += _ks_stat("last_stand", "kill_extend_seconds")
	if _ks_stat("wolf_fang", "self_break_up") > 0.0 and enemy.has_method("has_defense_break") and bool(enemy.call("has_defense_break")):
		status.clear_break()
	## 收刀：击杀后短时间内移速提高（暴击与非暴击都算）
	var kill_bonus: float = _ks_stat("sheath", "kill_speed_bonus")
	if kill_bonus > 0.0:
		kill_speed_bonus = kill_bonus
		kill_speed_left = maxf(kill_speed_left, _ks_stat("sheath", "kill_speed_seconds"))
	## 追猎：击杀猎物 → 立刻结束翻滚冷却、给隐匿、自动续标下一个猎物
	## 注意：标记是挂在敌人身上的公共 meta，而"猎物"归属是每个成员各自的 prey_id。
	## 必须用 prey_id 判定，否则队友（W/碎骨）先跑这条回调时会把标记清掉，
	## 真正的猎人反而收不到自己的击杀收益（顺序依赖的隐性 bug）。
	if int(prey_id) != 0 and int(prey_id) == enemy.get_instance_id():
		_on_prey_killed(enemy)
	if not bool(enemy.get_meta(&"killed_by_crit", false)):
		return
	var threshold: int = int(_ks_stat("bloodthirst", "crit_kills"))
	if threshold > 0:
		_bloodthirst_kills += 1
		if _bloodthirst_kills >= threshold:
			_bloodthirst_kills -= threshold
			receive_healing(_ks_stat("bloodthirst", "crit_kill_heal"))
	## 乘危阿尔法：暴击击杀"正处于晕眩"的敌人 → 刷新附近其他晕眩敌人的晕眩时间
	var refresh_radius: float = _ks_stat("exploit_alpha", "stun_refresh_radius")
	var victim_stunned: bool = enemy.has_method("is_stunned") and bool(enemy.call("is_stunned"))
	if refresh_radius > 0.0 and victim_stunned:
		for node: Node in get_tree().get_nodes_in_group(&"enemy"):
			var other: Enemy = node as Enemy
			if other == null or other == enemy or other.is_dead:
				continue
			if global_position.distance_to(other.global_position) > refresh_radius:
				continue
			if other.is_stunned():
				if CombatRules.rng().randf() >= _ks_stat("exploit_alpha", "stun_end_chance"):
					other.refresh_stun()
				else:
					other.status.stun_time_left = 0.0
	## 血盾只提供有寿命的实际点数，不把常驻护盾转成临时护盾。
	var gain: float = _ks_stat("blood_shield", "shield_on_crit_kill")
	if gain > 0.0 and not last_stand_blocks_recovery():
		_grant_temporary_blood_shield(gain, _ks_stat("blood_shield", "temporary_shield_seconds"))
	## 余势：暴击击杀后下一次翻滚距离增加
	var dodge_scale: float = _ks_stat("momentum", "crit_kill_dodge_scale")
	if dodge_scale > 1.0:
		next_dodge_scale = dodge_scale


## 追猎：击杀猎物后的三段收益（结束翻滚冷却 / 隐匿 / 续标新猎物）。
func _on_prey_killed(enemy: Node) -> void:
	_clear_prey()
	var role: String = effect_role()
	if _ks_stat("hunt", "prey_on_roll") > 0.0:
		## "立即结束翻滚冷却" = 补回一格（不超过技能储存上限）
		dodge_charges = mini(GameState.get_skill_capacity(role), dodge_charges + 1)
		recharge_elapsed = 0.0
	var stealth_seconds: float = _ks_stat("hunt", "prey_stealth_seconds")
	if stealth_seconds > 0.0:
		apply_stealth(stealth_seconds)
	if _ks_stat("hunt", "prey_chain") > 0.0:
		var next_prey: Enemy = _nearest_enemy(global_position, enemy as Enemy)
		if next_prey != null:
			_mark_prey(next_prey)


## 本角色某效果的数值项（短名，如 raid / hunt / assassin / exploit_beta）。
func _ks_stat(short_id: String, stat_key: String) -> float:
	return _role_stat(short_id, stat_key)


## 本角色某效果的数值项（按短名取，如 wide / ambush / scavenge）；其他角色没有该系列时为 0。
func _role_stat(short_id: String, stat_key: String) -> float:
	return GameState.get_role_series_stat(effect_role(), short_id, stat_key)


## 施加破防后的减速（骨斩II）。
func _apply_break_slow(enemy: Enemy) -> void:
	var seconds: float = _ks_stat("bone_slash", "break_slow_seconds")
	if seconds <= 0.0 or not enemy.has_method("apply_external_slow"):
		return
	var multiplier: float = _ks_stat("bone_slash", "break_slow_multiplier")
	if multiplier <= 0.0:
		multiplier = 0.6
	enemy.call("apply_external_slow", multiplier, seconds)


## 施加破防之后的钩子（SkullActor 覆写：机动伽马——施加破防即清上下平台冷却）。
func _on_defense_break_applied() -> void:
	pass


## 骨斩IV 的连锁榴弹钩子（SkullActor 覆写：向其他破防敌人各射一枚）。
func _chain_grenades_on_break_death(_dead: Node) -> void:
	pass


# =============================================================================
# 防反：斩击抵消 / 反射敌方子弹（I 抵消、II 反射、III 反射命中后连锁）
# =============================================================================

## 这一发弹体现在是否真的会被防反窗口吃掉：类型、阵营、真实刀距三关同判。
## 与 `_update_bullet_deflect` 的扫描条件同源，供 AI 判断"窗口内到达的子弹不必交闪避"，
## 避免 AI 再抄一份判据把 Boss 弹等不可防反的弹体也算成安全。
func can_deflect_projectile(projectile: Node2D) -> bool:
	if role_id != "kingslayer" or is_downed or status.is_stunned() or centurion_stun_left > 0.0:
		return false
	if int(round(_ks_stat("counter", "deflect_level"))) <= 0:
		return false
	var bullet: RangedBullet = projectile as RangedBullet
	if bullet == null or not is_instance_valid(bullet) or bullet.is_queued_for_deletion():
		return false
	if not bullet.is_hostile_flight():
		return false
	## 与 _update_bullet_deflect 同一窗口：刀圈全程可弹，突刺从起刺算，普通斩击 0.08~0.30 秒。
	var window_start: float = THRUST_START if attack_override == AttackOverride.THRUST else 0.08
	if attack_override != AttackOverride.SPIN and not (_attack_elapsed >= window_start and _attack_elapsed <= 0.30):
		return false
	return global_position.distance_to(bullet.global_position) <= get_attack_radius()

## 每物理帧在斩击窗口内扫描敌方子弹（窗口与刀光可见区间一致：0.08~0.30 秒）。
func _update_bullet_deflect() -> void:
	if role_id != "kingslayer" or is_downed or status.is_stunned() or centurion_stun_left > 0.0:
		return
	var level: int = int(round(_ks_stat("counter", "deflect_level")))
	if level <= 0:
		return
	## 刀圈（扳机过载／状态强化冲刺）持续挥刀，全程可反弹；突刺从起刺开始计入反弹窗口。
	var window_start: float = THRUST_START if attack_override == AttackOverride.THRUST else 0.08
	var swinging: bool = _attack_elapsed >= window_start and _attack_elapsed <= 0.30
	if attack_override != AttackOverride.SPIN and not swinging:
		return
	var reach: float = get_attack_radius()
	for node: Node in get_tree().get_nodes_in_group(&"enemy_bullet"):
		var bullet: RangedBullet = node as RangedBullet
		if bullet == null or not is_instance_valid(bullet) or bullet.is_queued_for_deletion():
			continue
		## 与我方反射弹区分用统一口径：can_deflect_projectile 同判据，避免"AI 认为能防反、执行层却没吃"。
		if not bullet.is_hostile_flight():
			continue ## 已经是我方反射弹（正飞向敌人），不重复抵消
		if global_position.distance_to(bullet.global_position) > reach:
			continue
		_deflect_bullet(bullet, level)


## 单发处理：I 直接抵消；II/III 改成反射（III 优先朝最近的敌人并允许连锁）。
func _deflect_bullet(bullet: RangedBullet, level: int) -> void:
	PermanentUnlocks.on_bullet_deflected(self)
	if level <= 1:
		bullet.queue_free()
		return
	var damage_value: float = get_attack_damage()
	var chain: bool = level >= 3
	if chain:
		var target: Enemy = _nearest_enemy(bullet.global_position, null)
		if target != null:
			bullet.reflect_toward(self, damage_value, true, target.global_position)
			return
	bullet.reflect_back(self, damage_value, chain)


## 防反III：反射弹命中后，向周围最近的敌人再发射；没有其他敌人就朝弑君者射回来（乒乓）。
func on_reflected_bullet_hit(hit_position: Vector2, hit_enemy: Enemy, reflected_kind: StringName = &"projectile") -> void:
	if _ks_stat("counter", "deflect_level") < 3.0:
		return
	## 命中回调发生在物理 flush 期间，加节点必须延迟（见 README 的同类坑）
	_spawn_chain_bullet.call_deferred(hit_position, hit_enemy, reflected_kind)


## 连锁与乒乓回弹保留法术属性，避免下一跳变回物理伤害。
func _spawn_chain_bullet(hit_position: Vector2, hit_enemy: Enemy, reflected_kind: StringName = &"projectile") -> void:
	var parent: Node = get_parent()
	if parent == null:
		return
	var bullet: RangedBullet = RANGED_BULLET_SCENE.instantiate() as RangedBullet
	bullet.damage_kind = reflected_kind
	parent.add_child(bullet)
	bullet.global_position = hit_position
	var target: Enemy = _nearest_enemy(hit_position, hit_enemy)
	if target != null:
		bullet.reflect_toward(self, get_attack_damage(), true, target.global_position)
		return
	## 周围没有敌人 → 转向弑君者：重新成为他需要处理的攻击（可以被再次反射）
	if GameState.effect_drawbacks_removed("ks_counter"):
		bullet.queue_free()
		return
	bullet.return_to_player(global_position)

## 血刃的强化判定统一覆盖扳机过载、穿甲弹与黑雾形态。
func is_blood_blade_empowered() -> bool:
	return role_id == "kingslayer" and (attack_override_left > 0.0 or sprint_time_left > 0.0 or form_buff_time_left > 0.0)


## 当前每格翻滚充能耗时；强化期间血刃只增加一次0.5秒。
func get_dodge_recharge_duration() -> float:
	var penalty: float = _ks_stat("blood_blade", "buff_roll_recharge_penalty") if is_blood_blade_empowered() else 0.0
	return maxf(0.3, (1.0 if sprint_time_left > 0.0 else 2.0) - GameState.get_recharge_reduction(effect_role()) - dodge_cd_discount_left + penalty) * GameState.skill_cooldown_multiplier(effect_role())


## 行刑优先走真伤；尖锋先判低伤归零，再按物理/法术入口结算。
func _deal_melee_damage(enemy: Enemy, amount: float, is_crit: bool, execution: bool = false) -> void:
	var target_broken: bool = enemy.has_defense_break()
	var backstab: bool = is_backstab_target(enemy)
	var true_execution: bool = execution and _ks_stat("execution", "execution_true_damage") > 0.0
	var sharp: bool = is_crit and GameState.has_effect(effect_role(), "sharp_edge")
	var defense: float = enemy.get_defense()
	if sharp and _ks_stat("sharp_edge", "crit_defense_gate") > 0.0 and not true_execution and amount < defense:
		return
	var receipt: int = enemy.damage_receipt_serial
	var previous_attack: int = CollectibleCombat.begin_basic_attack(self)
	if true_execution:
		enemy._take_damage(amount, self, &"true", true)
	elif is_blood_blade_empowered() and _ks_stat("blood_blade", "buff_melee_spell") > 0.0:
		var penetration: float = _ks_stat("blood_blade", "crit_magic_penetration") if is_crit else 0.0
		enemy.take_spell_damage(amount, self, penetration)
	else:
		var scale: float = get_defense_scale()
		if sharp and defense > 0.0:
			scale = maxf(0.0, scale - _ks_stat("sharp_edge", "crit_defense_ignore") / defense)
		enemy._take_damage(amount, self, &"execution" if execution else &"direct", false, scale)
	CollectibleCombat.end_basic_attack(previous_attack)
	if enemy.damage_receipt_serial == receipt:
		return
	## 主控出手的卡肉：暴击轻停、处决重停；只认真正受理的伤害，被护盾或无敌挡掉的不停。
	if is_crit or execution:
		_request_melee_hit_stop(execution)
	if backstab and target_broken and not enemy.is_dead:
		enemy.add_defense_break(int(_ks_stat("backstab", "backstab_break_up")))
	if sharp:
		var remaining: float = maxf(0.0, _ks_stat("sharp_edge", "defense_steal_cap") - stolen_defense_bonus)
		stolen_defense_bonus += enemy.steal_defense(minf(remaining, _ks_stat("sharp_edge", "crit_defense_steal")))
	if is_crit:
		_on_critical_melee_hit(enemy, target_broken)
	## 处决攻击消耗目标全部破防：结算（含暴击/背刺追加的层数）之后再清零，存活目标不留残余。
	## 当刀击杀时保留破防，击杀回调仍要读"击杀的是破防敌人"（狼牙II 清自身破防、骨斩IV 连锁榴弹）。
	if execution and not enemy.is_dead:
		enemy.clear_defense_break()


## 卡肉：只有真人控制的弑君者出手才停全场，AI队友连击不会把画面按停。
func _request_melee_hit_stop(execution: bool) -> void:
	if not is_controlled or role_id != "kingslayer" or is_downed:
		return
	HitStop.request(EXECUTION_HIT_STOP_SECONDS if execution else CRIT_HIT_STOP_SECONDS)


## 普通暴击与每次处决共用命中效果；不从此处再触发处决，避免递归。
func _on_critical_melee_hit(enemy: Enemy, was_broken: bool) -> void:
	var break_up: int = int(round(_ks_stat("wolf_fang", "crit_hit_break_up")))
	if break_up > 0:
		enemy.add_defense_break(break_up)
		status.add_break_level(int(round(_ks_stat("wolf_fang", "self_break_up"))))
	var stun_seconds: float = _ks_stat("exploit_beta", "crit_break_stun")
	if stun_seconds > 0.0 and was_broken and not enemy.is_dead:
		enemy.apply_stun(stun_seconds)


## 狼牙自身破防实际降低物防，不影响法抗；C027 惩罚在下限截断之后减去，不被隐藏。
func get_defense() -> float:
	return maxf(0.0, GameState.get_defense_bonus(effect_role()) + stolen_defense_bonus - float(status.defense_reduction())) - GameState.collectible_defense_penalty(effect_role())


## 弑君者翻滚为当前充能格补上 C021 时间（不超过本格所需），其余角色沿用父类。
func reduce_skill_cooldown(seconds: float) -> float:
	if role_id != "kingslayer":
		return super.reduce_skill_cooldown(seconds)
	if seconds <= 0.0 or dodge_charges >= GameState.get_skill_capacity(effect_role()):
		return 0.0
	var reduced: float = minf(seconds, maxf(0.0, get_dodge_recharge_duration() - recharge_elapsed))
	recharge_elapsed += reduced
	return reduced


## 截断护盾后临时血盾不得超过剩余护盾，保持到期扣除口径一致。
func clamp_shield_to_capacity() -> void:
	super.clamp_shield_to_capacity()
	temporary_blood_shield = minf(temporary_blood_shield, shield_cells)


## 血盾按实际获得量记录，到期只移除尚未被攻击消耗的临时量。
func _grant_temporary_blood_shield(amount: float, seconds: float) -> void:
	var maximum: float = float(GameState.get_max_shield_cells(effect_role()))
	var gained: float = minf(maxf(0.0, maximum - shield_cells), amount)
	if gained > 0.0:
		shield_cells += gained
		temporary_blood_shield += gained
		shield_changed.emit(shield_cells)
	if temporary_blood_shield > 0.0:
		temporary_blood_shield_left = seconds


## 受击优先消耗临时血盾，避免到期错误扣除常驻护盾。
func _absorb_damage_with_shields(amount: float) -> float:
	var temporary_used: float = minf(minf(temporary_blood_shield, shield_cells), maxf(0.0, amount))
	temporary_blood_shield = maxf(0.0, temporary_blood_shield - temporary_used)
	return super._absorb_damage_with_shields(amount)


## 到期或倒地清理临时血盾，同时保留其他护盾来源。
func _clear_temporary_blood_shield() -> void:
	shield_cells = maxf(0.0, shield_cells - temporary_blood_shield)
	temporary_blood_shield = 0.0
	temporary_blood_shield_left = 0.0
	shield_changed.emit(shield_cells)


## 零血行动期间不能通过治疗或护盾复活，也不能重复触发孤注。
func _begin_last_stand() -> bool:
	var seconds: float = _ks_stat("last_stand", "last_stand_seconds")
	if role_id != "kingslayer" or last_stand_used or seconds <= 0.0:
		return false
	last_stand_used = true
	last_stand_rescue_penalty = true
	last_stand_left = seconds
	shield_cells = 0.0
	temporary_blood_shield = 0.0
	temporary_blood_shield_left = 0.0
	_regen_pending = 0
	_regen_time_left = 0.0
	shield_changed.emit(0.0)
	return true


## 支援、UI与队伍管理器共用的零血行动状态。
func is_last_stand_active() -> bool:
	return last_stand_left > 0.0 and not is_downed


## 救援只在孤注II耗尽倒地后延长，正常倒地保持原时长。
func get_rescue_duration_multiplier() -> float:
	return maxf(1.0, _ks_stat("last_stand", "rescue_duration_scale")) if last_stand_rescue_penalty else 1.0


## 独立更新处决后暴击惩罚、血盾寿命与孤注耗尽倒地。
func _update_kingslayer_overhaul(delta: float) -> void:
	_update_unscathed(delta)
	execution_crit_penalty_left = maxf(0.0, execution_crit_penalty_left - delta)
	intercept_bonus_left = maxf(0.0, intercept_bonus_left - delta)
	if temporary_blood_shield_left > 0.0:
		temporary_blood_shield_left = maxf(0.0, temporary_blood_shield_left - delta)
		if temporary_blood_shield_left <= 0.0:
			_clear_temporary_blood_shield()
	if last_stand_left > 0.0:
		last_stand_left = maxf(0.0, last_stand_left - delta)
		if last_stand_left <= 0.0:
			force_down()


## 无伤条件独立计时，失去满值立即清零；其他角色和倒地不积累。
func _update_unscathed(delta: float) -> void:
	var hold: float = _ks_stat("unscathed", "unscathed_seconds")
	if role_id != "kingslayer" or is_downed or hold <= 0.0:
		unscathed_hp_elapsed = 0.0
		unscathed_shield_elapsed = 0.0
		return
	unscathed_hp_elapsed = minf(hold, unscathed_hp_elapsed + delta) if current_hp >= get_max_health() else 0.0
	var maximum: float = float(GameState.get_max_shield_cells(effect_role()))
	var full_shield: bool = maximum > 0.0 and shield_cells >= maximum and _ks_stat("unscathed", "unscathed_shield_trigger") > 0.0
	unscathed_shield_elapsed = minf(hold, unscathed_shield_elapsed + delta) if full_shield else 0.0

## 受伤、回血和护盾变化都同步复核，不能在同帧补满后沿用旧计时。
func _on_unscathed_resource_changed(_value: float) -> void:
	_update_unscathed(0.0)

## 读取前复核满值，双条件各自连续满十秒才提高到双满倍率。
func get_unscathed_multiplier() -> float:
	_update_unscathed(0.0)
	var hold: float = _ks_stat("unscathed", "unscathed_seconds")
	if hold <= 0.0:
		return 0.0
	var hp_ready: bool = unscathed_hp_elapsed >= hold
	var shield_ready: bool = unscathed_shield_elapsed >= hold
	if hp_ready and shield_ready:
		return maxf(1.0, _ks_stat("unscathed", "unscathed_dual_scale"))
	return 1.0 if hp_ready or shield_ready else 0.0

## 暴击率与攻击力共用无伤的实时条件倍率。
func get_unscathed_crit_bonus() -> float:
	return _ks_stat("unscathed", "unscathed_crit_chance") * get_unscathed_multiplier()

## 停刀且普通攻击已冷却时自动蓄力；翻滚、眩晕和刀圈期间保留但不积累。
func _update_blade_charge(delta: float) -> void:
	var maximum: float = _ks_stat("charge", "charge_max_stacks")
	if role_id != "kingslayer" or is_downed or maximum <= 0.0:
		blade_charge_elapsed = 0.0
		_attack_charge_multiplier = 1.0
		return
	blade_charge_elapsed = minf(blade_charge_elapsed, maximum)
	if _attack_elapsed >= 0.0 or attack_override == AttackOverride.SPIN or dodge_time_left > 0.0 or status.is_stunned() or centurion_stun_left > 0.0:
		return
	var idle_delta: float = maxf(0.0, delta - _attack_cooldown)
	var speed: float = maxf(1.0, _ks_stat("charge", "charge_speed_scale"))
	blade_charge_elapsed = minf(maximum, blade_charge_elapsed + idle_delta * speed / maxf(0.01, get_normal_attack_interval()))

## 起手即消耗整层并丢弃余量，同一刀的扇区和突刺所有目标共享倍率。
func _consume_blade_charge() -> void:
	var stacks: int = mini(int(floor(blade_charge_elapsed + 0.000001)), int(_ks_stat("charge", "charge_max_stacks")))
	_attack_charge_multiplier = 1.0 + float(stacks) * _ks_stat("charge", "charge_damage_per_stack")
	blade_charge_elapsed = 0.0

## 倒地与测试重置清除无伤计时、刀刃储能及被打断攻击的倍率。
func _reset_blade_effects() -> void:
	unscathed_hp_elapsed = 0.0
	unscathed_shield_elapsed = 0.0
	blade_charge_elapsed = 0.0
	_attack_charge_multiplier = 1.0

## ===== 背刺、血账与夜幕：朝向、房间构筑与隐匿转移 =====

## 朝向优先使用敌人的正式朝向，门战兵种遵循自身美术左右约定。
func _backstab_facing(enemy: Enemy) -> Vector2:
	var explicit_facing: Variant = enemy.get("facing")
	if explicit_facing is Vector2 and (explicit_facing as Vector2).length_squared() > 0.001:
		return (explicit_facing as Vector2).normalized()
	var animation: String = str(enemy.animated_sprite.animation)
	if animation.ends_with("_back") or animation.ends_with("_up"):
		return Vector2.UP
	if animation.ends_with("_front") or animation.ends_with("_down"):
		return Vector2.DOWN
	if enemy.velocity.length_squared() > 0.01:
		return enemy.velocity.normalized()
	var native_left: bool = false
	var data: Variant = enemy.get("actor_data")
	if data != null:
		native_left = bool(data.get("attack_faces_left"))
	var faces_left: bool = not enemy.animated_sprite.flip_h if native_left else enemy.animated_sprite.flip_h
	return Vector2.LEFT if faces_left else Vector2.RIGHT

## 严格位于背后半平面才算背刺，重合和侧面不获得收益。
func is_backstab_target(enemy: Enemy) -> bool:
	if role_id != "kingslayer" or not is_instance_valid(enemy):
		return false
	var offset: Vector2 = global_position - enemy.global_position
	return offset.length_squared() > 0.001 and _backstab_facing(enemy).dot(offset.normalized()) < -0.0001

## 普通攻击暴击判定只追加当前背对目标的本级暴击概率。
func backstab_crit_bonus(enemy: Enemy) -> float:
	return _ks_stat("backstab", "backstab_crit_chance") if is_backstab_target(enemy) else 0.0

## 血账倍率供攻击间隔与真实刀圈范围共用。
func blood_ledger_bonus() -> float:
	return float(_blood_ledger_kills) * _ks_stat("blood_ledger", "kill_stack_bonus") if role_id == "kingslayer" else 0.0

## 房间计数不进入角色快照；重试与进入下一房都从零开始。
func _reset_blood_ledger() -> void:
	_blood_ledger_kills = 0
	_ledger_kill_ids.clear()

## 本人击杀的真实敌人每名只加一层；队友和我方援军不计。
func _record_blood_ledger_kill(enemy: Node, killer: Node) -> void:
	if role_id != "kingslayer" or killer != self or not is_instance_valid(enemy) or enemy.get("is_dead") != true:
		return
	var team: Variant = enemy.get("team")
	if team != null and str(team) != "enemy":
		return
	if _ledger_kill_ids.has(enemy.get_instance_id()):
		return
	_ledger_kill_ids[enemy.get_instance_id()] = true
	_blood_ledger_kills = mini(int(_ks_stat("blood_ledger", "kill_stack_cap")), _blood_ledger_kills + 1)

## 同次翻滚按实际位移线段检查所有单位，包含友军与隐藏敌人。
func _check_nightfall_through(origin: Vector2, destination: Vector2) -> void:
	if role_id != "kingslayer" or _ks_stat("nightfall", "stealth_theft") <= 0.0:
		return
	var units: Array[Node] = get_tree().get_nodes_in_group(&"enemy")
	units.append_array(get_tree().get_nodes_in_group(&"player"))
	units.append_array(get_tree().get_nodes_in_group(&"squad_member"))
	units.append_array(get_tree().get_nodes_in_group(&"chapter4_support"))
	for node: Node in units:
		var unit: Node2D = node as Node2D
		if unit == null or unit == self or _nightfall_through_ids.has(unit.get_instance_id()) or unit.get("is_dead") == true or unit.get("is_downed") == true:
			continue
		var point: Vector2 = Geometry2D.get_closest_point_to_segment(unit.global_position, origin, destination)
		if point.distance_to(unit.global_position) > _collision_reach():
			continue
		_nightfall_through_ids[unit.get_instance_id()] = true
		var donor: ActorStatus = unit.get("status") as ActorStatus
		if donor == null or not donor.is_stealthed():
			continue
		var duration: float = donor.stealth_time_left
		donor.break_stealth()
		apply_stealth(duration)
