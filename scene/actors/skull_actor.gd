## ===== 可玩碎骨：地面散射/主动斩击，固定高台集束/储能榴弹 =====
extends SquadActor
class_name SkullActor

const GRENADE_SCRIPT: Script = preload("res://scene/effects/skull_grenade.gd")
const BURN_GROUND_SCRIPT: Script = preload("res://scene/effects/skull_burning_ground.gd") ## 灼刃火区。
const DUD_SCRIPT: Script = preload("res://scene/effects/skull_dud.gd") ## 军需未爆弹。
const HUNT_GROUND_SCRIPT: Script = preload("res://scene/effects/hunt_ground.gd") ## 猎场聚拢区
const PLATFORM_CD: float = 8.0 ## 上下台共享冷却（机动阿尔法会覆盖为 4/2 秒）。
const LANDING_RADIUS: float = 48.0 ## 落地（Lv1）的击退作用半径。
const ELEVATED_PICKUP_RADIUS: float = 96.0 ## 高台上的基础拾取半径。
const PICKUP_REACH: float = 16.0 ## 地面接触拾取的等价半径（广域在此基础上加）。
const HOOK_TRAVEL: float = 0.18 ## 机动贝塔：钩爪把自己拉过去所用的时间。
const HEAVY_BLADE_KNOCKBACK: float = 28.0 ## 重刃：刺刀暴击击退距离，沿用落地/踏敌的28px近身击退口径。
var grenade_charges: int = 3 ## 普通三格；高台强化-1代表无限。
var grenade_recharge: float = 0.0 ## 当前一格已恢复时间。
var grenade_aim: Vector2 = Vector2.ZERO ## WASD只在台上操纵此点。
var _handoff_keep_cooldown: bool = false ## 交接：本次过渡由W交接发起，完成时不新增/刷新碎骨上下台冷却。
var _burst_directions: Array[Vector2] = []
var _burst_wait: float = 0.0
var _burst_gap: float = 0.04 ## 极高射速缩短轮内间距，保证五发在下一轮前完成。
var _gun_pose_left: float = 0.0
var _last_gun_direction: Vector2 = Vector2.RIGHT
var _skull_visual: Node2D = null
var _reticle: Node2D = null
var _skull_slash: Node2D = null ## Boss黑色刺刀刀光独立于枪口。
const GRENADE_WINDUP: float = 0.18
const GRENADE_FIRE: float = 0.22
const GRENADE_BASE_DAMAGE: float = 8.0 ## 天降榴弹基础伤害；经DAMAGE_SCALE后初始为4。
const GRENADE_RECHARGE: float = 4.5 ## 每格榴弹基础充能秒数（形态强化期间2.5秒）。
const SKY_SCATTER_RADIUS: float = 12.0
const DAMAGE_SCALE: float = 0.5 ## 碎骨多段攻击的统一倍率：台上台下、子弹/刺刀/榴弹同一套公式。
const ARMOR_PIERCE_SCALE: float = 0.5 ## 穿甲弹对碎骨的效果：无视 50% 防御（不再是穿敌）。
const GROUND_BUFF_INTERVAL: float = 0.46 ## 地面强化每轮间隔；较0.40秒减少约13%发射轮速。
var _grenade_cast_left: float = 0.0 ## 抬炮及开炮期间暂停普攻。
var _grenade_cast_points: Array[Vector2] = [] ## 每轮起手时锁定落点。
var _grenade_cast_damage: float = GRENADE_BASE_DAMAGE
var _infinite_grenades: bool = false ## 高台强化期间储能无限，离开时恢复进入无限前的有限库存。
var _finite_charges: int = -1 ## 进入无限态前快照的有限库存格数；-1 表示未保存（S8：强化期上下台不得刷满）。
var _finite_recharge: float = 0.0 ## 进入无限态前那一格的充能进度（秒），退出时一并还原。
var _auto_grenade_left: float = 0.0 ## 自动五榴弹每秒起手一轮。
var scavenge_left: float = 0.0 ## 搜刮：拾取后额外拾取半径的剩余时间。
var high_ground_left: float = 0.0 ## 制高I/II：在高台上已经停留的时间（离开归零）。
var _hook_left: float = 0.0 ## 机动贝塔：钩爪拉拽剩余时间（> 0 表示正在被拉过去）。
var _hook_target: TacticalPlatform = null
var _hook_from: Vector2 = Vector2.ZERO ## 钩爪起手位置（拉拽插值的起点）
var _gamma_left: float = 0.0 ## 机动伽马最多每2秒触发。
var _stab_charge_left: float = 0.0 ## 刺阵击杀充能触发间隔。
var _dismount_recharge_left: float = 0.0 ## 架枪下台加速。
var _suppression_left: float = 0.0 ## 制高II离台残留。
var _suppression_origin: Vector2 = Vector2.ZERO ## 残留领域保留原位置。
var _hook_line: Line2D = null ## 钩爪的视觉连线（拉到位置后释放）
const CAMOUFLAGE_FLASH: float = 0.3 ## 迷彩闪避成功后身体半透明的反馈时长（纯视觉，不给无敌）。
var camouflage_dodges: int = 0 ## 迷彩：本角色累计成功闪避次数（HUD/测试读取）。
var camouflage_roll_source: Callable = Callable() ## 迷彩：可注入的 [0,1) 掷骰来源；未设置时用本角色独立随机源。
var _camouflage_rng: RandomNumberGenerator = null ## 迷彩独立随机源：不消耗奖励池、援军与战斗共用随机数。
var _camouflage_flash_left: float = 0.0 ## 迷彩闪避反馈剩余时间。
var withdrawal_cooldown_left: float = 0.0 ## 撤收：内部触发冷却剩余战斗秒数（跨房保存；与上下台共享冷却是两套状态）。
var _withdrawal_cooldown_total: float = 0.0 ## 撤收：本次触发冷却的上限，I→II 升级时按已过时间换算到新上限。
var withdrawal_window_left: float = 0.0 ## 撤收II：触发后完成下台可返还榴弹的剩余窗口（仅本房本次高台动作）。
var withdrawal_triggers: int = 0 ## 撤收：累计有效触发次数（测试/HUD读取）。
var withdrawal_refunds: int = 0 ## 撤收II：累计实际返还的榴弹格数。
var _dismount_in_transition: bool = false ## 当前过渡是否为合法"高台→地面"下台动作。
var _mount_in_transition: bool = false ## 转进：当前过渡是否为合法"地面→高台"登台动作（含钩爪到位）。
var redeploy_fire_left: float = 0.0 ## 转进I：下台完成后地面普通枪弹攻速窗口剩余战斗秒数（房内状态）。
var _redeploy_left_platform: WeakRef = null ## 转进II：最近一次合法离开的高台身份，用于判定"换至另一高台"。
var redeploy_grenade_token: bool = false ## 转进II：换台后下一枚主动E天降榴弹的范围强化机会（不叠加）。
var _grenade_cast_active_e: bool = false ## 本轮天降是否为主动E（自动五榴弹不消费转进机会）。
var redeploy_tokens_granted: int = 0 ## 转进II：累计获得换台机会次数（测试读取）。
var redeploy_refunds: int = 0 ## 转进III：累计实际返还的榴弹格数。
var flashburst_crit_roll_source: Callable = Callable() ## 瞬爆：可注入的 [0,1) 掷骰来源（测试固定边界）；未设置时走 CombatRules 统一随机。
var flashburst_crits: int = 0 ## 瞬爆：榴弹与刺刀累计暴击次数（测试读取）。
var _repay_charges: int = 0 ## 奉还II实际补入且尚未用于主动技能的储能数。
var _repay_cast_break: int = 0 ## 本次主动天降快照的额外破防。
var _repay_slash_break: int = 0 ## 本次主动斩击快照的额外破防。
var heavy_blade_triggers: int = 0 ## 重刃：累计实际触发击退晕眩次数（测试读取）。

## 与Boss共用正式身体帧和独立榴弹炮。
func configure_role(_role: String) -> void:
	role_id = "skullshatterer"
	$CollisionShape2D.position = Vector2.ZERO
	display_name = "碎骨"
	max_hp = 2
	current_hp = get_max_health()
	shield_cells = 1.0
	melee_damage = 5
	melee_range = 56.0
	melee_interval = 0.85
	body_sprite.sprite_frames = preload("res://resources/animation/reunion/reunion_skullshatterer_frames.tres")
	body_sprite.play(&"move_down")
	if _skull_visual == null:
		_skull_visual = load("res://scene/actors/skull_actor_visual.gd").new() as Node2D
		add_child(_skull_visual)
		_skull_visual.call("configure", body_sprite)
		_skull_visual.call("set_phase", 1)
	if _skull_slash == null:
		_skull_slash = load("res://scene/effects/skull_slash_visual.gd").new() as Node2D
		_skull_slash.set("weapon_visual", _skull_visual)
		add_child(_skull_slash)
		_skull_slash.call("set_slash", -1.0, Vector2.RIGHT, melee_range)
	if _reticle == null:
		_reticle = Node2D.new()
		_reticle.top_level = true
		_reticle.z_index = 9
		_reticle.draw.connect(_draw_reticle)
		add_child(_reticle)
		_reticle.hide()
	grenade_aim = global_position + Vector2(64, 0)
	hp_changed.emit(current_hp)
	shield_changed.emit(shield_cells)

