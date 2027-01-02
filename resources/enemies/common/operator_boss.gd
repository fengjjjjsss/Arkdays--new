## ===== 四名干员Boss：共用走位/技能时钟/发射队列，按 boss_id 选择攻击模组 =====
## 规格：docs/operator_boss_combat.md；全部数值在 OperatorBossConfig（.tres）。
##
## 时序约定（文档"共用规则"与"动画和事件调度"）：
##   技能时钟 wait→ready→windup→active→cooldown→ready；CD 只在持续结束时开始。
##   active 按半开区间 [0,duration) 用"轮次序号×间隔"调度，不累计浮点误差，结束时不补发。
##   普通攻击按"轮次起点间隔"计时；轮内逐发由有限发射队列执行，人物八帧动作只播一次。
##   眩晕期间技能时钟照常走、领域照常存在，但不移动不开火，并丢弃尚未发出的队列。
##   副技能（能天使远距离瞄准、德克萨斯小剑雨、艾雅法拉大火球、安洁莉娜俯冲）各有独立冷却，
##   冷却在眩晕期间照常推进；眩晕撤回未锁定的瞄准框、未落下的剑雨批次并中止俯冲。
extends Enemy
class_name OperatorBoss

signal defeated(boss: Node)
signal skill_started(boss: Node)
signal skill_ended(boss: Node)

const BOSS_AURAS: Script = preload("res://scene/chapter5/chapter5_boss_auras.gd")
const PROJECTILE: Script = preload("res://scene/chapter5/operator_boss_projectile.gd")
const FIELD_SCRIPT: Script = preload("res://scene/chapter5/operator_boss_field.gd")
const SLASH_FX: Script = preload("res://scene/chapter4/chapter4_slash_fx.gd")
const AIM_MARKER: Script = preload("res://scene/chapter5/operator_aim_marker.gd")
const SWORD_BURST: Script = preload("res://scene/chapter5/operator_sword_burst.gd")
const BIG_FIREBALL: Script = preload("res://scene/chapter5/operator_big_fireball.gd")
const AFFLICTIONS: Script = preload("res://scene/chapter5/operator_afflictions.gd")
const BOSS_DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd") ## 专属藏品独立掉落（C067–C070），按本Boss出场用时。
const BODY_MASK: int = 1 | 16 | 128 ## 平时的碰撞掩码：墙体、残骸与支援兵身体。
const DIVE_MASK: int = 1 | 16 ## 俯冲只被墙体与残骸挡住，穿过支援兵身体。
const DIVE_TRAIL_SECONDS: float = 0.05 ## 俯冲风痕生成间隔（纯显示）。
const SOURCE_BODY_HEIGHT: float = 117.0 ## 八帧图集内待机可见身高（352格内，约4纹素/世界像素）。
const SCAN_INTERVAL: float = 0.2 ## 索敌刷新间隔。
const ELEVATED_PENALTY: float = 48.0 ## 远程对高台目标按额外距离评分（同第四章）。
const SCHEDULE_EPSILON: float = 0.0001 ## 轮次边界容差：只吸收帧时间浮点误差。
const RANGED_POSE_SECONDS: float = 0.5 ## 远程攻击姿势最长保持，之后可接移动动作。
const HURT_HEIGHT_RATIO: float = 0.84 ## 受击体积高度 / display_height（缩腿后的可见身体）。
const KITE_SECONDS_RANGED: float = 2.0 ## 远程连续这么久打不到当前目标，且有别人可打时立即换人。
const KITE_SECONDS_MELEE: float = 3.0 ## 近战同理，按真实接敌距离判定。
const STATION_REFRESH: float = 0.6 ## 远程站位重算间隔。
const STATION_MAX_DEPTH: int = 12 ## 站位只在当前连通区12格步程内找，不跨图追人。
const CORPSE_HOLD: float = 0.8 ## 倒地动作播完后停留秒数。
const CORPSE_FADE: float = 0.6 ## 倒地身体淡出秒数，结束后释放。

var tactics: Node2D = null ## 战斗模式个人技能，剧情不改共享资源。
var data: OperatorBossConfig = null ## config 的强类型视图。
var active: bool = true ## 试炼场暂停用：false 时不行动、时钟停走。
var combat_time: float = 0.0 ## 本Boss战斗时钟（未暂停、存活期间推进）。
var facing: Vector2 = Vector2.RIGHT ## 真实朝向；八帧动作只取左右。
var skill_phase: StringName = &"wait" ## wait / ready / windup / active / cooldown
var skill_left: float = 0.0 ## wait/windup/cooldown 剩余秒数。
var skill_elapsed: float = 0.0 ## active 已持续秒数。
var skill_rounds: int = 0 ## 本次技能已到点的轮次（含因眩晕/无目标跳过的）。
var skill_casts: int = 0 ## 累计开启次数。
var shots_fired: int = 0 ## 累计真实发出的弹体数。
var record_events: bool = false ## 回归测试打开：记录技能边界与每轮发射。
var event_log: Array[Dictionary] = []
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _target_ref: WeakRef = null ## 当前目标，不持有裸引用。
var _scan_left: float = 0.0
var _attack_time: float = 0.0 ## 只推进攻击队列；光环消失后立即恢复真实速率。
var _skill_attack_elapsed: float = 0.0 ## 技能发射用攻击时钟，持续与CD仍读真实时间。
var _attack_left: float = 0.0 ## 距下一轮普通攻击起点的剩余秒数。
var _shots: Array[Dictionary] = [] ## 待发队列 {at, dir, damage, kind, origin_center}
var _pose_name: StringName = &"idle" ## 当前一次性动作（attack/skill）。
var _pose_lock: float = 0.0 ## 一次性动作剩余显示时间。
var _windmill_base: float = 0.0 ## 风车初相位（技能生效时朝向目标）。
var _state_fx: OperatorBossFx = null ## 光翼/旋风/领域显示。
var _fill_fx: OperatorBossFx = null ## 领域地面底色（整圈30%不透明，画在单位下方）。
var field: Node = null ## 剑雨或减速易伤领域判定节点（Boss子节点）。
var _swing_elapsed: float = -1.0 ## 德克萨斯挥砍进度；<0 表示未在挥砍。
var _swing_resolved: bool = false ## 每次挥砍只结算一次。
var _dash_left: float = 0.0 ## 突进剩余时间。
var _dash_cooldown: float = 0.0 ## 突进结束后开始计算。
var _dash_direction: Vector2 = Vector2.ZERO ## 起步锁定方向，不逐帧追踪。
var _unengaged_left: float = 0.0 ## 当前目标连续不可交战的秒数（防放风筝）。
var _station: Vector2 = Vector2(INF, INF) ## 远程当前站位；INF=原地或无合法站位。
var _station_left: float = 0.0 ## 距下次重算站位。
var _station_aim: Vector2 = Vector2(INF, INF) ## 计算站位时的目标位置，目标走远即重算。
var _forced_left: float = 0.0 ## 防放风筝强制换人后的锁定秒数。
var _markers: Array = [] ## 能天使瞄准方框（可能已释放，逐个校验）。
var far_volleys: int = 0 ## 累计瞄准射击轮数（测试读取）。
var _rain_left: float = 0.0 ## 德克萨斯小剑雨冷却剩余。
var _rain_volleys_left: int = 0 ## 本次小剑雨尚未施放的批数。
var _rain_next_left: float = 0.0 ## 距下一批小剑雨。
var _rain_busy_left: float = 0.0 ## 小剑雨最后一批落完前的剩余秒数；>0 时大剑雨顺延。
var rain_casts: int = 0 ## 累计小剑雨施放次数（测试读取）。
var _normal_rounds: int = 0 ## 普通攻击轮数（艾雅法拉大火球计数）。
var big_fireballs: int = 0 ## 累计大火球数（测试读取）。
var _dive_left: float = 0.0 ## 安洁莉娜俯冲冷却剩余。
var _dive_phase: StringName = &"" ## 空 / windup / dash
var _dive_clock: float = 0.0
var _dive_dir: Vector2 = Vector2.ZERO ## 起手锁定方向，不逐帧追踪。
var _dive_remaining: float = 0.0 ## 剩余可冲距离（起手时按墙体截短）。
var _dive_hits: Dictionary = {} ## 本次俯冲已命中的单位实例ID。
var _dive_trail_left: float = 0.0
var _dive_warning: Node2D = null ## 起手预警带。
var dive_casts: int = 0 ## 累计俯冲次数（测试读取）。