## 输入与三套独立攻击时钟；上台身体固定、枪口不跟榴弹准心。
func _physics_process(delta: float) -> void:
	_update_withdrawal_cooldown(delta)
	var window_before: float = withdrawal_window_left
	withdrawal_window_left = maxf(0.0, withdrawal_window_left - delta)
	if is_downed:
		withdrawal_window_left = 0.0
		_dismount_in_transition = false
		_down_elapsed += delta
		_sync_pose(&"down" if _down_elapsed < 0.5 else &"downed", minf(_down_elapsed / 0.5, 0.999))
		_skull_visual.call("set_action", "dead", 0.0, _last_gun_direction)
		_camouflage_flash_left = 0.0
		_skull_visual.modulate.a = 1.0
		return
	_gamma_left = maxf(0.0, _gamma_left - delta)
	_camouflage_flash_left = maxf(0.0, _camouflage_flash_left - delta)
	_stab_charge_left = maxf(0.0, _stab_charge_left - delta)
	_dismount_recharge_left = maxf(0.0, _dismount_recharge_left - delta)
	redeploy_fire_left = maxf(0.0, redeploy_fire_left - delta) ## 站上高台也照常流逝，不能把窗口存住
	_update_centurion_control(delta)
	status.update(delta)
	_update_invincibility(delta)
	_update_pickup_effects(delta)
	_update_wide_pickups(delta)
	_update_high_ground(delta)
	_update_grenade_recharge(delta)
	if centurion_stun_left <= 0.0 and not status.is_stunned():
		_update_grenade_cast(delta)
	mount_cooldown = maxf(0.0, mount_cooldown - delta)
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_gun_pose_left = maxf(0.0, _gun_pose_left - delta)
	if centurion_stun_left > 0.0 or status.is_stunned():
		velocity = Vector2.ZERO
		_burst_directions.clear()
		_attack_elapsed = -1.0
		_grenade_cast_left = 0.0
		_grenade_cast_points.clear()
		_update_skull_pose()
		return
	if _hook_left > 0.0 and not is_being_displaced():
		## 机动贝塔：钩爪拉拽期间不做常规移动（被钩子拽着走）
		_update_hook(delta)
		_update_skull_pose()
		return
	if _transition_left > 0.0:
		var transition_before: float = _transition_left
		_transition_left = maxf(0.0, _transition_left - delta)
		if _transition_left <= 0.00001:
			_transition_left = 0.0 ## 吸收固定步长累减的浮点残差（0.2-12×1/60≈1e-17），过渡在名义时刻那一帧完成，不拖到下一帧。
			if not _handoff_keep_cooldown:
				mount_cooldown = platform_cooldown()
			_handoff_keep_cooldown = false
			if _dismount_in_transition:
				_dismount_in_transition = false
				## 按时间交叉判定：本帧内完成时刻（transition_before）不晚于窗口剩余（window_before）即算窗口内。
				_complete_withdrawal_dismount(window_before > 0.0, transition_before <= window_before + 0.0001)
				_complete_redeploy_dismount()
			elif _mount_in_transition:
				_mount_in_transition = false
				_complete_redeploy_mount()
		velocity = Vector2.ZERO
		_update_skull_pose()
		return
	var move: Vector2 = ai_move_input
	var shoot: Vector2 = ai_shoot_input
	if is_controlled:
		move = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if move == Vector2.ZERO:
			move = Input.get_vector("move_left_2", "move_right_2", "move_up_2", "move_down_2")
		shoot = Input.get_vector("shoot_left", "shoot_right", "shoot_up", "shoot_down")
	if is_elevated:
		velocity = Vector2.ZERO
		if is_controlled:
			grenade_aim = _clamp_aim_to_map(grenade_aim + move * 120.0 * delta)
		_collect_elevated_pickups()
	else:
		velocity = move * _get_effective_move_spped()
		move_and_slide()
		_update_footsteps(delta)
	if shoot != Vector2.ZERO:
		_last_gun_direction = snap_attack_direction(shoot)
	_update_auto_grenades(delta)
	if _grenade_cast_left <= 0.0:
		if not is_elevated:
			_update_skull_melee(delta)
		else:
			_attack_elapsed = -1.0
		_update_burst(delta)
		if shoot != Vector2.ZERO:
			_try_shoot(shoot)
	else:
		_burst_directions.clear()
		_attack_elapsed = -1.0
	_update_skull_pose(shoot)
	_reticle.visible = is_controlled and is_elevated
	_reticle.global_position = grenade_aim
	_reticle.queue_redraw()
	queue_redraw()

## 空格/E只响应主控的新按下，不把长按当连续指令。
func _unhandled_input(event: InputEvent) -> void:
	if not is_controlled or is_downed or not event is InputEventKey or not event.is_pressed() or event.is_echo():
		return
	if InputActions.pressed(event, &"platform"):
		request_platform_toggle()
		get_viewport().set_input_as_handled()
	elif InputActions.pressed(event, &"skill"):
		request_grenade()
		get_viewport().set_input_as_handled()

## 普通8秒CD，疾行期间上下台免CD但动作仍保留。
func request_platform_toggle() -> bool:
	if is_being_displaced() or centurion_stun_left > 0.0 or status.is_stunned() or (not is_elevated and _has_burning_ground()):
		return false
	if OPERATOR_FIELDS.airborne(self):
		return false ## 安洁莉娜浮空：不能上下台。
	if is_downed or _grenade_cast_left > 0.0 or _transition_left > 0.0 or (mount_cooldown > 0.0 and speed_buff_time_left <= 0.0):
		return false
	var start: Vector2 = global_position
	if is_elevated:
		if not is_instance_valid(platform) or not platform.try_dismount(self):
			return false
		_begin_dismount(start)
	else:
		var nearest: TacticalPlatform = null
		var distance: float = INF
		for node: Node in get_tree().get_nodes_in_group(&"tactical_platform"):
			var candidate: TacticalPlatform = node as TacticalPlatform
			if candidate != null and candidate.global_position.distance_to(global_position) < distance:
				if candidate.occupant == null or not is_instance_valid(candidate.occupant.get_ref()):
					nearest = candidate
					distance = candidate.global_position.distance_to(global_position)
		if nearest != null and nearest.try_mount(self):
			_begin_mount(nearest, start)
		elif _try_hook():
			## 机动贝塔：附近没有够得着的高台时，用钩爪勾住"准心附近"的高台再把自己拉过去
			_burst_directions.clear()
			_attack_elapsed = -1.0
			velocity = Vector2.ZERO
			_sync_grenade_mode()
			return true
		else:
			return false
	_burst_directions.clear()
	_attack_elapsed = -1.0
	velocity = Vector2.ZERO
	_sync_grenade_mode()
	return true

## 台体已释放占位后的真实离台生命周期（普通下台与交接共用）：转进记录、伏击II/顺手牵羊/落地等。
func _begin_dismount(start: Vector2) -> void:
	_redeploy_left_platform = weakref(platform)
	redeploy_grenade_token = false ## 离开当前高台即作废未用的换台机会
	is_elevated = false
	collision_mask |= 16
	platform = null
	_transition_left = 0.2
	_dismount_in_transition = true
	_mount_in_transition = false
	_on_platform_dismount(start)

## 台体已完成占位后的真实登台生命周期（普通上台与交接共用）：伏击I、顺手牵羊、转进II判定。
func _begin_mount(target: TacticalPlatform, start: Vector2) -> void:
	platform = target
	is_elevated = true
	collision_mask &= ~16
	grenade_aim = global_position + _last_gun_direction * 64.0
	_transition_left = 0.3
	_dismount_in_transition = false
	_mount_in_transition = true
	_on_platform_mount(start)

## 交接前置：碎骨存活、未晕眩/动作/抬炮/钩爪中；被换上台时还要求没有灼刃火区。碎骨自身冷却不作门槛。
func handoff_ready(for_mount: bool) -> bool:
	if is_downed or is_being_displaced() or centurion_stun_left > 0.0 or status.is_stunned() or OPERATOR_FIELDS.airborne(self):
		return false
	if _transition_left > 0.0 or _grenade_cast_left > 0.0 or _hook_left > 0.0:
		return false
	return not (for_mount and _has_burning_ground())

## 交接：被 W 换下台（台体已释放、身体已落到W原位置）。
func handoff_dismount(from_platform: TacticalPlatform) -> void:
	platform = from_platform
	_begin_dismount(from_platform.global_position)
	_handoff_keep_cooldown = true
	_finish_handoff()

## 交接：被 W 换上台（台体已占位并把身体移到台心）。
func handoff_mount(target: TacticalPlatform, from: Vector2) -> void:
	_begin_mount(target, from)
	_handoff_keep_cooldown = true
	_finish_handoff()

## 交接后与普通上下台相同的收尾：取消连射与刺刀，同步高台储能模式。
func _finish_handoff() -> void:
	_burst_directions.clear()
	_attack_elapsed = -1.0
	velocity = Vector2.ZERO
	_sync_grenade_mode()

## 上下平台冷却：机动阿尔法I/II 覆盖为 4 / 2 秒，未持有该系列时保持原本的 8 秒。
func platform_cooldown() -> float:
	var override: float = _ks_stat("mobility_alpha", "platform_cd")
	return (override if override > 0.0 else PLATFORM_CD) * GameState.platform_cooldown_multiplier(effect_role())

## 登上高台的瞬间：伏击I（5 秒隐匿）+ 顺手牵羊（沿上台路径自动拾取）。
func _on_platform_mount(from: Vector2) -> void:
	var seconds: float = _ks_stat("ambush", "ambush_stealth_seconds")
	if seconds > 0.0:
		apply_stealth(seconds)
	_collect_pickups_near_path(from, global_position)

## 机动贝塔：向"准心附近的高台"发射钩爪，把自己拉过去上台。
## 只在附近没有可上高台时兜底（正常上下台仍走原逻辑），钩爪飞行期间不做常规移动。
func _try_hook() -> bool:
	var hook_range: float = _ks_stat("mobility_beta", "hook_range")
	if hook_range <= 0.0 or is_elevated or _hook_left > 0.0:
		return false
	var target: TacticalPlatform = null
	var best: float = INF
	for node: Node in get_tree().get_nodes_in_group(&"tactical_platform"):
		var candidate: TacticalPlatform = node as TacticalPlatform
		if candidate == null:
			continue
		if candidate.occupant != null and is_instance_valid(candidate.occupant.get_ref()):
			continue
		var gap: float = candidate.global_position.distance_to(grenade_aim)
		if gap > hook_range or gap >= best:
			continue
		target = candidate
		best = gap
	if target == null:
		return false
	_hook_target = target
	_hook_from = global_position
	_hook_left = HOOK_TRAVEL
	_attach_hook_line(target.global_position)
	return true


## 钩爪的视觉：一条从碎骨连到高台的细线，拉拽结束（或中途失效）时释放。
func _attach_hook_line(point: Vector2) -> void:
	_release_hook_line()
	var line: Line2D = Line2D.new()
	line.width = 1.0
	line.default_color = Color(0.85, 0.82, 0.76, 0.9)
	line.z_index = 8
	line.add_point(global_position)
	line.add_point(point)
	get_parent().add_child(line)
	_hook_line = line


func _release_hook_line() -> void:
	if is_instance_valid(_hook_line):
		_hook_line.queue_free()
	_hook_line = null


## 钩爪拉拽：把自己按线性插值拽到高台，到位后走正常的登台流程。
func _update_hook(delta: float) -> void:
	if not is_instance_valid(_hook_target):
		_hook_left = 0.0
		_release_hook_line()
		return
	_hook_left = maxf(0.0, _hook_left - delta)
	var progress: float = 1.0 - _hook_left / HOOK_TRAVEL
	var landing: Vector2 = _hook_target.global_position
	global_position = _hook_from.lerp(landing, clampf(progress, 0.0, 1.0))
	velocity = Vector2.ZERO
	if _hook_left > 0.0:
		return
	## 到位：走和其他上台路径一样的挂载 + 钩子（伏击I/顺手牵羊照样生效）
	var target: TacticalPlatform = _hook_target
	_hook_target = null
	_release_hook_line()
	platform = target
	if not target.try_mount(self):
		platform = null
		return
	is_elevated = true
	collision_mask &= ~16
	grenade_aim = global_position + _last_gun_direction * 64.0
	_transition_left = 0.3
	_mount_in_transition = true
	_on_platform_mount(landing)
	_sync_grenade_mode()


## 猎场 I/II：在高台击杀敌人 → 在尸体位置形成一个聚拢区（II 级到期自动拾取）。
func _spawn_hunt_ground(point: Vector2) -> void:
	var radius: float = _ks_stat("hunting_ground", "hunt_ground_radius")
	var seconds: float = _ks_stat("hunting_ground", "hunt_ground_seconds")
	if radius <= 0.0 or seconds <= 0.0:
		return
	var ground: Node2D = HUNT_GROUND_SCRIPT.new() as Node2D
	ground.set("radius", radius)
	ground.set("duration", seconds)
	ground.set("pull_speed", _ks_stat("hunting_ground", "hunt_ground_pull"))
	ground.set("auto_collect", _ks_stat("hunting_ground", "hunt_ground_auto_collect") > 0.0)
	ground.set("collector", self)
	ground.set("enemy_move_bonus", _ks_stat("hunting_ground", "enemy_move_bonus"))
	get_parent().add_child(ground)
	ground.global_position = point


## 击杀事件：位于高台时击杀敌人 → 猎场（其他角色读该系列恒为 0，天然不反应）。
func _on_own_kill(enemy: Node) -> void:
	if not is_elevated or not is_instance_valid(enemy):
		return
	if _ks_stat("hunting_ground", "hunt_ground_radius") <= 0.0:
		return
	_spawn_hunt_ground((enemy as Node2D).global_position)


## 离开高台的瞬间：落地（击退）+ 机动阿尔法II（2 秒完全闪避）+ 伏击II（5 秒隐匿）+ 顺手牵羊。
## "转移至其他高台"在实际操作里就是"下落 + 再上台"两段，这里负责下落这一段。
func _on_platform_dismount(from: Vector2) -> void:
	PermanentUnlocks.on_platform_dismount(self)
	_dismount_recharge_left = _ks_stat("mount_gun", "dismount_recharge_seconds")
	if _ks_stat("high_ground", "high_ground_delay") > 0.0 and high_ground_left >= _ks_stat("high_ground", "high_ground_delay"):
		_suppression_left = _ks_stat("high_ground", "dismount_suppression_seconds")
		_suppression_origin = from
	_apply_landing_knockback()
	var dodge_seconds: float = _ks_stat("mobility_alpha", "dismount_dodge_seconds")
	if dodge_seconds > 0.0:
		is_invincible = true
		invincible_time_left = maxf(invincible_time_left, dodge_seconds)
		_set_blink_enabled(true)
	var stealth_seconds: float = _ks_stat("ambush", "ambush_dismount_stealth_seconds")
	if stealth_seconds > 0.0:
		apply_stealth(stealth_seconds)
	_collect_pickups_near_path(from, global_position)

## 顺手牵羊：拾取 [from, to] 这条移动路径附近的道具（每 8px 采样一次，取并集不重复）。
func _collect_pickups_near_path(from: Vector2, to: Vector2) -> void:
	var radius: float = _ks_stat("pilfer", "pilfer_radius")
	if radius <= 0.0:
		return
	var steps: int = maxi(1, int(ceilf(from.distance_to(to) / 8.0)))
	for index: int in range(steps + 1):
		var point: Vector2 = from.lerp(to, float(index) / float(steps))
		_collect_pickups_in_radius(point, radius)

## 自动拾取某个点周围的掉落道具（复用道具自己的领取锁，不会重复结算）。
func _collect_pickups_in_radius(point: Vector2, radius: float) -> int:
	var collected: int = 0
	for node: Node in get_tree().get_nodes_in_group(&"pickup"):
		var pickup: Pickup = node as Pickup
		if pickup == null or pickup.is_queued_for_deletion():
			continue
		if point.distance_to(pickup.global_position) > radius:
			continue
		if pickup.try_collect_remote(self):
			collected += 1
	return collected

## 落地（Lv1）：从高台落地时对附近敌人造成轻微击退。
func _apply_landing_knockback() -> void:
	var distance: float = _ks_stat("landing", "landing_knockback")
	if distance <= 0.0:
		return
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead:
			continue
		var offset: Vector2 = enemy.global_position - global_position
		if offset.is_zero_approx() or offset.length() > LANDING_RADIUS:
			continue
		enemy.apply_knockback(offset.normalized(), distance)

## 机动伽马：碎骨施加破防（近战或榴弹）时立即结束上下平台冷却。
func _on_defense_break_applied() -> void:
	## 永久解锁「机动伽马」只统计基础骨斩破防次数，不要求已持有机动伽马。
	PermanentUnlocks.on_break_applied(self)
	if _ks_stat("mobility_gamma", "break_clears_platform_cd") <= 0.0 or _gamma_left > 0.0:
		return
	mount_cooldown = 0.0
	_gamma_left = 2.0

## 骨斩IV：任意破防敌人死亡时，向所有其他破防敌人各发射一枚天降榴弹。
func _chain_grenades_on_break_death(dead: Node) -> void:
	if _ks_stat("bone_slash", "chain_grenade_on_break_death") <= 0.0:
		return
	var targets: Array[Enemy] = []
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy != null and enemy != dead and not enemy.is_dead and enemy.has_defense_break():
			targets.append(enemy)
	var origin: Vector2 = (dead as Node2D).global_position
	targets.sort_custom(func(a: Enemy, b: Enemy) -> bool: return origin.distance_squared_to(a.global_position) < origin.distance_squared_to(b.global_position))
	for index: int in range(mini(3, targets.size())):
		_spawn_grenade(targets[index].global_position, Vector2.ZERO, true, -1.0, false)


## 地面与高台均为1防御；再叠加奖励房"防御"系列（0.5 步进，返回 float）。
## 迷彩III：在高台上再 -1（允许为负，沿用既有减伤公式：攻击1按2结算）。
func get_defense() -> float:
	return 1.0 + GameState.get_defense_bonus(effect_role()) - GameState.collectible_defense_penalty(effect_role()) - _elevated_cost("elevated_defense_penalty")

## 法抗沿用父类读取链，迷彩III在高台上 -1；负值由 damage_after_magic_resistance 按0结算，不额外增伤。
func get_magic_resistance() -> float:
	return super.get_magic_resistance() - _elevated_cost("elevated_magic_resistance_penalty")

## 迷彩III：只在高台上读取的双抗代价；离台立即为0，不改基础值、不逐帧累计。
func _elevated_cost(stat_key: String) -> float:
	return _ks_stat("camouflage", stat_key) if is_elevated else 0.0

## 迷彩：高台上对已结算为正的伤害掷一次，roll < 闪避率即成功（等于阈值失败）。
## 多条闪避来源同时满足时按概率相加（迷彩＋身法＋战斗头脑），封顶100%，仍然只掷一次骰。
## 台上近战免疫、无敌、倒地、0伤害都在调用前被过滤，不会掷骰；Boss高台斩杀走 force_down()，不经此处。
func _evade_resolved_hit(_amount: float, _damage_kind: StringName) -> bool:
	var chance: float = _ks_stat("camouflage", "elevated_dodge_chance") if is_elevated else 0.0
	if _near_footwork_platform():
		chance += _ks_stat("footwork", "footwork_dodge")
	if _grenade_cast_left > 0.0 or _attack_elapsed >= 0.0:
		chance += _ks_stat("battle_mind", "casting_dodge")
	chance = minf(chance, 1.0)
	if chance <= 0.0 or not camouflage_roll(chance):
		return false
	camouflage_dodges += 1
	_camouflage_flash_left = CAMOUFLAGE_FLASH
	_award_repay_charge()
	return true

## 身法按到台体边缘的世界距离判定；摧毁的高台不再提供掩护。
func _near_footwork_platform() -> bool:
	if _ks_stat("footwork", "footwork_dodge") <= 0.0:
		return false
	if is_elevated:
		return true
	var radius: float = _ks_stat("footwork", "footwork_radius")
	for node: Node in get_tree().get_nodes_in_group(&"tactical_platform"):
		var stand: TacticalPlatform = node as TacticalPlatform
		if stand == null or stand.destroyed:
			continue
		var local: Vector2 = stand.to_local(global_position)
		var half: Vector2 = stand.platform_size * 0.5
		var closest: Vector2 = Vector2(clampf(local.x, -half.x, half.x), clampf(local.y, -half.y, half.y))
		if global_position.distance_to(stand.to_global(closest)) <= radius:
			return true
	return false

## 奉还只在真实缺格时补一格；II标记这格，使下一次主动技能额外破防。
func _award_repay_charge() -> void:
	if _ks_stat("repay", "repay_charge") <= 0.0:
		return
	_sync_grenade_mode()
	if restore_one_skill_charge() and _ks_stat("repay", "repay_break_bonus") > 0.0:
		_repay_charges = mini(maxi(0, grenade_charges), _repay_charges + 1)

## 翻滚保护导致的成功闪避与概率闪避共用奉还，但一次攻击只补一次。
func _on_dodge_success() -> void:
	super._on_dodge_success()
	_award_repay_charge()

## 仅主动技能消费强化储能，普攻榴弹和无限自动炮击不消费。
func _consume_repay_charge() -> int:
	_repay_charges = mini(_repay_charges, maxi(0, grenade_charges))
	if _repay_charges <= 0:
		return 0
	_repay_charges -= 1
	return 1

## 连心只处理防御与闪避后的本次伤害；分担份额直接扣队友血盾，不递归或再扣双抗。
func _share_resolved_damage(amount: float, damage_kind: StringName) -> float:
	var threshold: float = _ks_stat("shared_heart", "shared_damage_threshold")
	if threshold <= 0.0 or amount <= threshold:
		return amount
	var allies: Array[Node] = []
	for node: Node in get_tree().get_nodes_in_group(&"squad_member"):
		if node == self or not node.has_method("receive_shared_damage") or not node.has_method("effect_role"):
			continue
		var role: String = str(node.call("effect_role"))
		if role not in ["w", "kingslayer"] or node.get("is_downed") == true or float(node.get("current_hp")) <= 0.0:
			continue
		allies.append(node)
	if allies.is_empty():
		return amount
	var parts: Array[float] = shared_damage_parts(amount, allies.size() + 1)
	for index: int in range(allies.size()):
		allies[index].call("receive_shared_damage", parts[index + 1], damage_kind)
	return parts[0]

## W或弑君者受击时只与碎骨二人分担，另一名队友不参与，余数仍归碎骨。
func share_ally_damage(ally: Node, amount: float, damage_kind: StringName) -> float:
	var threshold: float = _ks_stat("shared_heart", "shared_damage_threshold")
	if threshold <= 0.0 or amount <= threshold or is_downed or current_hp <= 0.0 or is_last_stand_active():
		return amount
	if not is_instance_valid(ally) or ally.get("is_downed") == true or float(ally.get("current_hp")) <= 0.0:
		return amount
	if not ally.has_method("effect_role") or str(ally.call("effect_role")) not in ["w", "kingslayer"]:
		return amount
	var parts: Array[float] = shared_damage_parts(amount, 2)
	receive_shared_damage(parts[0], damage_kind)
	return parts[1]