## 配置体型、受击体积与碰撞层；关闭接触伤害。
func _ready() -> void:
	super._ready()
	data = config as OperatorBossConfig
	if RunMode.is_battle():
		data = config.duplicate() as OperatorBossConfig
		config = data
		match data.boss_id:
			"eyjafjalla":
				data.skill_duration = 5.0
			"angelina":
				data.field_move_multiplier = 1.0 - (1.0 - data.field_move_multiplier) * 0.8
			"texas":
				if data.rain_cooldown > 0.0:
					data.rain_cooldown = 16.0
		tactics = (load("res://scene/chapter5/operator_battle_skills.gd") as Script).new() as Node2D
		add_child(tactics)
	rng.randomize()
	add_to_group(&"operator_boss")
	collision_layer = 4 | 256
	collision_mask = BODY_MASK
	touch_damage_area.monitoring = false
	animated_sprite.centered = false
	animated_sprite.offset = Vector2(-176.0, -263.0)
	animated_sprite.position = Vector2.ZERO
	animated_sprite.scale = Vector2.ONE * data.display_height / SOURCE_BODY_HEIGHT
	animated_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	## 受击体积贴合缩腿后的可见身体（图集腿段×0.8，可见身高约为原64px的0.92）。
	var lift: float = 3.0 if data.boss_id == "angelina" else 0.0
	var body_height: float = data.display_height * HURT_HEIGHT_RATIO
	configure_damage_volume(Vector2(14.0, body_height), Vector2(0.0, -body_height * 0.5 - lift))
	if data.melee_damage <= 0.0:
		set_meta(&"ranged_attacker", true) ## 远程Boss与远程敌人一样看不见隐匿目标。
	skill_phase = &"wait"
	skill_left = data.first_skill_delay
	_rain_left = data.rain_first_delay
	_dive_left = data.dive_first_delay
	_set_anim(&"idle", true)

## 地面网格与第四章Boss一致：读取房间实际瓦片碰撞。
func _physics_process(delta: float) -> void:
	if is_dead or not active:
		return
	BOSS_DROPS.begin(self)
	BOSS_DROPS.advance(self, delta)
	_advance_effect_status(delta)
	_update_external_slow(delta)
	_update_hit_blink(delta)
	combat_time += delta
	_attack_time += delta * BOSS_AURAS.attack_rate_scale(self)
	var stunned: bool = status.is_stunned()
	_update_targeting(delta)
	if not stunned:
		_scan_left -= delta
		_track_kiting(delta)
		if _scan_left <= 0.0 or not _alive(current_target()):
			var picked: Node2D = _pick_target()
			_target_ref = weakref(picked) if picked != null else null
			_scan_left = SCAN_INTERVAL
	if tactics != null:
		tactics.call("advance", delta, stunned)
	_tick_skill_clock(delta)
	_tick_secondary_clocks(delta)
	if field != null:
		field.call("step", delta, global_position, ally_units())
	velocity = Vector2.ZERO
	if stunned:
		_cancel_actions()
		if tactics != null:
			set_meta(&"battle_busy", _personal_busy())
		animated_sprite.pause()
		return
	_attack_left = maxf(0.0, _attack_left - delta * BOSS_AURAS.attack_rate_scale(self))
	_dash_cooldown = maxf(0.0, _dash_cooldown - delta)
	if tactics != null and bool(tactics.call("occupied")):
		_sync_pose(delta)
		return
	_process_shots()
	if data.rain_cooldown > 0.0:
		_step_sword_rain(delta)
	if data.melee_damage > 0.0:
		_step_melee(delta)
	else:
		_step_ranged(delta)
	_sync_pose(delta)
	if tactics != null:
		set_meta(&"battle_busy", _personal_busy())

## 新技能、大招、瞄准、小剑雨与俯冲共同占用施法窗口。
func _personal_busy() -> bool:
	_prune_markers()
	return skill_phase in [&"active", &"windup"] or _rain_busy_left > 0.0 or _dive_phase != &"" or not _markers.is_empty() or (tactics != null and (bool(tactics.call("occupied")) or _has_singularity()))

## 奇点持续期间允许普攻，但暂缓个人和集团施法。
func _has_singularity() -> bool:
	var field_node: Variant = tactics.get("gravity") if tactics != null else null
	return is_instance_valid(field_node) and not field_node.is_queued_for_deletion()

## 集团施法期间普通攻击照常，暂缓所有个人技能起手。
func _reserved() -> bool:
	return tactics != null and bool(get_meta(&"battle_formation", false))

## 空中集团调用：世界坐标落点，不消耗个人奇点冷却。
func formation_singularity(point: Vector2) -> bool:
	return _reserved() and not is_dead and data.boss_id == "angelina" and bool(tactics.call("singularity", point))

## 过载只放大实际结算伤害；无敌和拒绝伤害由基类处理。
func _apply_resolved_damage(reduced: float, source: Player = null, damage_kind: StringName = &"direct") -> void:
	if tactics != null and tactics.get("action") == &"reload":
		reduced *= 1.25
	super._apply_resolved_damage(reduced, source, damage_kind)

# ---------------------------------------------------------------------------
# 技能时钟
# ---------------------------------------------------------------------------

## 回传现行充能比例与施放状态，施放时比例代表技能剩余时间。
func ultimate_meter() -> Vector2:
	if is_dead or data == null:
		return Vector2(-1.0, 0.0)
	var charge: float = 1.0
	match skill_phase:
		&"wait":
			charge = 1.0 - skill_left / maxf(data.first_skill_delay, 0.001)
		&"cooldown":
			charge = 1.0 - skill_left / maxf(data.skill_cooldown, 0.001)
		&"active":
			return Vector2(1.0 - skill_elapsed / maxf(data.skill_duration, 0.001), 1.0)
	return Vector2(charge, 0.0)

## 推进技能状态；CD 从持续结束时开始，结束边界与CD开始在同一帧切换。
func _tick_skill_clock(delta: float) -> void:
	match skill_phase:
		&"wait", &"cooldown":
			skill_left -= delta
			if skill_left <= 0.0:
				skill_phase = &"ready"
		&"ready":
			if not _reserved() and (tactics == null or not _personal_busy()) and not status.is_stunned() and _alive(current_target()) and _rain_volleys_left <= 0 and _rain_busy_left <= 0.0 and _dive_phase == &"":
				_begin_windup()
		&"windup":
			skill_left -= delta
			if skill_left <= 0.0:
				_activate_skill()
		&"active":
			_skill_attack_elapsed += minf(delta, maxf(0.0, data.skill_duration - skill_elapsed)) * BOSS_AURAS.attack_rate_scale(self)
			skill_elapsed += delta
			_step_skill_rounds()
			if skill_elapsed >= data.skill_duration - SCHEDULE_EPSILON:
				_end_skill()