## 半点为一份；余数全部由碎骨承担，其他存活队员获得相等份额。
func shared_damage_parts(amount: float, members: int) -> Array[float]:
	var count: int = maxi(1, members)
	var unit: float = _ks_stat("shared_heart", "shared_damage_unit")
	if unit <= 0.0:
		unit = 0.5
	var units: int = maxi(0, int(floor((amount + 0.000001) / unit)))
	var each: int = floori(float(units) / float(count))
	var result: Array[float] = []
	result.append(float(units - each * (count - 1)) * unit)
	for index: int in range(count - 1):
		result.append(float(each) * unit)
	return result

## 迷彩掷骰：优先读注入的 roll 来源（测试），否则用本角色独立随机源。
func camouflage_roll(chance: float) -> bool:
	var roll: float = 1.0
	if camouflage_roll_source.is_valid():
		roll = float(camouflage_roll_source.call())
	else:
		if _camouflage_rng == null:
			_camouflage_rng = RandomNumberGenerator.new()
			_camouflage_rng.randomize()
		roll = _camouflage_rng.randf()
	return roll < chance

## 台上只免疫真实接触/近战，不吞未知攻击、子弹或爆炸。
## 撤收：记录本击开始时是否在高台及血盾，父类全部保护（迷彩/伏击/无敌/护盾提前返回）结算后再看实际扣减。
func take_damage(amount: float, damage_kind: StringName = &"direct") -> void:
	if is_elevated and damage_kind == &"melee":
		return
	var was_elevated: bool = is_elevated
	var hp_before: float = current_hp
	var shield_before: float = shield_cells
	super.take_damage(amount, damage_kind)
	if was_elevated:
		_try_withdrawal(hp_before, shield_before)

## 撤收I/II：高台上一次真实受伤回执（生命或护盾实际减少，且本人仍存活、未倒地、非孤注）清除上下台共享冷却；
## 内部触发CD 8/4 秒，II 另开 2 秒下台返还窗口。原共享CD已为0也算一次有效触发。
func _try_withdrawal(hp_before: float, shield_before: float) -> void:
	var interval: float = _ks_stat("withdrawal", "withdrawal_interval")
	if interval <= 0.0 or withdrawal_cooldown_left > 0.0:
		return
	if is_downed or current_hp <= 0.0 or is_last_stand_active():
		return
	if current_hp >= hp_before - 0.0001 and shield_cells >= shield_before - 0.0001:
		return
	mount_cooldown = 0.0
	withdrawal_cooldown_left = interval
	_withdrawal_cooldown_total = interval
	withdrawal_triggers += 1
	var window: float = _ks_stat("withdrawal", "withdrawal_grenade_window")
	if window > 0.0:
		withdrawal_window_left = window

## 撤收内部CD按战斗delta递减（倒地期间照常计时，不因复活刷新）；I→II 升级保留已过时间、按新上限换算。
func _update_withdrawal_cooldown(delta: float) -> void:
	var interval: float = _ks_stat("withdrawal", "withdrawal_interval")
	if interval > 0.0 and _withdrawal_cooldown_total > interval + 0.0001:
		withdrawal_cooldown_left = maxf(0.0, withdrawal_cooldown_left - (_withdrawal_cooldown_total - interval))
		_withdrawal_cooldown_total = interval
	withdrawal_cooldown_left = maxf(0.0, withdrawal_cooldown_left - delta)

## 撤收II：合法下台过渡完成时消费一次机会（满格也消费）；窗口内且有限库存缺格才补1格，沿用满格进度归零规则。
## S8 修复后 _sync_grenade_mode 退出无限态会恢复进入前的有限库存，因此"强化期下台返还"第一次真正能生效
## （修复前退出即补满，restore_one_skill_charge 在这里几乎恒为 false）。
func _complete_withdrawal_dismount(had_window: bool, in_window: bool) -> void:
	if not had_window:
		return
	withdrawal_window_left = 0.0
	if not in_window or is_downed or current_hp <= 0.0:
		return
	_sync_grenade_mode()
	if restore_one_skill_charge():
		withdrawal_refunds += 1

## 转进I：合法"高台→地面"过渡完成时开启（刷新到满）地面普通枪弹攻速窗口，不叠强度。
func _complete_redeploy_dismount() -> void:
	var seconds: float = _ks_stat("redeployment", "redeploy_fire_seconds")
	if seconds > 0.0 and not is_downed:
		redeploy_fire_left = seconds

## 转进II：登台过渡完成时，若上一次合法离开的高台不是当前高台，获得一次不叠加的主动E范围强化机会。
## 首次登台（没有离开记录）与同台上下都不算换台。
func _complete_redeploy_mount() -> void:
	var previous: Object = _redeploy_left_platform.get_ref() if _redeploy_left_platform != null else null
	if previous == null or not is_instance_valid(platform) or previous == platform:
		return
	if _ks_stat("redeployment", "redeploy_grenade_radius_scale") <= 0.0 or is_downed:
		return
	redeploy_grenade_token = true
	redeploy_tokens_granted += 1

## 转进III：这一枚强化榴弹首次产生合法受伤回执时回调；按当前有限容量补1格，倒地/无限/已离房不补也不记欠账。
func on_redeploy_grenade_hit() -> void:
	if is_downed or current_hp <= 0.0 or not is_inside_tree():
		return
	_sync_grenade_mode()
	if restore_one_skill_charge():
		redeploy_refunds += 1

## 地面强化2.5秒、普通5秒一格；高台强化不计有限储能。
func _update_grenade_recharge(delta: float) -> void:
	_sync_grenade_mode()
	if _infinite_grenades:
		return
	if grenade_charges >= GameState.get_skill_capacity(effect_role()):
		grenade_recharge = 0.0
		return
	grenade_recharge += delta * grenade_recharge_speed()
	var interval: float = _grenade_recharge_interval()
	while grenade_recharge >= interval and grenade_charges < GameState.get_skill_capacity(effect_role()):
		grenade_recharge -= interval
		grenade_charges += 1
	if grenade_charges >= GameState.get_skill_capacity(effect_role()):
		grenade_recharge = 0.0

## 每格榴弹补充时间：充能系列（碎骨 -1/-2 秒）按角色缩短，C012 倍率最后统一乘入。
func _grenade_recharge_interval() -> float:
	return maxf(0.5, (2.5 if form_buff_time_left > 0.0 else GRENADE_RECHARGE) - GameState.get_recharge_reduction(effect_role()) + _ks_stat("bone_slash", "grenade_recharge_penalty") + _ks_stat("heavy_shell", "grenade_recharge_penalty") + _ks_stat("repay", "repay_recharge_penalty")) * GameState.skill_cooldown_multiplier(effect_role())

## C021：为正在充能的榴弹格补上 seconds 秒（按当前充能速度换算，不超过本格所需）；无限榴弹或满格为 0。
func reduce_skill_cooldown(seconds: float) -> float:
	if seconds <= 0.0 or _infinite_grenades or grenade_charges >= GameState.get_skill_capacity(effect_role()):
		return 0.0
	var speed: float = maxf(grenade_recharge_speed(), 0.01)
	var units: float = minf(seconds * speed, maxf(0.0, _grenade_recharge_interval() - grenade_recharge))
	grenade_recharge += units
	return units / speed

## E共用技能格：地面主动斩击，高台天降榴弹；高台强化由自动炮击接管。
func request_grenade() -> bool:
	if not is_elevated:
		return request_ground_slash()
	if centurion_stun_left > 0.0 or status.is_stunned():
		return false
	_sync_grenade_mode()
	if _infinite_grenades or grenade_charges <= 0:
		return false
	if not _start_grenade_cast(1):
		return false
	_grenade_cast_active_e = true
	_repay_cast_break = _consume_repay_charge()
	grenade_charges -= 1
	return true

## 无限只在高台强化有效：进入前快照有限库存，退出时恢复这一份库存（docs/gameplay.md「不能借切换刷满」）。
## 同一次强化内 active == _infinite_grenades 直接返回，绝不会把 -1 当成快照存进来。
func _sync_grenade_mode() -> void:
	var active: bool = is_elevated and form_buff_time_left > 0.0 and not is_downed
	if active == _infinite_grenades:
		return
	_infinite_grenades = active
	var capacity: int = GameState.get_skill_capacity(effect_role())
	if active:
		## 只在真正进入无限态这一刻快照一次：当场格数与当前格的充能进度。
		if _finite_charges < 0:
			_finite_charges = clampi(grenade_charges, 0, capacity)
			_finite_recharge = grenade_recharge
		grenade_charges = -1
		grenade_recharge = 0.0
	else:
		## 退出：恢复进入无限前的有限库存；没有快照（-1）时按旧口径补满。
		grenade_charges = clampi(_finite_charges, 0, capacity) if _finite_charges >= 0 else capacity
		grenade_recharge = maxf(0.0, _finite_recharge) if _finite_charges >= 0 else 0.0
		_finite_charges = -1
		_finite_recharge = 0.0
	_auto_grenade_left = 0.0

## 自动炮击无须输入；首轮立即起手，后续每秒锁定当前准心。
func _update_auto_grenades(delta: float) -> void:
	_sync_grenade_mode()
	if not _infinite_grenades or _transition_left > 0.0:
		return
	_auto_grenade_left = maxf(0.0, _auto_grenade_left - delta)
	if _auto_grenade_left <= 0.000001 and _start_grenade_cast(5):
		_auto_grenade_left = 1.0

## HUD统一显示无限符号或有限格数，隐藏内部负数标记。
func get_grenade_stock_text() -> String:
	return "∞" if is_elevated and form_buff_time_left > 0.0 and not is_downed else "%d/%d" % [maxi(grenade_charges, 0), GameState.get_skill_capacity(effect_role())]

## 开炮锁定落点和伤害；五枚落在准心12px内，允许重合。
func _start_grenade_cast(count: int) -> bool:
	if not is_elevated or is_downed or _grenade_cast_left > 0.0 or _transition_left > 0.0 or not _valid_grenade_floor(grenade_aim):
		return false
	_grenade_cast_points.clear()
	for index: int in range(count):
		var point: Vector2 = grenade_aim
		if count > 1:
			for attempt: int in range(4):
				var offset: Vector2 = Vector2.RIGHT.rotated(randf_range(0.0, TAU)) * sqrt(randf()) * SKY_SCATTER_RADIUS
				var candidate: Vector2 = grenade_aim + offset
				if _valid_grenade_floor(candidate):
					point = candidate
					break
		_grenade_cast_points.append(point)
	_grenade_cast_damage = (GRENADE_BASE_DAMAGE + GameState.get_damage_bonus(effect_role()) + get_flat_damage_bonus() + temp_damage_bonus + _grenade_damage_bonus()) * get_damage_scale()
	_repay_cast_break = 0
	_grenade_cast_active_e = false ## 由 request_grenade 在成功起手后标记；自动五榴弹保持 false
	_grenade_cast_left = GRENADE_WINDUP + GRENADE_FIRE
	_burst_directions.clear()
	_gun_pose_left = 0.0
	_update_skull_pose()
	return true

## 抬炮0.18秒后天降；后坐0.22秒结束前普攻及新E均锁定。
func _update_grenade_cast(delta: float) -> void:
	if _grenade_cast_left <= 0.0:
		return
	_grenade_cast_left = maxf(0.0, _grenade_cast_left - delta)
	if _grenade_cast_left < 0.000001:
		_grenade_cast_left = 0.0
	if _grenade_cast_left <= GRENADE_FIRE + 0.000001 and not _grenade_cast_points.is_empty():
		## 转进II/III：只在主动E真正发射这一刻消费换台机会，参数随弹体快照（之后切人/离台不取消）。
		var redeploy: bool = _grenade_cast_active_e and redeploy_grenade_token and is_elevated and _grenade_cast_points.size() == 1
		var radius_scale: float = _ks_stat("redeployment", "redeploy_grenade_radius_scale") if redeploy else 1.0
		for point: Vector2 in _grenade_cast_points:
			var grenade: SkullGrenade = _spawn_grenade(point, Vector2.ZERO, true, _grenade_cast_damage, _grenade_cast_points.size() == 1, false, maxf(radius_scale, 1.0))
			grenade.repay_break_bonus = _repay_cast_break if _grenade_cast_active_e else 0
			if redeploy and _ks_stat("redeployment", "redeploy_grenade_refund") > 0.0:
				grenade.refund_on_hit = true
		if redeploy:
			redeploy_grenade_token = false
		_grenade_cast_active_e = false
		_repay_cast_break = 0
		_grenade_cast_points.clear()

## 台上准心不再按身体距离收束，只限制在地图铺设范围内，镜头随准心移动。
func _clamp_aim_to_map(point: Vector2) -> Vector2:
	var ground: TileMapLayer = _get_ground_layer()
	if ground == null or ground.tile_set == null:
		return point
	var used: Rect2i = ground.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return point
	var half_tile: Vector2 = Vector2(ground.tile_set.tile_size) * 0.5
	var top_left: Vector2 = ground.to_global(ground.map_to_local(used.position) - half_tile)
	var bottom_right: Vector2 = ground.to_global(ground.map_to_local(used.end - Vector2i.ONE) + half_tile)
	return Vector2(clampf(point.x, minf(top_left.x, bottom_right.x), maxf(top_left.x, bottom_right.x)), clampf(point.y, minf(top_left.y, bottom_right.y), maxf(top_left.y, bottom_right.y)))

## 落点必须是地图内合法地面，准心红色表示当前不可投。
func _valid_grenade_floor(point: Vector2) -> bool:
	return _valid_drop_floor(point)

## ===== 托管评估用只读探针：只回答问题，不改变任何行为 =====

## 现在的普通枪是否真能出手（含制高II锁枪、抬炮后坐与上下台过渡锁）。
func gun_output_ready() -> bool:
	return not _gun_locked() and _grenade_cast_left <= 0.0 and _transition_left <= 0.0

## 天降榴弹的实际爆炸半径：与 SkullGrenade 入树时的乘链同序，不含随机暴击。
func grenade_blast_radius() -> float:
	var radius: float = SkullGrenade.DEFAULT_BLAST_RADIUS
	radius *= 1.0 - _ks_stat("molten_grenade", "grenade_radius_penalty")
	radius *= CollectibleCatalog.explosion_radius_scale()
	if redeploy_grenade_token:
		radius *= maxf(1.0, _ks_stat("redeployment", "redeploy_grenade_radius_scale"))
	return radius

## 该点能否作为天降落点（与准心判定同一函数）。
func can_drop_at(point: Vector2) -> bool:
	return _valid_grenade_floor(point)

## 高台强化期间的无限库存哨兵：AI 不再直接拿 grenade_charges 与 0 比较。
func has_infinite_stock() -> bool:
	return _infinite_grenades

## 上该台是否构成"换台"（转进II收益）；托管选台权衡用，不改变收益逻辑本身。
func redeploy_switch_value(target: Node) -> bool:
	if target == null or _ks_stat("redeployment", "redeploy_grenade_radius_scale") <= 0.0:
		return false
	var previous: Object = _redeploy_left_platform.get_ref() if _redeploy_left_platform != null else null
	return previous != null and previous != target

## 普通三散弹/五短点射；强化三榴弹/单榴弹，中心方向先吸附八向。
func _fire_bullets(base_direction: Vector2) -> bool:
	if _grenade_cast_left > 0.0 or _gun_locked():
		return false
	var aim: Vector2 = snap_attack_direction(base_direction)
	if aim == Vector2.ZERO:
		return false
	_last_gun_direction = aim
	_gun_pose_left = 0.16
	if form_buff_time_left > 0.0:
		var count: int = 1 if is_elevated else 3
		for index: int in range(count):
			var angle: float = 0.0 if count == 1 else float(index - 1) * 8.0
			_spawn_grenade(global_position, aim.rotated(deg_to_rad(angle)), false)
	elif is_elevated:
		_emit_gun_bullet(aim.rotated(deg_to_rad(randf_range(-6.0, 6.0))))
		for index: int in range(4):
			_burst_directions.append(aim.rotated(deg_to_rad(randf_range(-6.0, 6.0))))
		_burst_gap = minf(0.04, _get_effective_fire_interval() / 5.0)
		_burst_wait = _burst_gap
	else:
		for angle: float in [-8.0, 0.0, 8.0]:
			_emit_gun_bullet(aim.rotated(deg_to_rad(angle)))
	## 散射共用一个炮口，连射的后续弹在各自发射帧补闪。
	_update_skull_pose(aim)
	_show_gun_flash(aim)
	return true


## 使用本次瞄准姿势的真实炮口，台上偏移也由绘制节点一并换算。
func _show_gun_flash(direction: Vector2) -> void:
	var muzzle: Vector2 = _skull_visual.get("weapon_muzzle_point")
	COMBAT_FEEDBACK.release(self, direction, 0, true, false, _skull_visual.to_global(muzzle), COMBAT_FEEDBACK.Weapon.CANNON)

## 五连发每0.04秒实际生成一枚，锁定本轮方向；不逐弹重新吸附。
func _update_burst(delta: float) -> void:
	if _grenade_cast_left > 0.0 or _gun_locked():
		_burst_directions.clear()
		return
	if _burst_directions.is_empty():
		return
	_burst_wait -= delta
	while _burst_wait <= 0.0 and not _burst_directions.is_empty():
		var burst_direction: Vector2 = _burst_directions.pop_front()
		_emit_gun_bullet(burst_direction)
		## 连射尚未结束时保持抬枪，最后一发之后再平滑收回。
		_gun_pose_left = maxf(_gun_pose_left, 0.105)
		_update_skull_pose(burst_direction)
		_show_gun_flash(burst_direction)
		_burst_wait += _burst_gap

## 发弹绕开父类再次八向吸附，保留±8度及小集束偏移。
func _emit_gun_bullet(direction: Vector2) -> void:
	var bullet: Bullet = BULLET_SECNE.instantiate() as Bullet
	bullet.set_damage_source(self)
	bullet.damage = (1.0 + GameState.get_damage_bonus(effect_role()) + get_flat_damage_bonus() + temp_damage_bonus) * get_damage_scale()
	bullet.pierce_remaining = 0 ## 穿甲弹不再给碎骨的枪弹穿透，改为 50% 破防。
	bullet.defense_scale = get_defense_scale()
	if is_elevated and _ks_stat("vantage", "elevated_bullet_ignores_obstacles") > 0.0:
		bullet.obstacle_pass_rect = vantage_pass_rect()
	bullet.setup(direction)
	get_parent().add_child(bullet)
	bullet.launch_from(global_position, global_position + direction * bullet_spawn_distance)

## 优势枪位：地面层外框内缩一格多作为“内部区域”，其中的地图障碍放行，外圈墙体视为房间边界。
func vantage_pass_rect() -> Rect2:
	var ground: TileMapLayer = _get_ground_layer()
	if ground == null or ground.tile_set == null:
		return Rect2()
	var used: Rect2i = ground.get_used_rect()
	if used.size.x <= 2 or used.size.y <= 2:
		return Rect2()
	var tile: Vector2 = Vector2(ground.tile_set.tile_size) * ground.global_scale.abs()
	var top_left: Vector2 = ground.to_global(ground.map_to_local(used.position)) - tile * 0.5
	return Rect2(top_left, Vector2(used.size) * tile).grow(-(tile.x + 1.0))

## 当前伤害倍率：奖励房"攻击"系列的伤害倍率项（+0.1~+0.5，覆盖式）加在这里，
## 未获得任何效果时为 0，行为与旧版逐位一致。
func get_damage_scale() -> float:
	return DAMAGE_SCALE + GameState.get_damage_scale(effect_role())


## 攻击系列的"额外伤害"项（每级 +0.5）；未获得时为 0。
func get_flat_damage_bonus() -> float:
	return GameState.get_damage_flat(effect_role())


## 骨斩IV：只加榴弹的伤害项（+2），不影响枪弹与近战。
func _grenade_damage_bonus() -> float:
	return _ks_stat("bone_slash", "grenade_damage_bonus")

## 碎骨的穿甲弹 = 无视 50% 防御（不再穿透敌人）；未持有时完全遵守防御。
func get_defense_scale() -> float:
	if bullet_pierce > 0:
		return ARMOR_PIERCE_SCALE
	return 1.0

## 碎骨所有攻击统一 (基础 + 加成) × 倍率，避免"只有子弹吃倍率"的不一致。
func get_attack_damage() -> float:
	var base: float = sprint_damage if sprint_time_left > 0.0 else melee_damage
	var bonus: float = GameState.get_damage_bonus(effect_role()) + get_flat_damage_bonus() + float(temp_damage_bonus) + (1.0 if attack_override == AttackOverride.THRUST else 0.0)
	return (base + bonus) * get_damage_scale() + _ks_stat("bayonet", "stab_damage_bonus")