## 起手：人物播放一次技能动作；起手为0时同帧生效。
func _begin_windup() -> void:
	skill_phase = &"windup"
	skill_left = data.skill_windup
	_play_once(&"skill", 1.0 if data.boss_id != "angelina" else 0.0)
	_log("windup")
	if skill_left <= 0.0:
		_activate_skill()

## 生效：建立持续状态（光翼/旋风/领域），并立即调度第0轮。
func _activate_skill() -> void:
	skill_phase = &"active"
	skill_elapsed = 0.0
	_skill_attack_elapsed = 0.0
	skill_rounds = 0
	skill_casts += 1
	var target: Node2D = current_target()
	var aim: Vector2 = _muzzle_center().direction_to(target.global_position) if target != null else facing
	_windmill_base = aim.angle()
	match data.boss_id:
		"exusiai":
			_state_fx = OperatorBossFx.attach(self, &"wings", Vector2(0.0, -11.0), &"over")
		"eyjafjalla":
			_state_fx = OperatorBossFx.attach(self, &"whirlwind", Vector2(0.0, -12.0))
		"texas":
			field = _make_field(&"sword_rain")
			_state_fx = OperatorBossFx.attach(self, &"sword_field", Vector2.ZERO, &"over", field)
			_fill_fx = OperatorBossFx.attach(self, &"sword_fill", Vector2.ZERO, &"ground", field)
		"angelina":
			field = _make_field(&"wind_domain")
			_state_fx = OperatorBossFx.attach(self, &"wind_field", Vector2.ZERO, &"over", field)
			_fill_fx = OperatorBossFx.attach(self, &"wind_fill", Vector2.ZERO, &"ground", field)
	_log("skill_start")
	skill_started.emit(self)
	_step_skill_rounds()

## 结束：撤去状态与领域效果，同一时刻开始CD。
func _end_skill() -> void:
	_shutdown_skill_state()
	skill_phase = &"cooldown"
	skill_left = data.skill_cooldown
	if tactics != null and data.boss_id == "exusiai":
		_shots.clear()
		tactics.call("reload")
	_log("skill_end")
	skill_ended.emit(self)

## 技能状态的唯一清理入口（正常结束、死亡、离场共用）。
func _shutdown_skill_state() -> void:
	if field != null and is_instance_valid(field):
		field.call("end_field")
		field.queue_free()
	field = null
	if _state_fx != null and is_instance_valid(_state_fx):
		_state_fx.finish()
	_state_fx = null
	if _fill_fx != null and is_instance_valid(_fill_fx):
		_fill_fx.finish()
	_fill_fx = null

## 按轮次序号调度：第 i 轮在 i×间隔 到点，且必须早于持续结束（半开区间）。
func _step_skill_rounds() -> void:
	if data.skill_attack_count <= 0 and data.windmill_ways <= 0:
		return
	while true:
		var at: float = float(skill_rounds) * data.skill_attack_interval
		if at > _skill_attack_elapsed + SCHEDULE_EPSILON or (skill_elapsed >= data.skill_duration - SCHEDULE_EPSILON and at >= _skill_attack_elapsed - SCHEDULE_EPSILON):
			return
		skill_rounds += 1
		if status.is_stunned():
			_log("round_skipped")
			continue
		if data.windmill_ways > 0:
			_fire_windmill(at)
			continue
		var target: Node2D = current_target()
		if not _alive(target) or not _line_clear(_muzzle_center(), target.global_position):
			_log("round_skipped")
			continue
		_queue_round(data.skill_attack_count, data.skill_shot_gap, data.skill_fan_degrees, data.skill_spread_degrees, data.skill_projectile_damage, data.skill_projectile_kind, target)

## 艾雅法拉大风车：每轮N向等分，整体随技能时钟持续旋转；不朝目标连发。
func _fire_windmill(at: float) -> void:
	var base: float = _windmill_base + deg_to_rad(data.windmill_degrees_per_second) * at
	var origin: Vector2 = global_position + Vector2(0.0, data.muzzle_offset.y)
	if not _line_clear(global_position + Vector2(0.0, -3.0), origin):
		origin = global_position + Vector2(0.0, -3.0) ## 头顶贴墙时从脚边出弹，弹幕不被墙瓦吞掉。
	for way: int in range(data.windmill_ways):
		_emit(Vector2.from_angle(base + TAU * float(way) / float(data.windmill_ways)), data.skill_projectile_damage, data.skill_projectile_kind, origin)
	_show_release(Vector2.from_angle(base), false, origin)
	OperatorBossFx.burst(self, &"muzzle_fire", origin, Vector2.from_angle(base), 0.08)
	_log("round", data.windmill_ways)

# ---------------------------------------------------------------------------
# 远程模组（能天使 / 艾雅法拉 / 安洁莉娜）
# ---------------------------------------------------------------------------

## 技能生效与起手期间普通攻击被替换；其余按轮次起点间隔开火。
func _step_ranged(delta: float) -> void:
	var target: Node2D = current_target()
	if _dive_phase != &"":
		_step_dive(delta)
		return
	if _try_begin_dive(target):
		return
	var replaced: bool = skill_phase == &"active" or skill_phase == &"windup"
	if not replaced and _attack_left <= 0.0 and _alive(target):
		var distance: float = global_position.distance_to(target.global_position)
		if distance <= data.attack_range and _line_clear(_muzzle_center(), target.global_position):
			_fire_normal_round(target, distance)
	_move_ranged(delta, target)

## 一轮普通攻击：能天使远距离改为瞄准射击（间隔更长），艾雅法拉每第N轮改为大火球，其余照常排队发射。
func _fire_normal_round(target: Node2D, distance: float) -> void:
	if not _reserved() and data.far_mode_distance > 0.0 and distance > data.far_mode_distance:
		_attack_left = data.far_attack_interval
		_begin_far_volley(target)
		return
	_attack_left = data.attack_interval
	_normal_rounds += 1
	if not _reserved() and data.big_fireball_every > 0 and _normal_rounds % data.big_fireball_every == 0:
		_fire_big_fireball(target)
		return
	_queue_round(data.attack_count, data.attack_shot_gap, data.attack_fan_degrees, data.attack_spread_degrees, data.projectile_damage, data.projectile_kind, target)

## 远程走位：当前位置在射程带内、有视线且四周开阔就站定输出；否则走向就近的合法站位。
## 站位沿用第四章 _reachable_attack_position 的连通区广度搜索，另要求离墙一格、头顶不贴墙，
## 因此不会盲目后撤进墙角；搜索限制在12格步程内，目标跑远也不会被一路牵着走。
func _move_ranged(delta: float, target: Node2D) -> void:
	if not _alive(target):
		return
	var to_target: Vector2 = target.global_position - global_position
	facing = to_target.normalized() if to_target.length_squared() > 0.01 else facing
	_station_left -= delta
	if _spot_quality(global_position, target) >= 0.0:
		_station = Vector2(INF, INF)
		return
	if _station_left <= 0.0 or not _station.is_finite() or _station_aim.distance_to(target.global_position) > 24.0:
		_station = _find_station(target)
		_station_left = STATION_REFRESH
		_station_aim = target.global_position
	var goal: Vector2 = _station
	if not goal.is_finite():
		## 附近没有合法站位：只在打不到时靠近，打得到就原地输出，绝不盲目后撤。
		if to_target.length() > data.attack_range or not _line_clear(_muzzle_center(), target.global_position):
			goal = target.global_position
		else:
			return
	if global_position.distance_to(goal) <= 3.0:
		return
	var direction: Vector2 = _compute_move_direction(delta, goal)
	velocity = direction * _get_speed()
	move_and_slide()
	_repath_if_needed(delta, goal)