## 强化普攻榴弹不消耗储能，E天降独立恢复；radius_scale 只给转进II强化的那一枚主动E。
func _spawn_grenade(point: Vector2, direction: Vector2, sky: bool, locked_damage: float = -1.0, show_marker: bool = true, homing: bool = false, radius_scale: float = 1.0) -> SkullGrenade:
	var grenade: SkullGrenade = GRENADE_SCRIPT.new() as SkullGrenade
	grenade.radius_scale = radius_scale
	grenade.source = self
	grenade.damage = locked_damage if locked_damage >= 0.0 else (GRENADE_BASE_DAMAGE + GameState.get_damage_bonus(effect_role()) + get_flat_damage_bonus() + temp_damage_bonus + _grenade_damage_bonus()) * get_damage_scale()
	## 瞬爆/重炮：生成时一次性确定暴击并随弹体携带；重炮在入树（_ready 计算半径）前乘入，判定与特效同步。
	var crit: Dictionary = flashburst_crit()
	if bool(crit["is_crit"]):
		grenade.is_crit = true
		grenade.damage *= float(crit["multiplier"])
		grenade.radius_scale *= maxf(1.0, _ks_stat("heavy_shell", "crit_blast_radius_scale"))
	grenade.defense_scale = get_defense_scale()
	if _ks_stat("molten_grenade", "spell_grenade") > 0.0:
		grenade.damage_kind = &"spell"
		grenade.magic_ignore = _ks_stat("molten_grenade", "magic_ignore")
		grenade.blast_radius *= 1.0 - _ks_stat("molten_grenade", "grenade_radius_penalty")
	grenade.homing = homing
	grenade.show_landing_marker = show_marker
	grenade.from_sky = sky
	grenade.direction = direction
	grenade.pierce_remaining = 0 ## 碎骨的穿甲弹改为无视 50% 防御，不再穿透敌人。
	get_parent().add_child(grenade)
	grenade.global_position = point
	return grenade

## 米莎的榴弹炮：从她身边发射，伤害、暴击、击杀归因与效果全部等同碎骨本人打出。
func fire_misha_grenade(origin: Vector2, direction: Vector2) -> void:
	_spawn_grenade(origin, direction, false)

## 基础每轮0.56/0.66秒，强化0.46(地面)/0.36(台上)秒，射速道具与奖励继续叠加。
func _get_effective_fire_interval() -> float:
	var base: float = 0.66 if is_elevated else 0.56
	if form_buff_time_left > 0.0:
		base = 0.36 if is_elevated else GROUND_BUFF_INTERVAL
	var rapid: float = rapid_fire_rate_multiplier / DEFAULT_FIRE_RATE_MULTIPULIER
	var mount_bonus: float = _ks_stat("mount_gun", "elevated_fire_bonus") if is_elevated else 0.0
	var vantage_scale: float = maxf(0.01, 1.0 - _ks_stat("vantage", "elevated_fire_penalty")) if is_elevated else 1.0
	return base / maxf(vantage_scale * rapid * (1.0 + GameState.get_fire_bonus(effect_role()) + CollectibleCombat.full_shield_attack_speed(self)) * (1.0 + mount_bonus) * (1.0 + _redeploy_fire_bonus()), 0.01)

## 转进I：只强化地面普通枪弹（非形态强化的飞行榴弹、非高台），窗口期间射击间隔除以1.2。
func _redeploy_fire_bonus() -> float:
	if redeploy_fire_left <= 0.0 or is_elevated or form_buff_time_left > 0.0:
		return 0.0
	return _ks_stat("redeployment", "redeploy_fire_bonus")

## 只特化形态强化，其余道具继续走共享结算与领取锁。
func apply_pickup(config: PickupConfig) -> bool:
	if is_downed or config == null:
		return false
	config = CollectibleCatalog.enhance_pickup(config)
	if config.pickup_type == PickupConfig.PickupType.SPIRAL:
		form_buff_time_left = maxf(form_buff_time_left, config.duration)
		_refresh_shooting_timer_wait_time()
		_burst_directions.clear()
		_attack_elapsed = -1.0
		_sync_grenade_mode()
		_on_pickup_collected()
		_publish_pickup_notice(config, "三连榴弹／台上自动五枚炮击（%.1f秒）" % form_buff_time_left)
		_share_wide_pickup(config)
		return true
	return super.apply_pickup(config)

## 地面E消耗一格技能：附近优先朝最近可攻击敌人，否则沿当前身体面向斩击。
func request_ground_slash() -> bool:
	if is_downed or is_elevated or centurion_stun_left > 0.0 or status.is_stunned():
		return false
	if _transition_left > 0.0 or _hook_left > 0.0 or _grenade_cast_left > 0.0 or _attack_elapsed >= 0.0 or _attack_cooldown > 0.0:
		return false
	_sync_grenade_mode()
	if grenade_charges <= 0:
		return false
	var nearest: Enemy = null
	var distance: float = get_attack_radius()
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or enemy.is_stealthed() or not can_attack_enemy(enemy):
			continue
		var gap: float = global_position.distance_to(enemy.global_position)
		if gap <= distance:
			nearest = enemy
			distance = gap
	var direction: Vector2 = Vector2.LEFT if visual_facing == &"left" else (Vector2.UP if visual_facing == &"up" else (Vector2.DOWN if visual_facing == &"down" else Vector2.RIGHT))
	if nearest != null:
		var target_direction: Vector2 = global_position.direction_to(nearest.global_position)
		if target_direction != Vector2.ZERO:
			direction = target_direction
	_relay_box_ref = null
	_attack_dir = direction
	if is_controlled and _relay_allowed():
		var box_distance: float = get_attack_radius()
		for node: Node in get_tree().get_nodes_in_group(&"w_time_bomb"):
			var box: Node2D = node as Node2D
			if _relay_box_valid(box) and _attack_contains(box.global_position - global_position) and _has_line_to(box.global_position):
				var gap: float = global_position.distance_to(box.global_position)
				if gap <= box_distance:
					_relay_box_ref = weakref(box)
					box_distance = gap
	_attack_elapsed = 0.0
	_attack_hit = false
	_attack_cooldown = _melee_cooldown()
	_repay_slash_break = _consume_repay_charge()
	grenade_charges -= 1
	if _ks_stat("bayonet", "stab_damage_bonus") > 0.0 and not GameState.effect_drawbacks_removed("sk_bayonet"):
		_burst_directions.clear()
	return true

## 只推进已按E起手的斩击：0.20秒命中、0.42秒结束，不因敌人靠近自行起手。
func _update_skull_melee(delta: float) -> void:
	if _attack_elapsed < 0.0:
		return
	_attack_elapsed += delta
	if not _attack_hit and _attack_elapsed >= 0.20:
		_attack_hit = true
		_resolve_slash()
		_resolve_relay_box()
	if _attack_elapsed >= 0.42:
		_attack_elapsed = -1.0
		_repay_slash_break = 0

## 台上扩大到96px拾取（广域/搜刮继续叠加），通过原领取锁避免抢拾重复结算。
func _collect_elevated_pickups() -> void:
	_collect_pickups_in_radius(global_position, (ELEVATED_PICKUP_RADIUS + _pickup_reach_bonus()) * pickup_reach_scale())

## 广域 / 搜刮：扩大拾取范围（没有这两个系列时半径增量恒为 0，地面行为逐位不变）。
func _update_wide_pickups(delta: float) -> void:
	scavenge_left = maxf(0.0, scavenge_left - delta)
	if is_downed:
		return
	var bonus: float = _pickup_reach_bonus()
	if bonus <= 0.0:
		return
	_collect_pickups_in_radius(global_position, (PICKUP_REACH + bonus) * pickup_reach_scale())

## 当前额外拾取半径 = 广域（按等级）+ 搜刮（拾取后的一段时间内）。
func _pickup_reach_bonus() -> float:
	var bonus: float = _ks_stat("wide", "pickup_radius_bonus")
	if scavenge_left > 0.0:
		bonus += _ks_stat("scavenge", "scavenge_radius_bonus")
	return bonus

## 搜刮：拾取道具成功后短时间进一步扩大拾取范围。
func _on_pickup_collected() -> void:
	if randf() < _ks_stat("supply", "dud_drop_chance"):
		_spawn_dud()
	var seconds: float = _ks_stat("scavenge", "scavenge_seconds")
	if seconds > 0.0:
		scavenge_left = maxf(scavenge_left, seconds)


## 制高 I/II：在高台连续停留 high_ground_delay 秒后进入「制高」，持续让范围内敌人陷入虚弱；
## II 级额外让"处于虚弱的敌人破防计时停止流逝"。离开高台立刻退出（计时归零）。
func _update_high_ground(delta: float) -> void:
	if is_downed:
		high_ground_left = 0.0
		_suppression_left = 0.0
		return
	if is_elevated:
		high_ground_left += delta
		if not is_high_ground_active():
			return
		_suppression_origin = global_position
	else:
		high_ground_left = 0.0
		if _suppression_left <= 0.0:
			return
		_suppression_left = maxf(0.0, _suppression_left - delta)
	var radius: float = _ks_stat("high_ground", "high_ground_radius")
	var seconds: float = _ks_stat("high_ground", "weaken_seconds") if is_elevated else minf(0.15, _suppression_left)
	var freeze: bool = _ks_stat("high_ground", "weaken_freezes_break") > 0.0
	if seconds <= 0.0:
		return
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or enemy.global_position.distance_to(_suppression_origin) > radius:
			continue
		enemy.apply_weaken(seconds)
		if freeze:
			enemy.status.break_frozen = true


## 制高是否已经成型（供 HUD/测试读取）。
func is_high_ground_active() -> bool:
	if not is_elevated or is_downed:
		return false
	var delay: float = _ks_stat("high_ground", "high_ground_delay")
	return delay > 0.0 and high_ground_left >= delay

## 持续射击输入优先于移动朝向，跨越开枪冷却保持稳定；步相和刀光独立。
func _update_skull_pose(shoot_input: Vector2 = Vector2.ZERO) -> void:
	var moving: bool = not is_elevated and velocity.length_squared() > 1.0
	var gun_direction: Vector2 = _last_gun_direction
	if shoot_input != Vector2.ZERO:
		gun_direction = snap_attack_direction(shoot_input)
		visual_facing = _skull_direction_facing(gun_direction)
	elif is_elevated or _gun_pose_left > 0.0:
		visual_facing = _skull_direction_facing(_last_gun_direction)
	elif _attack_elapsed >= 0.0:
		gun_direction = _attack_dir
		visual_facing = _skull_direction_facing(_attack_dir)
	elif moving:
		visual_facing = _skull_direction_facing(velocity)
		gun_direction = Vector2.LEFT if visual_facing == &"left" else (Vector2.RIGHT if visual_facing == &"right" else (Vector2.UP if visual_facing == &"up" else Vector2.DOWN))
	else:
		gun_direction = Vector2.LEFT if visual_facing == &"left" else (Vector2.RIGHT if visual_facing == &"right" else (Vector2.UP if visual_facing == &"up" else Vector2.DOWN))
	_sync_pose(StringName("move_%s" % visual_facing), -1.0 if moving else 0.0)
	_skull_visual.call("set_locomotion", visual_facing, moving)
	var action: String = "shoot" if _gun_pose_left > 0.0 else "idle"
	var progress: float = 1.0 - _gun_pose_left / 0.16 if _gun_pose_left > 0.0 else 0.0
	if _grenade_cast_left > GRENADE_FIRE + 0.000001:
		action = "grenade_windup"
		progress = (GRENADE_WINDUP + GRENADE_FIRE - _grenade_cast_left) / GRENADE_WINDUP
	elif _grenade_cast_left > 0.0:
		action = "grenade_fire"
		progress = 1.0 - _grenade_cast_left / GRENADE_FIRE
	var phase: int = 2 if form_buff_time_left > 0.0 else 1
	if int(_skull_visual.get("phase_index")) != phase:
		_skull_visual.call("set_phase", phase)
	_skull_visual.position.y = -4.0 if is_elevated else 0.0
	## 迷彩闪避与隐匿：半透明
	_skull_visual.modulate.a = 0.45 if _camouflage_flash_left > 0.0 else (STEALTH_BODY_ALPHA if status.is_stealthed() and not is_downed else 1.0)
	_skull_visual.set("melee_time", _attack_elapsed)
	_skull_visual.call("set_action", action, progress, gun_direction)
	var slash_progress: float = -1.0
	if not is_downed and not is_elevated and _attack_elapsed >= 0.12 and _attack_elapsed <= 0.34:
		slash_progress = clampf((_attack_elapsed - 0.12) / 0.22, 0.0, 1.0)
	_skull_slash.call("set_slash", slash_progress, _attack_dir, get_attack_radius())