## 站位评分：<0 不合法；越小越好。要求射程带、出弹点视线、周围开阔且头顶一格不是墙。
func _spot_quality(point: Vector2, target: Node2D) -> float:
	return _score_spot(point, target, Vector2i(-1, -1))

## 同一评分；先做距离与开阔度这类纯网格判断，再做两条视线射线（最贵）。
## openness 传 (-1,-1) 时按需从网格读取；站位搜索已知格子时直接传入。
func _score_spot(point: Vector2, target: Node2D, openness: Vector2i) -> float:
	var distance: float = point.distance_to(target.global_position)
	if distance < data.preferred_min or distance > data.preferred_max:
		return -1.0
	if openness.x < 0:
		openness = _cell_openness(point)
	if openness.x < 7 or openness.y < 1:
		return -1.0
	var muzzle: Vector2 = point + Vector2(0.0, data.muzzle_offset.y)
	if not _line_clear(point + Vector2(0.0, -3.0), muzzle) or not _line_clear(muzzle, target.global_position):
		return -1.0
	return float(8 - openness.x) * 24.0 + (0.0 if openness.y >= 2 else 20.0) + absf(distance - (data.preferred_min + data.preferred_max) * 0.5) * 0.25

## (周围8格开放数, 头顶连续开放格数≤2)；没有地面网格时视为开阔。
func _cell_openness(point: Vector2) -> Vector2i:
	if not _uses_ground_routes():
		return Vector2i(8, 2)
	var grid: AStarGrid2D = _ground_routes.get("grid") as AStarGrid2D
	var ground_ref: WeakRef = _ground_routes.get("_ground") as WeakRef
	var ground: TileMapLayer = ground_ref.get_ref() as TileMapLayer if ground_ref != null else null
	if grid == null or ground == null:
		return Vector2i(8, 2)
	return _grid_openness(grid, ground.local_to_map(ground.to_local(point)))

## 站位开阔度缓存：路线网格实例ID -> {revision, cells}；动态障碍或高台被毁（revision递增）即整表作废。
static var _openness_cache: Dictionary = {}
const OPENNESS_GRIDS: int = 8 ## 同时缓存的网格数上限，换房间时旧表随之清掉。

## 指定格子的 (周围8格开放数, 头顶连续开放格数≤2)；同一网格同一 revision 内按格复用。
func _grid_openness(grid: AStarGrid2D, cell: Vector2i) -> Vector2i:
	var cells: Dictionary = _openness_cells(grid)
	if cells.has(cell):
		return cells[cell] as Vector2i
	var result: Vector2i = _measure_openness(grid, cell)
	cells[cell] = result
	return result

## 当前路线网格的开阔度表；路线对象没有 revision 时不缓存（返回一次性空表）。
func _openness_cells(grid: AStarGrid2D) -> Dictionary:
	var raw_revision: Variant = _ground_routes.get("revision") if _ground_routes != null else null
	if raw_revision == null or _ground_routes.get("grid") != grid:
		return {}
	var key: int = grid.get_instance_id()
	var entry: Dictionary = _openness_cache.get(key, {}) as Dictionary
	if entry.is_empty() or int(entry["revision"]) != int(raw_revision):
		if not _openness_cache.has(key) and _openness_cache.size() >= OPENNESS_GRIDS:
			_openness_cache.clear()
		entry = {"revision": int(raw_revision), "cells": {}}
		_openness_cache[key] = entry
	return entry["cells"] as Dictionary

## 实际读网格计算一格的开阔度。
func _measure_openness(grid: AStarGrid2D, cell: Vector2i) -> Vector2i:
	var open: int = 0
	for offset: Vector2i in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]:
		if _grid_open(grid, cell + offset):
			open += 1
	var above: int = 0
	if _grid_open(grid, cell + Vector2i(0, -1)):
		above = 2 if _grid_open(grid, cell + Vector2i(0, -2)) else 1
	return Vector2i(open, above)

func _grid_open(grid: AStarGrid2D, cell: Vector2i) -> bool:
	return grid.is_in_boundsv(cell) and not grid.is_point_solid(cell)

## 在当前连通区内按步程广度搜索合法站位，返回评分最好且最近的一格；找不到返回INF。
func _find_station(target: Node2D) -> Vector2:
	if not _uses_ground_routes():
		return Vector2(INF, INF)
	var grid: AStarGrid2D = _ground_routes.get("grid") as AStarGrid2D
	var ground_ref: WeakRef = _ground_routes.get("_ground") as WeakRef
	var ground: TileMapLayer = ground_ref.get_ref() as TileMapLayer if ground_ref != null else null
	if grid == null or ground == null:
		return Vector2(INF, INF)
	var start: Vector2i = _ground_routes.call("nearest_open", global_position) as Vector2i
	var pending: Array[Vector2i] = [start]
	var depth: Dictionary = {start: 0}
	var best: Vector2 = Vector2(INF, INF)
	var best_score: float = INF
	var index: int = 0
	while index < pending.size():
		var cell: Vector2i = pending[index]
		index += 1
		var steps: int = int(depth[cell])
		if float(steps) * 16.0 > best_score:
			break ## 更远的格子步程代价已超过当前最优，不可能更好。
		var point: Vector2 = ground.to_global(ground.map_to_local(cell))
		var quality: float = _score_spot(point, target, _grid_openness(grid, cell))
		if quality >= 0.0 and quality + float(steps) * 16.0 < best_score:
			best_score = quality + float(steps) * 16.0
			best = point
		if steps >= STATION_MAX_DEPTH:
			continue
		for offset: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = cell + offset
			if _grid_open(grid, next) and not depth.has(next):
				depth[next] = steps + 1
				pending.append(next)
	return best

## 防放风筝：当前目标连续一段时间打不到/追不上，而别人此刻就能打，立刻改打别人并锁定4秒。
func _track_kiting(delta: float) -> void:
	_forced_left = maxf(0.0, _forced_left - delta)
	var target: Node2D = current_target()
	if target == null:
		_unengaged_left = 0.0
		return
	var melee: bool = data.melee_damage > 0.0
	_unengaged_left = 0.0 if _can_engage(target, melee) else _unengaged_left + delta
	if _unengaged_left < (KITE_SECONDS_MELEE if melee else KITE_SECONDS_RANGED):
		return
	var current_distance: float = global_position.distance_to(target.global_position)
	var best: Node2D = null
	var best_distance: float = INF
	for unit: Node2D in ally_units():
		if unit == target or not _can_engage(unit, melee, true):
			continue
		var distance: float = global_position.distance_to(unit.global_position)
		if melee and distance > current_distance - 32.0:
			continue
		if distance < best_distance:
			best_distance = distance
			best = unit
	_unengaged_left = 0.0
	if best == null:
		return
	_target_ref = weakref(best)
	_forced_left = 4.0
	if best is Player:
		_combat_target = best as Player
		_target_switch_left = 4.0
	_station = Vector2(INF, INF)
	_log("kite_switch")

## 是否正在有效交战：远程=射程内且有视线；近战=在挥砍/突进或已贴近（换人候选放宽到突进距离）。
func _can_engage(unit: Node2D, melee: bool, as_candidate: bool = false) -> bool:
	if melee:
		if _elevated(unit):
			return false
		if not as_candidate and (_swing_elapsed >= 0.0 or _dash_left > 0.0):
			return true
		var reach: float = data.dash_max_range if as_candidate else data.melee_reach + 8.0
		return global_position.distance_to(unit.global_position) <= reach and _line_clear(global_position + Vector2(0, -6), unit.global_position + Vector2(0, -6))
	return global_position.distance_to(unit.global_position) <= data.attack_range and _line_clear(_muzzle_center(), unit.global_position)

# ---------------------------------------------------------------------------
# 近战模组（德克萨斯）：挥砍 + 突进；剑雨期间照常挥砍与突进
# ---------------------------------------------------------------------------

func _step_melee(delta: float) -> void:
	if _dash_left > 0.0:
		_step_dash(delta)
		return
	if _swing_elapsed >= 0.0:
		_step_swing(delta)
		return
	var target: Node2D = current_target()
	if not _alive(target):
		return
	var to_target: Vector2 = target.global_position - global_position
	var distance: float = to_target.length()
	if distance > 0.01:
		facing = to_target / distance
	var can_see: bool = _line_clear(global_position + Vector2(0, -6), target.global_position + Vector2(0, -6))
	if distance <= data.melee_reach and _attack_left <= 0.0 and can_see:
		_begin_swing()
		return
	if not _reserved() and data.dash_distance > 0.0 and _dash_cooldown <= 0.0 and distance >= data.dash_min_range and distance <= data.dash_max_range and can_see and _line_clear(global_position, target.global_position):
		_dash_direction = facing
		_dash_left = data.dash_seconds
		_log("dash")
		return
	if distance > data.melee_reach * 0.6:
		var direction: Vector2 = _compute_move_direction(delta, target.global_position)
		velocity = direction * _get_speed()
		move_and_slide()
		_repath_if_needed(delta, target.global_position)

## 突进：纯位移，按真实脚部碰撞推进，撞墙即停；不提供无敌、不造成伤害。
func _step_dash(delta: float) -> void:
	var speed: float = data.dash_distance / maxf(data.dash_seconds, 0.01)
	var step: float = minf(delta, _dash_left)
	var before: Vector2 = global_position
	velocity = _dash_direction * speed * step / maxf(delta, 0.000001)
	move_and_slide()
	_dash_left = maxf(0.0, _dash_left - delta)
	var target: Node2D = current_target()
	var blocked: bool = global_position.distance_to(before) < speed * step * 0.5
	var arrived: bool = _alive(target) and global_position.distance_to(target.global_position) <= data.melee_reach * 0.8
	if blocked or arrived or _dash_left <= 0.0:
		_dash_left = 0.0
		_dash_cooldown = data.dash_cooldown
		velocity = Vector2.ZERO
		if _alive(target) and global_position.distance_to(target.global_position) <= data.melee_reach and _attack_left <= 0.0:
			facing = global_position.direction_to(target.global_position)
			_begin_swing()

## 挥砍：锁定起手朝向，动画内实际出刀时刻结算一次。
func _begin_swing() -> void:
	_swing_elapsed = 0.0
	_swing_resolved = false
	_attack_left = data.attack_interval
	_play_once(&"attack")

func _step_swing(delta: float) -> void:
	_swing_elapsed += delta * BOSS_AURAS.attack_rate_scale(self)
	if not _swing_resolved and _swing_elapsed >= data.melee_hit_time:
		_swing_resolved = true
		_resolve_swing()
	if _swing_elapsed >= _anim_seconds(&"attack"):
		_swing_elapsed = -1.0

## 扇区 + 距离 + 墙体检查，逐单位结算一次；高台单位不受地面近战。
func _resolve_swing() -> void:
	SLASH_FX.spawn(self, facing, data.melee_reach, Color(1.0, 0.9, 0.55), 0.26)
	var half_arc: float = deg_to_rad(data.melee_arc_degrees * 0.5)
	for unit: Node2D in ally_units():
		if _elevated(unit):
			continue
		var offset: Vector2 = unit.global_position - global_position
		if offset.length() > data.melee_reach + 4.0:
			continue
		if offset.length() > 2.0 and absf(facing.angle_to(offset)) > half_arc:
			continue
		if not _line_clear(global_position + Vector2(0, -6), unit.global_position + Vector2(0, -6)):
			continue
		_hit_unit(unit, data.melee_damage, data.melee_kind)
		_log("melee_hit")

# ---------------------------------------------------------------------------
# 发射队列
# ---------------------------------------------------------------------------

## 一轮：方向在起点锁定（轮内不修正瞄准），按逐发间隔排队；人物动作只播一次。
func _queue_round(count: int, gap: float, fan_degrees: float, spread_degrees: float, damage: float, kind: StringName, target: Node2D) -> void:
	## 先确定人物左右再取最终枪口，近身反向瞄准不能再次镜像枪口。
	var offset: Vector2 = target.global_position - global_position
	if absf(offset.x) > 0.01:
		facing = offset.normalized()
	var aim: Vector2 = _muzzle_center().direction_to(target.global_position)
	if aim.is_zero_approx():
		aim = facing if not facing.is_zero_approx() else Vector2.RIGHT
	for index: int in range(count):
		var angle: float = 0.0
		if count > 1 and fan_degrees > 0.0:
			angle = -fan_degrees * 0.5 + fan_degrees * float(index) / float(count - 1)
		if spread_degrees > 0.0:
			angle += rng.randf_range(-spread_degrees, spread_degrees)
		_shots.append({"at": _attack_time + gap * float(index), "dir": aim.rotated(deg_to_rad(angle)), "damage": damage, "kind": kind})
	_log("round", count)
	if data.boss_id != "angelina":
		_play_once(&"attack", RANGED_POSE_SECONDS)
	else:
		OperatorBossFx.burst(self, &"muzzle_wind", _muzzle_center(), aim, 0.12)
	_process_shots()

## 发出所有到点的队列弹；同一帧到点的按排队顺序发出。
func _process_shots() -> void:
	while not _shots.is_empty() and float(_shots[0]["at"]) <= _attack_time + SCHEDULE_EPSILON:
		var shot: Dictionary = _shots.pop_front()
		_emit(shot["dir"] as Vector2, float(shot["damage"]), shot["kind"] as StringName, _muzzle_center())

## 真实弹体：沿用第四章实体弹的扫掠碰撞、阵营过滤与反射接口。
func _emit(direction: Vector2, damage: float, kind: StringName, origin: Vector2) -> void:
	var parent: Node = get_parent()
	if parent == null:
		return
	var bullet: RangedBullet = PROJECTILE.new() as RangedBullet
	bullet.speed = data.projectile_speed
	bullet.call("configure", data.projectile_style, data.projectile_radius, data.attack_range)
	bullet.set("shooter_ref", weakref(self))
	bullet.setup(direction, damage)
	bullet.damage_kind = kind
	parent.add_child(bullet)
	bullet.global_position = origin
	shots_fired += 1
	if data.windmill_ways <= 0 or skill_phase != &"active":
		_show_release(direction, false, origin)
	if data.projectile_style == &"sniper":
		OperatorBossFx.burst(self, &"muzzle_sniper", origin, direction, 0.06)
	elif data.projectile_style == &"fire" and data.windmill_ways <= 0:
		OperatorBossFx.burst(self, &"muzzle_fire", origin, direction, 0.08)
	if record_events:
		event_log.append({"t": combat_time, "type": "shot", "kind": kind, "phase": skill_phase, "damage": damage, "dir": direction})

## 眩晕、死亡、离场：丢弃未发队列、挥砍与突进，不留无限运行的发射。
func _cancel_actions() -> void:
	_shots.clear()
	_swing_elapsed = -1.0
	if _dash_left > 0.0:
		_dash_left = 0.0
		_dash_cooldown = data.dash_cooldown
	_cancel_markers()
	if _rain_volleys_left > 0:
		_rain_volleys_left = 0
		_rain_left = data.rain_cooldown
	_end_dive()
	velocity = Vector2.ZERO

# ---------------------------------------------------------------------------
# 目标与工具
# ---------------------------------------------------------------------------