## 纯上/下对应背/正；所有斜向按左右分组，与玩家指定映射一致。
func _skull_direction_facing(direction: Vector2) -> StringName:
	if absf(direction.x) > 0.001:
		return &"left" if direction.x < 0.0 else &"right"
	return &"up" if direction.y < 0.0 else &"down"

## 四向动画切换保留步相，移动射击不会重置为站立帧。
func _is_locomotion_animation(animation: StringName) -> bool:
	return String(animation).begins_with("move_")

## 准心直接显示爆炸32px覆盖圈，合法落点青色、非法红色。
func _draw_reticle() -> void:
	var color: Color = Color("70e0cf") if _valid_grenade_floor(grenade_aim) else Color("ec6574")
	var radius: float = 32.0 * (1.0 - _ks_stat("molten_grenade", "grenade_radius_penalty"))
	if redeploy_grenade_token:
		radius *= maxf(1.0, _ks_stat("redeployment", "redeploy_grenade_radius_scale")) ## 转进II：准心预告强化后的范围
	_reticle.draw_arc(Vector2.ZERO, radius, 0, TAU, 32, Color(color, 0.5), 1)
	_reticle.draw_line(Vector2(-5, 0), Vector2(5, 0), color, 1)
	_reticle.draw_line(Vector2(0, -5), Vector2(0, 5), color, 1)

## 倒地释放平台并取消尚未发出的连射；已射出榴弹继续生效。
func force_down() -> void:
	_leave_platform()
	_burst_directions.clear()
	_transition_left = 0.0
	_handoff_keep_cooldown = false
	_dismount_in_transition = false
	_mount_in_transition = false
	withdrawal_window_left = 0.0
	redeploy_fire_left = 0.0
	_grenade_cast_left = 0.0
	_grenade_cast_points.clear()
	_skull_slash.call("set_slash", -1.0, Vector2.RIGHT, melee_range)
	_reticle.hide()
	super.force_down()

## 重置角色恢复初始盾与满储能，台体保留在地图。
func reset_member() -> void:
	_repay_charges = 0
	_repay_cast_break = 0
	_repay_slash_break = 0
	_leave_platform()
	super.reset_member()
	shield_cells = 1.0
	grenade_charges = GameState.get_skill_capacity(effect_role())
	grenade_recharge = 0.0
	_finite_charges = -1
	_finite_recharge = 0.0
	mount_cooldown = 0.0
	_gamma_left = 0.0
	_stab_charge_left = 0.0
	_dismount_recharge_left = 0.0
	_suppression_left = 0.0
	_transition_left = 0.0
	_handoff_keep_cooldown = false
	_dismount_in_transition = false
	_mount_in_transition = false
	withdrawal_window_left = 0.0
	withdrawal_cooldown_left = 0.0
	_withdrawal_cooldown_total = 0.0
	redeploy_fire_left = 0.0
	_redeploy_left_platform = null
	_burst_directions.clear()
	_grenade_cast_left = 0.0
	_grenade_cast_points.clear()
	_skull_slash.call("set_slash", -1.0, Vector2.RIGHT, melee_range)
	_reticle.hide()
	body_sprite.play(&"move")
	shield_changed.emit(shield_cells)

## 转进：任何离台（正式下台、倒地、强制下台、高台被毁）都记下离开的高台并作废未用机会，
## 复活/重登同一座高台不算换台；被迫离台不冒充合法下台，不开转进I窗口。
func note_platform_left(from: Node) -> void:
	if is_instance_valid(from):
		_redeploy_left_platform = weakref(from)
	redeploy_grenade_token = false
	_mount_in_transition = false

## 释放占位后尽可能使用安全落点。
func _leave_platform() -> void:
	if is_instance_valid(platform):
		note_platform_left(platform)
		var exit: Vector2 = platform.find_exit(self)
		if exit.is_finite():
			global_position = exit
		platform.release(self)
	platform = null
	is_elevated = false
	redeploy_grenade_token = false ## 被迫离台同样作废换台机会，不带到地面
	collision_mask |= 16
	_sync_grenade_mode()

## 经验修补的未兑换击杀随角色存档，使用布置房间检查点时的进度重试。
var _field_repair_kills: int = 0

## 只由刺刀与榴弹的实际击杀入口登记。
func record_field_repair_kill() -> void:
	var threshold: int = int(_ks_stat("field_repair", "repair_kills"))
	if threshold <= 0:
		return
	_field_repair_kills += 1
	var rewards: int = floori(float(_field_repair_kills) / float(threshold))
	if rewards <= 0:
		return
	_field_repair_kills %= threshold
	if current_hp > 0.0 and not is_downed:
		var maximum: float = float(GameState.get_max_shield_cells(effect_role()))
		var before: float = shield_cells
		shield_cells = minf(maximum, shield_cells + float(rewards) * _ks_stat("field_repair", "repair_shield"))
		if shield_cells > before:
			shield_changed.emit(shield_cells)

## 跨房只保留储能/进度/CD（含撤收内部触发CD的剩余战斗秒数）；新房必须重新选择地图高台，撤收II短机会不跨房。
## 无限态期间保存"进入无限前"的有限库存快照，退出无限后与还原值一致。
func capture_role_state() -> Dictionary:
	var capacity: int = GameState.get_skill_capacity(effect_role())
	var stock: int = grenade_charges
	var recharge: float = grenade_recharge
	if _infinite_grenades:
		stock = clampi(_finite_charges, 0, capacity) if _finite_charges >= 0 else capacity
		recharge = maxf(0.0, _finite_recharge) if _finite_charges >= 0 else 0.0
	return {"repay_charges": mini(_repay_charges, maxi(0, stock)), "field_repair_kills": _field_repair_kills, "grenade_charges": stock, "grenade_recharge": recharge, "mount_cooldown": mount_cooldown, "withdrawal_cooldown": withdrawal_cooldown_left, "withdrawal_cooldown_total": _withdrawal_cooldown_total, "finite_charges": _finite_charges, "finite_recharge": _finite_recharge}

## 重试恢复真实入场储能，不借重新实例化刷满榴弹或撤收CD。
func restore_role_state(state: Dictionary) -> void:
	_field_repair_kills = maxi(0, int(state.get("field_repair_kills", 0)))
	grenade_charges = clampi(int(state.get("grenade_charges", GameState.get_skill_capacity(effect_role()))), 0, GameState.get_skill_capacity(effect_role()))
	_repay_charges = clampi(int(state.get("repay_charges", 0)), 0, grenade_charges)
	_repay_cast_break = 0
	_repay_slash_break = 0
	grenade_recharge = maxf(0.0, float(state.get("grenade_recharge", 0.0)))
	mount_cooldown = maxf(0.0, float(state.get("mount_cooldown", 0.0)))
	withdrawal_cooldown_left = maxf(0.0, float(state.get("withdrawal_cooldown", 0.0)))
	_withdrawal_cooldown_total = maxf(withdrawal_cooldown_left, float(state.get("withdrawal_cooldown_total", 0.0)))
	withdrawal_window_left = 0.0
	_dismount_in_transition = false
	## 无限态的快照也要跟着存档链走：-1 表示没有保存过（跨房后不会凭空恢复满格）。
	_finite_charges = clampi(int(state.get("finite_charges", -1)), -1, GameState.get_skill_capacity(effect_role()))
	_finite_recharge = maxf(0.0, float(state.get("finite_recharge", 0.0)))

## 预测采用实际散射对线和倍率，避免Boss把碎骨当成W估算。
func estimate_threat_damage(target: Vector2, window: float) -> float:
	if is_downed or window <= 0.0 or not _has_line_to(target):
		return 0.0
	var offset: Vector2 = target - global_position
	var aim: Vector2 = snap_attack_direction(offset)
	var count: int = 0
	var angles: Array[float] = []
	angles.assign([-6.0, -3.0, 0.0, 3.0, 6.0] if is_elevated else [-8.0, 0.0, 8.0])
	if form_buff_time_left > 0.0 and is_elevated:
		angles = [0.0]
	for angle: float in angles:
		var direction: Vector2 = aim.rotated(deg_to_rad(angle))
		if absf(offset.cross(direction)) <= (32.0 if form_buff_time_left > 0.0 else 6.0):
			count += 1
	var speed: float = 200.0 if form_buff_time_left > 0.0 else 320.0
	var ready: float = maxf(shooting_timer.time_left, _grenade_cast_left) + offset.length() / speed
	if ready > window:
		return 0.0
	var attacks: float = 1.0 + floorf((window - ready) / _get_effective_fire_interval())
	var damage: float = (7.0 + GameState.get_damage_bonus(effect_role()) + get_flat_damage_bonus() + temp_damage_bonus) * get_damage_scale() if form_buff_time_left > 0.0 else (1.0 + GameState.get_damage_bonus(effect_role()) + get_flat_damage_bonus() + temp_damage_bonus) * get_damage_scale()
	var total: float = attacks * damage * count
	if not is_elevated and grenade_charges > 0 and offset.length() <= get_attack_radius() and _attack_cooldown <= window:
		total += get_attack_damage()
	return total

## 场景卸载时不留下弱引用占位。
func _exit_tree() -> void:
	if is_instance_valid(platform):
		platform.release(self)

## 刺阵使用真实范围与刀光，普通形态刺刀期间暂停枪弹。
func get_attack_radius() -> float:
	return super.get_attack_radius() * (1.0 + _ks_stat("bayonet", "stab_radius_bonus"))