## 我方单位：W、弑君者、碎骨与第四章支援兵（存活、未倒地）。
func ally_units() -> Array[Node2D]:
	var result: Array[Node2D] = []
	for node: Node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"chapter4_support"):
		if _alive(node):
			result.append(node as Node2D)
	return result

func current_target() -> Node2D:
	var node: Node2D = _target_ref.get_ref() as Node2D if _target_ref != null else null
	return node if _alive(node) else null

## 索敌复用Enemy的Boss威胁评分（最近2秒实际伤害+未来2秒预计输出、4秒换人CD、高台×0.6、
## 远程看不见隐匿）；防放风筝强制换人后锁定4秒。近战不选高台目标；没有队员时打支援兵。
func _pick_target() -> Node2D:
	var current: Node2D = current_target()
	if _forced_left > 0.0 and current != null:
		return current
	var picked: Node2D = _find_player()
	if picked != null and not _alive(picked):
		picked = null
	if picked != null and data.melee_damage > 0.0 and _elevated(picked):
		picked = null
	return picked if picked != null else _nearest_unit()

## 最近单位；远程对高台目标加距离惩罚，近战不选高台目标。
func _nearest_unit() -> Node2D:
	var best: Node2D = null
	var best_score: float = INF
	for unit: Node2D in ally_units():
		var elevated: bool = _elevated(unit)
		if elevated and data.melee_damage > 0.0:
			continue
		var score: float = global_position.distance_to(unit.global_position) + (ELEVATED_PENALTY if elevated else 0.0)
		if unit == current_target():
			score *= 0.85 ## 已锁目标轻微保留，避免两人等距时每次扫描来回换。
		if score < best_score:
			best_score = score
			best = unit
	return best

func _alive(node: Variant) -> bool:
	if not is_instance_valid(node) or not node is Node2D:
		return false
	var unit: Node2D = node as Node2D
	if not unit.is_inside_tree() or unit.is_queued_for_deletion():
		return false
	if unit.get("is_dead") == true or unit.get("is_downed") == true:
		return false
	return unit.get("current_hp") == null or float(unit.get("current_hp")) > 0.0

## 高台或浮空：近战与俯冲都打不到，远程照常。
func _elevated(unit: Node) -> bool:
	return unit.get("is_elevated") == true or unit.get("on_platform") == true or OPERATOR_FIELDS.airborne(unit)

## 墙体遮挡（世界层），角色不遮挡。
func _line_clear(from: Vector2, to: Vector2) -> bool:
	if not is_inside_tree():
		return false
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from, to, 1, [get_rid()])
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## 出弹点：朝右为配置偏移，朝左水平镜像。贴墙站时枪口可能伸进墙瓦，
## 那样弹体出生即撞墙；从脚边到枪口有墙就改从脚边上方出弹（脚部碰撞保证不在墙内）。
func _muzzle_center() -> Vector2:
	var offset: Vector2 = data.muzzle_offset
	if facing.x < 0.0:
		offset.x = -offset.x
	var base: Vector2 = global_position + Vector2(0.0, -3.0)
	var muzzle: Vector2 = global_position + offset
	return muzzle if _line_clear(base, muzzle) else base

## 统一伤害入口：支援兵走队伍接口，W/弑君者/碎骨走 take_damage。
func _hit_unit(unit: Node, amount: float, kind: StringName) -> void:
	amount = boss_aura_damage(amount, kind)
	if unit.has_method("take_unit_damage"):
		unit.call("take_unit_damage", amount, kind, "enemy")
	elif unit.has_method("take_damage"):
		unit.call("receive_attack", amount, kind, self) if unit.has_method("receive_attack") else unit.call("take_damage", amount, kind)

func _make_field(field_kind: StringName) -> Node:
	var node: Node = FIELD_SCRIPT.new()
	node.name = "Field_%s" % String(field_kind)
	node.set("kind", field_kind)
	node.set("radius", data.field_radius)
	node.set("duration", data.skill_duration)
	node.set("sword_rate", data.sword_rate)
	node.set("warning", data.sword_warning)
	node.set("fall", data.sword_fall)
	node.set("hit_radius", data.sword_hit_radius)
	node.set("sword_damage", data.sword_damage)
	node.set("sword_stun", data.sword_stun)
	node.set("hit_lockout", data.sword_hit_lockout)
	node.set("move_multiplier", data.field_move_multiplier)
	node.set("damage_bonus", data.field_damage_bonus)
	add_child(node)
	return node

func _log(type: String, count: int = 0) -> void:
	if record_events:
		event_log.append({"t": combat_time, "type": type, "phase": skill_phase, "count": count})

# ---------------------------------------------------------------------------
# 八帧动作
# ---------------------------------------------------------------------------

## 一次性动作（攻击/技能起手）：只播一次，hold 秒后让位给移动/待机。
func _play_once(base: StringName, hold: float = -1.0) -> void:
	_pose_name = base
	_pose_lock = _anim_seconds(base) if hold < 0.0 else minf(hold, _anim_seconds(base))
	_set_anim(base, true)

## 每帧选择动作：安洁莉娜存活期间始终飞行；突进用移动动作。
func _sync_pose(delta: float) -> void:
	_pose_lock = maxf(0.0, _pose_lock - delta * (BOSS_AURAS.attack_rate_scale(self) if _pose_name == &"attack" else 1.0))
	var base: StringName = &"idle"
	if data.boss_id == "angelina" or _dash_left > 0.0:
		base = &"move"
	elif data.boss_id == "eyjafjalla" and (skill_phase == &"windup" or skill_phase == &"active"):
		base = &"skill" ## 火焰旋风期间循环播放技能动作（移动中也保持施法姿态）。
	elif _swing_elapsed >= 0.0:
		base = &"attack"
	elif _pose_lock > 0.0:
		base = _pose_name
	elif velocity.length() > 1.0:
		base = &"move"
	animated_sprite.speed_scale = 2.0 if _dash_left > 0.0 else (BOSS_AURAS.attack_rate_scale(self) if base == &"attack" else 1.0)
	_set_anim(base, false)

## 切换左右时保留当前帧（飞行/行走周期不重置），换动作时从首帧开始。
func _set_anim(base: StringName, restart: bool) -> void:
	var anim_name: StringName = StringName("%s_%s" % [String(base), "left" if facing.x < 0.0 else "right"])
	if animated_sprite.sprite_frames == null or not animated_sprite.sprite_frames.has_animation(anim_name):
		return
	if animated_sprite.animation == anim_name and not restart:
		if not animated_sprite.is_playing():
			animated_sprite.play()
		return
	var same_action: bool = String(animated_sprite.animation).begins_with(String(base) + "_")
	var frame_index: int = animated_sprite.frame
	var progress: float = animated_sprite.frame_progress
	if restart:
		animated_sprite.stop()
	animated_sprite.play(anim_name)
	if same_action and not restart:
		animated_sprite.set_frame_and_progress(frame_index, progress)

func _anim_seconds(base: StringName) -> float:
	var anim_name: StringName = StringName("%s_right" % String(base))
	if animated_sprite.sprite_frames == null or not animated_sprite.sprite_frames.has_animation(anim_name):
		return 0.0
	return float(animated_sprite.sprite_frames.get_frame_count(anim_name)) / maxf(animated_sprite.sprite_frames.get_animation_speed(anim_name), 0.01)

# ---------------------------------------------------------------------------
# 死亡与离场
# ---------------------------------------------------------------------------

## 先撤去技能状态与队列，再走Enemy死亡（藏品、击杀事件、兜底释放）。
func _die() -> void:
	if is_dead:
		return
	if tactics != null:
		tactics.call("shutdown")
	BOSS_DROPS.settle(self, data.boss_id)
	_cancel_actions()
	_shutdown_skill_state()
	collision_layer = 0
	collision_mask = 0
	super._die()
	defeated.emit(self)

## 倒地：在房间留下一份只播一次的倒地身体，停末帧短暂停留后淡出释放；演员本体照常释放。
func _play_death_animation() -> void:
	var parent: Node = get_parent()
	var anim_name: StringName = StringName("down_%s" % ("left" if facing.x < 0.0 else "right"))
	if parent == null or animated_sprite.sprite_frames == null or not animated_sprite.sprite_frames.has_animation(anim_name):
		queue_free()
		return
	var body: AnimatedSprite2D = AnimatedSprite2D.new()
	body.name = "%s_%s" % [data.boss_id, anim_name]
	body.sprite_frames = animated_sprite.sprite_frames
	body.centered = false
	body.offset = animated_sprite.offset
	body.scale = animated_sprite.scale
	body.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	body.add_to_group(&"operator_boss_corpse")
	parent.add_child(body)
	body.global_position = global_position
	body.play(anim_name)
	animated_sprite.hide()
	var frames: int = body.sprite_frames.get_frame_count(anim_name)
	var seconds: float = float(frames) / maxf(body.sprite_frames.get_animation_speed(anim_name), 0.01) if not body.sprite_frames.get_animation_loop(anim_name) else 0.0
	var fade: Tween = body.create_tween()
	fade.tween_interval(seconds + CORPSE_HOLD)
	fade.tween_property(body, "modulate:a", 0.0, CORPSE_FADE)
	fade.tween_callback(body.queue_free)

## 换房/重置直接释放时也撤去领域与特效。
func _exit_tree() -> void:
	_shots.clear()
	_cancel_markers()
	_shutdown_skill_state()

# ---------------------------------------------------------------------------
# 副技能
# ---------------------------------------------------------------------------

## 副技能冷却：与主技能时钟一样在眩晕期间照常推进；施放过程中不计。
func _tick_secondary_clocks(delta: float) -> void:
	_rain_busy_left = maxf(0.0, _rain_busy_left - delta)
	if _rain_volleys_left <= 0:
		_rain_left = maxf(0.0, _rain_left - delta)
	if _dive_phase == &"":
		_dive_left = maxf(0.0, _dive_left - delta)

## 能天使远距离模式：目标周围出现四个瞄准方框，一秒内抖动收拢并锁定，随后长弹从天而降。
func _begin_far_volley(target: Node2D) -> void:
	var parent: Node = get_parent()
	if parent == null:
		return
	var offset: Vector2 = target.global_position - global_position
	if absf(offset.x) > 0.01:
		facing = offset.normalized()
	_prune_markers()
	var count: int = maxi(1, data.attack_count)
	var base: float = rng.randf() * TAU
	for index: int in range(count):
		var angle: float = base + TAU * float(index) / float(count) + rng.randf_range(-0.3, 0.3)
		var marker: Node2D = AIM_MARKER.new() as Node2D
		marker.set("target_ref", weakref(target))
		marker.set("source_ref", weakref(self))
		marker.set("start_offset", Vector2.from_angle(angle) * data.far_marker_spread * rng.randf_range(0.6, 1.0))
		marker.set("final_offset", Vector2.from_angle(angle + rng.randf_range(-0.5, 0.5)) * rng.randf_range(minf(1.5, data.far_final_spread), data.far_final_spread))
		marker.set("lock_seconds", data.far_lock_seconds)
		marker.set("fall_seconds", data.far_fall_seconds)
		marker.set("hit_radius", data.far_hit_radius)
		marker.set("damage", data.projectile_damage)
		marker.set("damage_kind", data.projectile_kind)
		parent.add_child(marker)
		_markers.append(marker)
	far_volleys += 1
	_log("far_round", count)
	_play_once(&"attack", RANGED_POSE_SECONDS)
	OperatorBossFx.burst(self, &"muzzle_sniper", _muzzle_center(), Vector2.UP, 0.06)

## 撤回仍在锁定阶段的瞄准方框；已冻结落点的长弹照常落下。
func _cancel_markers() -> void:
	for raw: Variant in _markers:
		if is_instance_valid(raw):
			(raw as Node).call("cancel")
	_markers.clear()

## 去掉已释放的方框引用，列表不随战斗时长增长。
func _prune_markers() -> void:
	var kept: Array = []
	for raw: Variant in _markers:
		if is_instance_valid(raw) and not (raw as Node).is_queued_for_deletion():
			kept.append(raw)
	_markers = kept

## 德克萨斯小剑雨：冷却好且大剑雨未起手/生效时，对射程内队员脚下分两批定向落剑。
func _step_sword_rain(delta: float) -> void:
	if _rain_volleys_left > 0:
		_rain_next_left -= delta
		if _rain_next_left <= 0.0:
			_cast_rain_volley()
		return
	if _reserved() or _rain_left > 0.0 or skill_phase == &"windup" or skill_phase == &"active":
		return
	if _rain_targets().is_empty():
		return
	_rain_volleys_left = maxi(1, data.rain_volleys)
	if tactics != null:
		tactics.call("new_rain")
	rain_casts += 1
	_log("rain_start")
	_cast_rain_volley()

## 小剑雨目标：射程内存活的玩家小队成员，按距离由近到远，最多三人。
func _rain_targets() -> Array[Node2D]:
	var result: Array[Node2D] = []
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		if _alive(node) and global_position.distance_to((node as Node2D).global_position) <= data.rain_range:
			result.append(node as Node2D)
	var center: Vector2 = global_position
	result.sort_custom(func(a: Node2D, b: Node2D) -> bool: return center.distance_squared_to(a.global_position) < center.distance_squared_to(b.global_position))
	if result.size() > data.rain_max_targets:
		result.resize(data.rain_max_targets)
	return result

## 一批小剑雨：每名目标脚下锁定一片；最后一批之后开始冷却。
func _cast_rain_volley() -> void:
	var parent: Node = get_parent()
	var targets: Array[Node2D] = _rain_targets()
	for unit: Node2D in targets:
		if parent == null:
			break
		var burst: Node2D = SWORD_BURST.new() as Node2D
		burst.set("radius", data.rain_radius)
		burst.set("sword_count", data.rain_swords)
		burst.set("warning", data.sword_warning)
		burst.set("fall", data.sword_fall)
		burst.set("hit_radius", data.sword_hit_radius)
		burst.set("sword_damage", data.sword_damage)
		burst.set("sword_stun", data.sword_stun)
		burst.set("hit_lockout", data.sword_hit_lockout)
		burst.set("source_ref", weakref(self))
		burst.position = (parent as Node2D).to_local(unit.global_position) if parent is Node2D else unit.global_position
		parent.add_child(burst)
	_rain_volleys_left -= 1
	_rain_next_left = data.rain_volley_gap
	var landing: float = data.sword_warning + data.sword_fall + SWORD_BURST.SWORD_GAP * float(maxi(0, data.rain_swords - 1))
	_rain_busy_left = maxf(_rain_busy_left, landing + data.rain_volley_gap * float(_rain_volleys_left))
	if _rain_volleys_left <= 0:
		_rain_left = data.rain_cooldown
	_log("rain_volley", targets.size())