## 刺刀攻击间隔：灼刃攻速代价统一换算。
func _melee_cooldown() -> float:
	return melee_interval / maxf(0.01, 1.0 - _ks_stat("burning_blade", "melee_attack_penalty"))

## 架枪充能按速度修正，不改库存容量。
func grenade_recharge_speed() -> float:
	if is_elevated:
		return maxf(0.01, 1.0 - _ks_stat("mount_gun", "elevated_recharge_penalty"))
	return 1.0 + (_ks_stat("mount_gun", "dismount_recharge_bonus") if _dismount_recharge_left > 0.0 else 0.0)

## 接力II：碎骨作用于有限榴弹储存——当前正在恢复的一格剩余时间×scale；满格或无限状态不生效、不递推。
func _relay_shorten_recharge(scale: float) -> void:
	_sync_grenade_mode()
	if _infinite_grenades or grenade_charges < 0 or grenade_charges >= GameState.get_skill_capacity(effect_role()):
		return
	var remaining: float = maxf(0.0, _grenade_recharge_interval() - grenade_recharge)
	grenade_recharge += remaining * (1.0 - scale)

## 刺阵与制高II仅锁枪，不锁天降榴弹。
func _gun_locked() -> bool:
	return (_attack_elapsed >= 0.0 and _ks_stat("bayonet", "stab_damage_bonus") > 0.0 and not GameState.effect_drawbacks_removed("sk_bayonet")) or (is_high_ground_active() and _ks_stat("high_ground", "suppression_blocks_gun") > 0.0)

## 刺刀独立结算法伤、破防与刺阵充能，不经过弑君者专属暴击链。
func _attack_enemy(enemy: Enemy) -> void:
	if enemy == null or enemy.is_dead:
		return
	var broken: bool = enemy.has_defense_break()
	var initial_break: bool = _melee_initial_break_ready(enemy)
	var receipt: int = enemy.damage_receipt_serial
	var spell: bool = _ks_stat("burning_blade", "spell_melee") > 0.0
	var previous_attack: int = CollectibleCombat.begin_basic_attack(self)
	var crit: Dictionary = flashburst_crit()
	var stab_damage: float = get_attack_damage() * float(crit["multiplier"])
	if spell:
		enemy.take_spell_damage(stab_damage, self, _ks_stat("burning_blade", "magic_ignore"))
	else:
		enemy._take_damage(stab_damage, self, &"direct", false, get_defense_scale())
	CollectibleCombat.end_basic_attack(previous_attack)
	if bool(crit["is_crit"]) and enemy.damage_receipt_serial != receipt:
		_apply_heavy_blade(enemy)
	if enemy.is_dead:
		if enemy.kill_credit() == self:
			record_field_repair_kill()
		if _ks_stat("bayonet", "stab_kill_charge") > 0.0 and _stab_charge_left <= 0.0:
			grenade_charges = mini(GameState.get_skill_capacity(effect_role()), maxi(0, grenade_charges) + int(_ks_stat("bayonet", "stab_kill_charge")))
			_stab_charge_left = _ks_stat("bayonet", "stab_kill_cd")
		if spell and _ks_stat("burning_blade", "burn_kill_field_seconds") > 0.0:
			_spawn_burning_ground(enemy.global_position)
		return
	var levels: int = int(_ks_stat("bone_slash", "break_levels"))
	if levels > 0:
		var upgrade: int = int(_ks_stat("bone_slash", "grenade_break_up"))
		if broken and grenade_charges == 0 and upgrade > 0:
			enemy.add_defense_break(upgrade)
		else:
			enemy.apply_defense_break(levels)
		_apply_break_slow(enemy)
		_on_defense_break_applied()
	_apply_melee_initial_break(enemy, initial_break, receipt)
	if _repay_slash_break > 0 and enemy.damage_receipt_serial != receipt and not enemy.is_dead:
		enemy.add_defense_break(_repay_slash_break)
		_on_defense_break_applied()

## 瞬爆：榴弹与刺刀的暴击资格；未持有时碎骨仍无暴击，普通枪弹从不调用。
## 最终暴击率 = 碎骨基础(0) + 瞬爆 + 通用合法加成，倍率同理，经 CombatRules 统一掷一次。
func flashburst_crit() -> Dictionary:
	var chance: float = _ks_stat("flashburst", "grenade_bayonet_crit_chance")
	if chance <= 0.0:
		return {"is_crit": false, "multiplier": 1.0}
	var role: String = effect_role()
	var bonus: float = chance + GameState.get_crit_chance_bonus(role)
	var is_crit: bool = false
	if flashburst_crit_roll_source.is_valid():
		is_crit = CombatRules.rolls_crit(role, float(flashburst_crit_roll_source.call()), bonus)
	else:
		is_crit = CombatRules.roll_crit(role, bonus)
	if not is_crit:
		return {"is_crit": false, "multiplier": 1.0}
	flashburst_crits += 1
	var damage_bonus: float = _ks_stat("flashburst", "grenade_bayonet_crit_damage") + GameState.get_crit_damage_bonus(role)
	return {"is_crit": true, "multiplier": CombatRules.crit_damage(role, damage_bonus)}

## 重刃：只在被实际受理的暴击刺刀命中后调用；击退与晕眩沿用敌人自身的免疫/Boss缩放规则。
func _apply_heavy_blade(enemy: Enemy) -> void:
	var seconds: float = _ks_stat("heavy_blade", "crit_stab_stun_seconds")
	if seconds <= 0.0 or not is_instance_valid(enemy) or enemy.is_dead:
		return
	heavy_blade_triggers += 1
	var offset: Vector2 = enemy.global_position - global_position
	if _ks_stat("heavy_blade", "crit_stab_knockback") > 0.0:
		enemy.apply_knockback(offset.normalized() if not offset.is_zero_approx() else _attack_dir, HEAVY_BLADE_KNOCKBACK)
	enemy.apply_stun(seconds)

## 普通斩击同步推动军需II未爆弹；命中仍采用原扇形。
## 地面主动E已由 request_ground_slash 授权：这一刀到达这里就说明本就合法起手，
## 命中结算不能因为托管近战标志（ai_allow_melee = "不许自动起手"）被整刀丢弃。
## 托管时刀光跳过反伤体：AI 不该把刺刀砍在会被反噬的目标上；主控仍可自己决定。
func _slash_skips_enemy(enemy: Enemy) -> bool:
	return not is_controlled and enemy.reflects_attacks()

func _resolve_slash() -> void:
	var previous_allow_melee: bool = ai_allow_melee
	ai_allow_melee = true
	super._resolve_slash()
	ai_allow_melee = previous_allow_melee
	if _ks_stat("supply", "dud_bayonet_push") <= 0.0:
		return
	for node: Node in get_tree().get_nodes_in_group(&"skull_dud"):
		var dud: Node2D = node as Node2D
		if dud != null and _attack_contains(dud.global_position - global_position):
			dud.call("push_by_bayonet", _attack_dir)

## 灼刃领域存活时禁止登台；源角色换房不带领域。
func _has_burning_ground() -> bool:
	if GameState.effect_drawbacks_removed("sk_burning_blade"):
		return false
	for node: Node in get_tree().get_nodes_in_group(&"skull_burning_ground"):
		if not node.is_queued_for_deletion() and node.get("source") == self:
			return true
	return false

## 刺刀击杀留下两秒法术火区。
func _spawn_burning_ground(point: Vector2, chain_id: int = 0) -> void:
	var field: Node2D = BURN_GROUND_SCRIPT.new() as Node2D
	field.set("source", self)
	field.set("chain_id", field.get_instance_id() if chain_id == 0 else chain_id)
	field.set("duration", _ks_stat("burning_blade", "burn_kill_field_seconds"))
	get_parent().add_child(field)
	field.global_position = point

## 军需仅在成功拾取道具后抽样，未爆弹不属于拾取道具。
func _spawn_dud() -> void:
	var dud: Node2D = DUD_SCRIPT.new() as Node2D
	dud.set("source", self)
	get_parent().add_child(dud)
	dud.global_position = global_position

## 广域按共享比例传递副本（II／III减半，IV完整）；形态强化仅IV共享，副本不递归。
func _share_wide_pickup(config: PickupConfig) -> void:
	if config == null or config.has_meta(&"wide_shared") or config.pickup_type >= PickupConfig.PickupType.ALLY_SHIELD:
		return
	## 广域IV允许共享形态强化。
	var share_forms: bool = _ks_stat("wide", "pickup_share_forms") > 0.0
	if not share_forms and (config.pickup_type == PickupConfig.PickupType.SPIRAL or config.player_form_mode != PickupConfig.PlayFormMode.NORMAL or config.shot_pattern != PickupConfig.ShotPattern.NORMAL):
		return
	var radius: float = _ks_stat("wide", "pickup_share_radius")
	if radius <= 0.0:
		return
	var scale: float = _ks_stat("wide", "pickup_share_scale")
	if scale <= 0.0:
		scale = 0.5
	var shared: PickupConfig = make_shared_pickup(config, scale)
	for node: Node in get_tree().get_nodes_in_group(&"squad_member"):
		var ally: Player = node as Player
		if ally != null and ally != self and ally.get("is_downed") != true and global_position.distance_to(ally.global_position) <= radius:
			var ally_config: PickupConfig = shared
			if GameState.role_of(ally) == "kingslayer" and config.pickup_type in [PickupConfig.PickupType.RAPID, PickupConfig.PickupType.PIERCE]:
				ally_config = shared.duplicate() as PickupConfig
				ally_config.duration *= scale
			ally.apply_pickup(ally_config)

## 按scale缩放共享副本：整数收益向上取整，倍率缩放增量；开关效果仅缩放持续时间。
func make_shared_pickup(config: PickupConfig, scale: float = 0.5) -> PickupConfig:
	config = CollectibleCatalog.enhance_pickup(config)
	var shared: PickupConfig = config.duplicate() as PickupConfig
	shared.set_meta(&"wide_shared", true)
	shared.set_meta(&"wide_share_scale", scale)
	shared.move_speed_multiplier = 1.0 + (config.move_speed_multiplier - 1.0) * scale
	shared.fire_rate_multiplier = DEFAULT_FIRE_RATE_MULTIPULIER + (config.fire_rate_multiplier - DEFAULT_FIRE_RATE_MULTIPULIER) * scale
	shared.heal_amount = config.heal_amount * scale
	shared.shield_cells = config.shield_cells * scale
	shared.temp_damage_bonus = config.temp_damage_bonus * scale
	shared.shockwave_radius *= scale
	shared.slow_field_radius *= scale
	shared.shockwave_damage = config.shockwave_damage * scale
	shared.slow_field_multiplier = 1.0 + (config.slow_field_multiplier - 1.0) * scale
	if config.pierce_count > 0:
		shared.pierce_count = int(ceilf(float(config.pierce_count) * scale))

	return shared