## 艾雅法拉第N次普通攻击：替换为一枚朝目标慢速飞行的大火球。
func _fire_big_fireball(target: Node2D) -> void:
	var parent: Node = get_parent()
	if parent == null:
		return
	var offset: Vector2 = target.global_position - global_position
	if absf(offset.x) > 0.01:
		facing = offset.normalized()
	var origin: Vector2 = _muzzle_center()
	var aim: Vector2 = origin.direction_to(target.global_position)
	if aim.is_zero_approx():
		aim = facing if not facing.is_zero_approx() else Vector2.RIGHT
	var ball: Node2D = BIG_FIREBALL.new() as Node2D
	ball.set("direction", aim)
	ball.set("speed", data.big_fireball_speed)
	ball.set("max_distance", data.attack_range)
	ball.set("radius", data.big_fireball_radius)
	ball.set("fuse_radius", data.big_fireball_fuse)
	ball.set("blast_radius", data.big_fireball_blast)
	ball.set("damage", data.big_fireball_damage)
	ball.set("damage_kind", data.projectile_kind)
	ball.set("burn_seconds", data.burn_seconds)
	ball.set("burn_damage", data.burn_damage)
	ball.set("resist_amount", data.resist_down)
	ball.set("resist_seconds", data.resist_down_seconds)
	ball.set("source_ref", weakref(self))
	ball.set("room_ref", weakref(parent))
	ball.position = (parent as Node2D).to_local(origin) if parent is Node2D else origin
	ball.z_index = 4
	parent.add_child(ball)
	_show_release(aim, false, origin)
	big_fireballs += 1
	_log("big_fireball")
	_play_once(&"attack", RANGED_POSE_SECONDS)
	OperatorBossFx.burst(self, &"muzzle_fire", origin, aim, 0.12)

## 安洁莉娜俯冲：只沿上下左右；领域起手/生效期间与普攻冷却未好时不用。目标须落在该方向
## 俯冲带内（距离不超过俯冲长度、横向不超过半宽）且脚下连线无墙，起手锁定方向并显示预警带。
func _try_begin_dive(target: Node2D) -> bool:
	if _reserved() or data.dive_cooldown <= 0.0 or _has_singularity() or _dive_left > 0.0 or not _alive(target) or _elevated(target):
		return false
	if skill_phase == &"windup" or skill_phase == &"active" or _attack_left > 0.0:
		return false ## 俯冲占用一次普通攻击的出手时机，结束后重新计普攻间隔。
	var offset: Vector2 = target.global_position - global_position
	var direction: Vector2 = _cardinal(offset)
	var along: float = offset.dot(direction)
	if along < 1.0 or along > data.dive_length or absf(offset.dot(direction.orthogonal())) > data.dive_width * 0.5:
		return false
	if not _line_clear(global_position + Vector2(0.0, -3.0), target.global_position + Vector2(0.0, -3.0)):
		return false
	_dive_dir = direction
	if absf(_dive_dir.x) > 0.01:
		facing = _dive_dir
	_dive_phase = &"windup"
	_dive_clock = 0.0
	_dive_trail_left = 0.0
	_dive_hits.clear()
	_dive_remaining = _clear_distance(global_position, _dive_dir, data.dive_length)
	var warning: DiveWarning = DiveWarning.new()
	warning.direction = _dive_dir
	warning.length = _dive_remaining
	warning.width = data.dive_width
	warning.show_behind_parent = true
	add_child(warning)
	_dive_warning = warning
	dive_casts += 1
	_log("dive")
	return true

## 俯冲推进：起手预警结束后按真实碰撞高速位移，逐帧扫掠路径上的我方单位；撞墙或冲满即停。
func _step_dive(delta: float) -> void:
	_dive_clock += delta
	if _dive_phase == &"windup":
		if _dive_clock < data.dive_windup:
			return
		_dive_phase = &"dash"
		_show_release(_dive_dir, true)
		_free_dive_warning()
		collision_mask = DIVE_MASK
	var previous: Vector2 = global_position
	var step: float = minf(_dive_remaining, _get_speed() * data.dive_speed_scale * delta)
	if step <= 0.0:
		_end_dive()
		return
	velocity = _dive_dir * step / maxf(delta, 0.000001)
	move_and_slide()
	var traveled: float = previous.distance_to(global_position)
	_dive_remaining = maxf(0.0, _dive_remaining - traveled)
	_sweep_dive(previous, global_position)
	_dive_trail_left -= delta
	if traveled > 0.1 and _dive_trail_left <= 0.0:
		_dive_trail_left = DIVE_TRAIL_SECONDS
		OperatorBossFx.burst(self, &"muzzle_wind", global_position + Vector2(0.0, -10.0), _dive_dir, 0.2)
	if _dive_remaining <= 0.0 or traveled < step * 0.8:
		_end_dive()

## 扫掠本帧位移线段：宽度内、未被墙隔开的地面我方单位各命中一次，未受保护者浮空。
func _sweep_dive(start: Vector2, finish: Vector2) -> void:
	var travel: Vector2 = finish - start
	for unit: Node2D in ally_units():
		var key: int = unit.get_instance_id()
		if _dive_hits.has(key) or _elevated(unit):
			continue
		if travel.length() > 0.001 and (unit.global_position - start).dot(travel.normalized()) < 0.0:
			continue
		var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(unit.global_position, start, finish)
		if unit.global_position.distance_to(nearest) > data.dive_width * 0.5:
			continue
		if not _line_clear(nearest + Vector2(0.0, -3.0), unit.global_position + Vector2(0.0, -3.0)):
			continue
		_dive_hits[key] = true
		var shielded: bool = AFFLICTIONS.shielded(unit)
		_hit_unit(unit, data.dive_damage, data.dive_kind)
		if not shielded:
			AFFLICTIONS.apply_airborne(unit, data.dive_airborne, get_parent())
		_log("dive_hit")

## 俯冲结束（冲满、撞墙、眩晕或死亡）：恢复碰撞掩码，撤去预警并开始冷却。
func _end_dive() -> void:
	if _dive_phase == &"":
		return
	_dive_phase = &""
	_dive_left = data.dive_cooldown
	_dive_remaining = 0.0
	_attack_left = maxf(_attack_left, data.attack_interval)
	collision_mask = BODY_MASK
	velocity = Vector2.ZERO
	_free_dive_warning()

## 释放起手预警带。
func _free_dive_warning() -> void:
	if _dive_warning != null and is_instance_valid(_dive_warning):
		_dive_warning.queue_free()
	_dive_warning = null

## 俯冲方向吸附到上下左右（同黑蓑突刺）。
func _cardinal(offset: Vector2) -> Vector2:
	if absf(offset.x) >= absf(offset.y):
		return Vector2.RIGHT if offset.x >= 0.0 else Vector2.LEFT
	return Vector2.DOWN if offset.y >= 0.0 else Vector2.UP

## 墙体射线截短俯冲距离（同黑蓑突刺），留出身体半径。
func _clear_distance(origin: Vector2, direction: Vector2, length: float) -> float:
	if length <= 0.001 or not is_inside_tree():
		return 0.0
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(origin, origin + direction * length, DIVE_MASK)
	query.hit_from_inside = true
	query.exclude = [get_rid()]
	var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
	return maxf(0.0, origin.distance_to(hit["position"]) - 6.0) if not hit.is_empty() else length

## 俯冲预警带：起手期间在地面画出锁定方向上真实的判定宽度与长度（同黑蓑突刺预警）。
class DiveWarning extends Node2D:
	var direction: Vector2 = Vector2.RIGHT ## 锁定方向。
	var length: float = 0.0 ## 截墙后的俯冲长度。
	var width: float = 64.0 ## 判定宽度。

	## 半透明红色矩形，从Boss脚下沿方向展开。
	func _draw() -> void:
		var side: Vector2 = direction.orthogonal() * width * 0.5
		draw_colored_polygon(PackedVector2Array([-side, side, direction * length + side, direction * length - side]), Color(0.9, 0.2, 0.25, 0.25))
