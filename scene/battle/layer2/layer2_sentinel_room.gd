## ===== 不灭旗帜：战斗模式第二层的平行Boss房（与百夫长共用2-8地图） =====
## 四名持旗者轮流护旗：三名萨卡兹哨兵与最后的哨兵。旗子插在地图中央，从开场立到房间结束。
## 持旗者每5秒强化在场的敌方萨卡兹单位并治疗，单位最多叠8层。
## 前三名阵亡后交接；最后的哨兵与原第5、6波的编队同场。
## 最后的哨兵倒下后战旗每2.5秒仅强化；战旗状态由到场扶旗的萨卡兹维持。
extends "res://scene/floor2/floor2_room.gd"

## ===== 常量 =====

const SENTINEL_KEY: String = "enemy_sarkaz_sentinel" ## 前三名萨卡兹哨兵（EnemyPaths 键）。
const LAST_SENTINEL_KEY: String = "enemy_sarkaz_last_sentinel" ## 最后的哨兵（EnemyPaths 键）。
const BANNER: Script = preload("res://scene/effects/sentinel_banner.gd") ## 中央战旗表现。
const BANNER_FRAMES: SpriteFrames = preload("res://resources/animation/sarkaz/sarkaz_sentinel_banner_frames.tres") ## 中央战旗飘动图集。
const BANNER_FADE_SECONDS: float = 0.6 ## 持旗者浮现接旗时中央旗淡出的时长。
const BOSS_DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd") ## Boss专属藏品掉落与计时。
const BOSS_ID: String = "sarkaz_sentinel" ## 专属藏品、永久解锁与掉落计时共用的Boss身份。
const STANDARD_KEY: StringName = &"sentinel_standard" ## 敌人速度效果表里的强化键。
const STACK_META: StringName = &"sentinel_standard_stacks" ## 按获得顺序保存各层的攻速与移速加成。
const LIVING_MAX_STACKS: int = 8 ## 持旗者站立时的叠层上限。
const KNEEL_MAX_STACKS: int = 6 ## 最后的哨兵倒下后的叠层上限。
const SENTINEL_COUNT: int = 4 ## 持旗者总数（含最后的哨兵）。
const FINAL_WAVE: int = 4 ## 原第5、6波合并后的终局波下标。
const HANDOVER_SECONDS: float = 5.0 ## 阵亡到下一名浮现的交接时间，期间不强化。
const PULSE_SECONDS: float = 5.0 ## 持旗者存活时的强化间隔。
const HEAL_WARNING_SECONDS: float = 1.0 ## 治疗前显示预警，期间受到眩晕会打断本次治疗。
const HEAL_WARNING_COLOR: Color = Color(0.47, 1.0, 0.65) ## 治疗预警的颜色。
const KNEEL_PULSE_SECONDS: float = 2.5 ## 最后的哨兵跪地后的强化间隔。
const FLAG_STATE_SECONDS: float = 15.0 ## 无人扶旗时从全盛衰减到零所需的时间。
const FLAG_HOLD_RADIUS: float = 24.0 ## 能行动的地面萨卡兹进入此范围才算扶旗。
const KNEEL_BODY_TOP: float = 47.0 ## 跪地图从此高度起保留角色和手。
const FLAG_STATE_COLOR: Color = Color(0.37, 0.89, 0.78) ## 旗旁的状态条与扶旗范围颜色。
const SENTINEL_BONUS: float = 0.10 ## 萨卡兹哨兵每层攻速、移速加成。
const SENTINEL_HEAL: float = 0.10 ## 萨卡兹哨兵每次回复最大生命的比例。
const LAST_BONUS: float = 0.15 ## 最后的哨兵（含跪地后）每层加成。
const LAST_HEAL: float = 0.15 ## 最后的哨兵站立时每次回复比例。
const PULSE_FX_RADIUS: float = 120.0 ## 强化冲击波的画面半径（强化本身覆盖全场）。
const SARKAZ_DIR: String = "res://resources/enemies/sarkaz/" ## 萨卡兹阵营敌人场景目录（EnemyPaths 按前缀归档）。

## ===== 场景参数与运行状态 =====

@export var standard_position: Vector2 = Vector2(340, 296) ## 旗杆插地点（地图中央，房间坐标）。
@export var sentinel_offset: Vector2 = Vector2(-10.3, 0) ## 持旗者相对旗杆的站位：手中旗杆与插地旗杆重合（随0.8倍图集缩放）。
var fallen_count: int = 0 ## 已阵亡的持旗者数（0—4）。
var pulse_count: int = 0 ## 已释放的强化次数（测试与诊断统计）。
var sentinel: Enemy = null ## 当前持旗者；交接与跪地期间为空。
var kneeling: bool = false ## 最后的哨兵已插旗跪地，旗帜继续强化。
var boss_elapsed: float = 0.0 ## 第一名哨兵出现到最后的哨兵阵亡的战斗用时（专属掉落按它结算）。
var _started: bool = false ## 第一名哨兵已随第一波出现。
var _finished: bool = false ## 房间清场后旗帜停止强化。
var _watch: Array[Enemy] = [] ## 交接时临时调往旗旁的两名士兵。
var _orders: Array[Enemy] = []
var _ordered: bool = false
var _command_left: float = 0.0
var _command_mark: Node2D = null
var _handover_left: float = -1.0 ## 交接剩余秒数；小于0表示没有交接。
var _pulse_left: float = 0.0 ## 距下一次强化的秒数。
var _heal_interrupted: bool = false ## 本次读条是否被眩晕打断。
var _flag_state: float = FLAG_STATE_SECONDS ## 跪地后战旗剩余状态，用于缩放全场速度强化。
var _flag_keeper: Enemy = null ## 当前奉命去扶旗的萨卡兹。
var _banner_fade: Tween = null ## 仅保留最新的旗面显隐动画。
var _banner: Node2D = null ## 中央战旗。
var _hud: BossHud = null ## 当前持旗者的顶部血条。
var _hud_hp: float = -1.0 ## 血条上次刷新的生命，变化时才刷新。

## ===== 生命周期 =====

## Boss生命不吃房间倍率；波次门槛在刷怪器就绪前接上。
func _enter_tree() -> void:
	boss_hp_multiplier = 1.0
	var spawner: WaveSpawner = get_node_or_null("WaveSpawner") as WaveSpawner
	if spawner != null:
		_merge_final_waves(spawner)
		spawner.wave_gate = _wave_gate
		spawner.deferred_final_clear = true
		spawner.wave_started.connect(_on_wave_started)
		spawner.scheduled_waves_cleared.connect(_try_finish)
		spawner.all_waves_cleared.connect(_on_room_cleared)
	super._enter_tree()

## 立起中央战旗并建立血条，持旗者等第一波真正开始再出现。
func _ready() -> void:
	_banner = BANNER.new() as Node2D
	_banner.name = "SentinelBanner"
	_banner.set("frames", BANNER_FRAMES)
	_banner.position = standard_position
	add_child(_banner)
	_hud = BossHud.new()
	add_child(_hud)
	_hud.setup(null, "SentinelHUD")
	_hud.visible = false
	super._ready()

## 刷怪器冻结（对白、关卡标题）时一并停表；交接、强化与Boss计时都按战斗时间推进。
func _physics_process(delta: float) -> void:
	if _finished:
		return
	var spawner: WaveSpawner = get_node_or_null("WaveSpawner") as WaveSpawner
	if spawner == null or not spawner.can_process():
		return
	if not _started:
		if spawner.get_current_wave_index() >= 0 and int(spawner.get("_state")) != WaveSpawner.State.DELAYING:
			_started = true
			_spawn_sentinel(0)
		return
	var squad: Node = get_node_or_null("MainlineSquad")
	if squad != null and (bool(squad.get("cinematic")) or bool(squad.get("failed"))):
		return
	if fallen_count < SENTINEL_COUNT:
		boss_elapsed += delta
	if _handover_left >= 0.0:
		_assign_watch()
		_handover_left -= delta
		if _handover_left <= 0.0:
			_handover_left = -1.0
			_release_watch()
			if fallen_count < SENTINEL_COUNT - 1:
				_spawn_sentinel(fallen_count)
			elif spawner.get_current_wave_index() >= FINAL_WAVE and not is_instance_valid(sentinel):
				_spawn_sentinel(fallen_count)
	elif kneeling:
		_update_kneeling_flag(delta)
	elif is_instance_valid(sentinel) and not sentinel.is_dead:
		_update_living_pulse(delta)
		_advance_orders(delta)
	_refresh_hud()

## 站立时仍每5秒强化；最后1秒内被眩晕就取消这一轮回血。
func _update_living_pulse(delta: float) -> void:
	_pulse_left -= delta
	if _pulse_left > HEAL_WARNING_SECONDS:
		return
	if sentinel.is_stunned():
		_heal_interrupted = true
	queue_redraw()
	if _pulse_left <= 0.0:
		pulse()
		_pulse_left += PULSE_SECONDS
		_heal_interrupted = false

## ===== 波次门槛 =====

## 保留两波原始编队，把后一批的两个门安排在终局开战至少6秒后。
func _merge_final_waves(spawner: WaveSpawner) -> void:
	var level: LevelConfig = spawner.level_config.duplicate() as LevelConfig
	level.waves = level.waves.duplicate()
	var final_wave: WaveConfig = level.waves[FINAL_WAVE].duplicate() as WaveConfig
	final_wave.spawn_groups = final_wave.spawn_groups.duplicate()
	for group: SpawnGroup in level.waves[FINAL_WAVE + 1].spawn_groups:
		var delayed: SpawnGroup = group.duplicate() as SpawnGroup
		delayed.start_delay += 6.0
		final_wave.spawn_groups.append(delayed)
	final_wave.wave_name = level.waves[FINAL_WAVE + 1].wave_name
	level.waves[FINAL_WAVE] = final_wave
	level.waves.remove_at(FINAL_WAVE + 1)
	spawner.level_config = level

## 第3、4波分别等前两名哨兵倒下，终局还要等第三名的交接完成。
func _wave_gate(wave_index: int) -> bool:
	if wave_index == FINAL_WAVE:
		return fallen_count >= SENTINEL_COUNT - 1 and _handover_left < 0.0
	return wave_index < 2 or wave_index > FINAL_WAVE or fallen_count >= wave_index - 1

## 终局编队开始调度时，最后的哨兵接旗。
func _on_wave_started(wave_index: int) -> void:
	if wave_index == FINAL_WAVE and fallen_count == SENTINEL_COUNT - 1 and not is_instance_valid(sentinel):
		_spawn_sentinel(fallen_count)

## 普通波次和最后的哨兵都结束才打开出口。
func _try_finish() -> void:
	if fallen_count == SENTINEL_COUNT:
		var spawner: WaveSpawner = get_node("WaveSpawner") as WaveSpawner
		spawner.complete_deferred_clear()

## ===== 持旗者 =====

## 第 index 名持旗者在旗旁浮现，重新开始强化计时。
func _spawn_sentinel(index: int) -> void:
	var last: bool = index >= SENTINEL_COUNT - 1
	var packed: PackedScene = load(EnemyPaths.scene_path(LAST_SENTINEL_KEY if last else SENTINEL_KEY)) as PackedScene
	if packed == null:
		push_error("_spawn_sentinel: 持旗者场景缺失 %s" % (LAST_SENTINEL_KEY if last else SENTINEL_KEY))
		return
	var unit: Enemy = packed.instantiate() as Enemy
	unit.name = "Sentinel%d" % (index + 1)
	unit.position = standard_position + sentinel_offset
	add_child(unit)
	unit.connect("fallen", _on_sentinel_fallen)
	sentinel = unit
	_fade_banner(0.0)
	_pulse_left = PULSE_SECONDS
	_heal_interrupted = false
	_bind_hud(unit)

## 持旗者阵亡：前三名开始交接，最后的哨兵插旗跪地并结算专属藏品。
func _on_sentinel_fallen(unit: Enemy) -> void:
	_finish_order(true)
	fallen_count += 1
	if unit == sentinel:
		sentinel = null
	_bind_hud(null)
	queue_redraw()
	if fallen_count < SENTINEL_COUNT:
		_handover_left = HANDOVER_SECONDS
		_assign_watch()
		unit.tree_exiting.connect(_fade_banner.bind(1.0))
		return
	kneeling = true
	_pulse_left = KNEEL_PULSE_SECONDS
	_trim_kneeling_stacks()
	_place_kneeling(unit)
	unit.set_meta(BOSS_DROPS.STARTED, true)
	unit.set_meta(BOSS_DROPS.ELAPSED, boss_elapsed)
	BOSS_DROPS.settle(unit, BOSS_ID)
	_try_finish()

## 最后的哨兵倒下后留下跪地持旗的身影：有 kneel 动作就播放，否则定格死亡动作最后一帧。
func _place_kneeling(unit: Enemy) -> void:
	var source: AnimatedSprite2D = unit.animated_sprite
	if source == null or source.sprite_frames == null:
		return
	var figure: AnimatedSprite2D = AnimatedSprite2D.new()
	figure.name = "LastSentinelKneel"
	figure.sprite_frames = source.sprite_frames
	figure.position = unit.position + source.position
	figure.scale = source.scale
	figure.offset = source.offset
	figure.flip_h = source.flip_h
	figure.texture_filter = source.texture_filter
	figure.visible = false
	add_child(figure)
	if source.sprite_frames.has_animation(&"kneel"):
		## 角色保留跪姿；只显示跪地图下半部，旗面由独立战旗循环播放。
		_set_kneel_texture(figure, source)
	else:
		var death: StringName = unit.config.death_animation_name if unit.config != null else &"death"
		if source.sprite_frames.has_animation(death):
			figure.animation = death
			figure.frame = maxi(0, source.sprite_frames.get_frame_count(death) - 1)
	unit.tree_exiting.connect(_show_kneeling.bind(figure))

## 跪地图里裁去静止旗面，保留哨兵、手和旗杆下段。
func _set_kneel_texture(figure: AnimatedSprite2D, source: AnimatedSprite2D) -> void:
	var frame: AtlasTexture = source.sprite_frames.get_frame_texture(&"kneel", 0) as AtlasTexture
	if frame == null:
		figure.animation = &"kneel"
		return
	var crop: AtlasTexture = AtlasTexture.new()
	crop.atlas = frame.atlas
	crop.region = Rect2(frame.region.position + Vector2(0, KNEEL_BODY_TOP), Vector2(frame.region.size.x, frame.region.size.y - KNEEL_BODY_TOP))
	crop.margin = Rect2(0, KNEEL_BODY_TOP, 0, KNEEL_BODY_TOP)
	var frames: SpriteFrames = SpriteFrames.new()
	frames.add_animation(&"kneel")
	frames.add_frame(&"kneel", crop)
	figure.sprite_frames = frames
	figure.animation = &"kneel"

## 死亡动画结束后同步显示跪姿和持续飘扬的战旗。
func _show_kneeling(figure: AnimatedSprite2D) -> void:
	figure.show()
	_fade_banner(1.0)
	queue_redraw()

## 中央旗淡入或淡出：持旗者接旗时隐去，倒下的持旗者被释放后旗子重新立在原地。
func _fade_banner(alpha: float) -> void:
	if _banner == null or not is_instance_valid(_banner) or not _banner.is_inside_tree():
		return
	if _banner_fade != null:
		_banner_fade.kill()
	_banner_fade = _banner.create_tween()
	_banner_fade.tween_property(_banner, "modulate:a", alpha, BANNER_FADE_SECONDS)

## ===== 强化 =====

## 最近一名可行动的地面萨卡兹负责扶旗；当前扶旗者有效时保留分工。
func _choose_flag_keeper(targets: Array[Enemy]) -> void:
	if _can_hold_flag(_flag_keeper):
		return
	_set_flag_keeper(null)
	var nearest: float = INF
	var keeper: Enemy = null
	for enemy: Enemy in targets:
		if not _can_hold_flag(enemy):
			continue
		var distance: float = enemy.global_position.distance_squared_to(_banner.global_position)
		if distance < nearest:
			nearest = distance
			keeper = enemy
	_set_flag_keeper(keeper)

## 更换扶旗者时撤销旧命令，恢复该单位原本的移动行为。
func _set_flag_keeper(keeper: Enemy) -> void:
	if is_instance_valid(_flag_keeper):
		_flag_keeper.set("sentinel_flag", null)
	_flag_keeper = keeper
	if is_instance_valid(keeper):
		keeper.set("sentinel_flag_radius", FLAG_HOLD_RADIUS)
		keeper.set("sentinel_flag", _banner)

## 只有地面上能行动的敌方萨卡兹能扶旗。
func _can_hold_flag(enemy: Enemy) -> bool:
	return is_sarkaz_target(enemy) and enemy.get_meta(&"chapter3_unit", false) and not enemy.is_air and not enemy.on_platform and not enemy.get_meta(&"on_platform", false) and not enemy.is_stunned()

## 无人扶旗时15秒线性衰减，扶旗时等速恢复；已有强化随旗帜状态变化。
func _update_kneeling_flag(delta: float) -> void:
	var targets: Array[Enemy] = _standard_targets()
	_choose_flag_keeper(targets)
	var held: bool = false
	for enemy: Enemy in targets:
		if _can_hold_flag(enemy) and enemy.global_position.distance_squared_to(_banner.global_position) <= FLAG_HOLD_RADIUS * FLAG_HOLD_RADIUS:
			held = true
			break
	var old_state: float = _flag_state
	_flag_state = clampf(_flag_state + (delta if held else -delta), 0.0, FLAG_STATE_SECONDS)
	if not is_equal_approx(old_state, _flag_state):
		for enemy: Enemy in targets:
			_apply_speed(enemy, _flag_state / FLAG_STATE_SECONDS)
		queue_redraw()
	_pulse_left -= delta
	if _pulse_left <= 0.0:
		_pulse_left += KNEEL_PULSE_SECONDS
		pulse()

## 一次强化：所有在场的敌方萨卡兹各叠一层；跪地后只强化速度。
func pulse() -> void:
	if kneeling and _flag_state <= 0.0:
		return
	pulse_count += 1
	var last: bool = kneeling or fallen_count >= SENTINEL_COUNT - 1
	if is_instance_valid(sentinel) and sentinel.has_method("play_pulse"):
		sentinel.call("play_pulse")
	if _banner != null:
		_banner.call("flash")
		PixelFx.shockwave(self, _banner.global_position + Vector2(0, -20), PULSE_FX_RADIUS)
	var bonus: float = LAST_BONUS if last else SENTINEL_BONUS
	var heal: float = 0.0 if kneeling or _heal_interrupted else (LAST_HEAL if last else SENTINEL_HEAL)
	var strength: float = _flag_state / FLAG_STATE_SECONDS if kneeling else 1.0
	for enemy: Enemy in _standard_targets():
		apply_standard(enemy, bonus, heal, strength)

## 获取当前在场的敌方萨卡兹。
func _standard_targets() -> Array[Enemy]:
	var targets: Array[Enemy] = []
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if is_sarkaz_target(enemy):
			targets.append(enemy)
	return targets

## 强化对象：存活的敌方萨卡兹兵种（萨卡兹阵营目录下的敌人场景），持旗者本身、无人机与我方单位除外。
static func is_sarkaz_target(enemy: Enemy) -> bool:
	if enemy == null or not is_instance_valid(enemy) or enemy.is_dead or enemy.is_queued_for_deletion() or enemy.has_meta(&"sentinel_unit"):
		return false
	if not enemy.scene_file_path.begins_with(SARKAZ_DIR):
		return false
	var faction: Variant = enemy.get("team")
	return faction == null or str(faction) == "enemy"

## 给单位叠一层速度加成并按比例回血，叠满当前阶段的上限后不再生效。
func apply_standard(enemy: Enemy, bonus: float, heal: float, strength: float) -> void:
	var stacks: Array = enemy.get_meta(STACK_META, []) as Array
	var limit: int = KNEEL_MAX_STACKS if kneeling else LIVING_MAX_STACKS
	if stacks.size() >= limit:
		return
	stacks.append(bonus)
	enemy.set_meta(STACK_META, stacks)
	_apply_speed(enemy, strength)
	if heal > 0.0:
		enemy.current_hp = minf(float(enemy.max_hp), enemy.current_hp + float(enemy.max_hp) * heal)

## 跪地时立即移除超过上限的层数，保留最早获得的六层及其各自的加成。
func _trim_kneeling_stacks() -> void:
	for enemy: Enemy in _standard_targets():
		var stacks: Array = enemy.get_meta(STACK_META, []) as Array
		if stacks.size() > KNEEL_MAX_STACKS:
			stacks.resize(KNEEL_MAX_STACKS)
			_apply_speed(enemy, 1.0)

## 战旗状态缩放各层速度加成之和，叠层保留供扶旗后的恢复使用。
static func _apply_speed(enemy: Enemy, strength: float) -> void:
	var stacks: Array = enemy.get_meta(STACK_META, []) as Array
	if stacks.is_empty():
		enemy._effect_speeds.erase(STANDARD_KEY)
		return
	var total: float = 0.0
	for bonus: float in stacks:
		total += bonus
	var multiplier: float = 1.0 + total * strength
	enemy.apply_effect_speed(STANDARD_KEY, multiplier, multiplier, INF)

## 站立时显示可打断的治疗读条，跪地后显示扶旗范围与剩余强度。
func _draw() -> void:
	if is_instance_valid(sentinel) and _pulse_left <= HEAL_WARNING_SECONDS and not _heal_interrupted:
		var marker: Vector2 = sentinel.position + Vector2(0, -63)
		draw_rect(Rect2(marker + Vector2(-1, -5), Vector2(2, 10)), HEAL_WARNING_COLOR)
		draw_rect(Rect2(marker + Vector2(-5, -1), Vector2(10, 2)), HEAL_WARNING_COLOR)
		var bar: Vector2 = marker + Vector2(-10, 8)
		draw_rect(Rect2(bar, Vector2(20, 3)), Color(0.07, 0.13, 0.13, 0.9))
		draw_rect(Rect2(bar, Vector2(20.0 * (1.0 - _pulse_left / HEAL_WARNING_SECONDS), 3)), HEAL_WARNING_COLOR)
	if not kneeling or _finished or _banner == null or _banner.modulate.a <= 0.0:
		return
	draw_arc(standard_position, FLAG_HOLD_RADIUS, 0.0, TAU, 32, Color(FLAG_STATE_COLOR, 0.45), 1.0)
	var bar_position: Vector2 = standard_position + Vector2(-16, 16)
	draw_rect(Rect2(bar_position, Vector2(32, 3)), Color(0.07, 0.13, 0.13, 0.9))
	draw_rect(Rect2(bar_position, Vector2(32.0 * _flag_state / FLAG_STATE_SECONDS, 3)), FLAG_STATE_COLOR)

## ===== 血条与收尾 =====

## 血条跟随当前持旗者；交接与跪地期间隐藏。
func _bind_hud(unit: Enemy) -> void:
	if _hud == null:
		return
	_hud.stop_low_hp_tween()
	_hud.set("_enemy", unit)
	_hud.visible = unit != null
	_hud_hp = -1.0
	_refresh_hud()

## 持旗者生命变化时刷新血条。
func _refresh_hud() -> void:
	if _hud == null or not is_instance_valid(sentinel) or is_equal_approx(sentinel.current_hp, _hud_hp):
		return
	_hud_hp = sentinel.current_hp
	_hud.refresh()

## 房间清场：旗帜停止强化，血条收起。
func _on_room_cleared() -> void:
	_finished = true
	_set_flag_keeper(null)
	_bind_hud(null)
	queue_redraw()

## ===== 交接护旗与末哨号令 =====

## 按距旗远近选取地面士兵。
func _nearby_guards() -> Array[Enemy]:
	var guards: Array[Enemy] = []
	for enemy: Enemy in _standard_targets():
		if _can_hold_flag(enemy) and enemy.has_method("prepare_order"):
			guards.append(enemy)
	guards.sort_custom(func(a: Enemy, b: Enemy) -> bool: return a.global_position.distance_squared_to(_banner.global_position) < b.global_position.distance_squared_to(_banner.global_position))
	return guards

## 交接期间最多两人守旗，缺员时从新来的士兵中补位。
func _assign_watch() -> void:
	for guard: Enemy in _watch.duplicate():
		if not is_instance_valid(guard) or guard.is_dead:
			_watch.erase(guard)
	if _watch.size() < 2:
		for guard: Enemy in _nearby_guards():
			if guard not in _watch:
				_watch.append(guard)
				guard.set("sentinel_flag", _banner)
				guard.set("sentinel_flag_radius", FLAG_HOLD_RADIUS)
			if _watch.size() >= 2:
				break

## 新哨接旗，恢复士兵自己的导航。
func _release_watch() -> void:
	for guard: Enemy in _watch:
		if is_instance_valid(guard):
			guard.set("sentinel_flag", null)
	_watch.clear()

## 血契首轮在出场五秒后，末哨半血首次锁定主控的当前位置。
func _advance_orders(delta: float) -> void:
	var candidates: Array[Enemy] = []
	if float(sentinel.get("pact_cd")) <= delta:
		candidates = _nearby_guards()
	sentinel.call("advance_pact", delta, candidates)
	if _command_left > 0.0:
		_command_left -= delta
		if _command_left <= 0.0:
			_finish_order(false)
		return
	if _ordered or fallen_count != SENTINEL_COUNT - 1 or sentinel.current_hp > float(sentinel.max_hp) * 0.5 or sentinel.is_stunned():
		return
	var lead: Player = null
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		var actor: Player = node as Player
		if actor != null and actor.current_hp > 0.0 and actor.get("is_downed") != true:
			lead = actor
			if GameState.role_of(actor) == GameState.normalize_role(GameState.squad_controlled_role):
				break
	if lead == null:
		return
	_ordered = true
	_command_left = 0.8
	sentinel.call("play_pulse")
	_command_mark = preload("res://scene/effects/centurion_hazard.gd").new()
	_command_mark.call("configure", "order", lead.global_position, Vector2.ZERO, sentinel, {"warning_duration": 0.8, "radius": 22.0})
	_command_mark.set_meta(&"battle_mark_id", lead.get_instance_id())
	_command_mark.add_to_group(&"battle_warning")
	add_child(_command_mark)
	for enemy: Enemy in _standard_targets():
		if enemy.has_method("prepare_order"):
			_orders.append(enemy)
			enemy.call("prepare_order", lead.global_position)

## 只释放参与前摇的士兵。死亡中断号令时解除停步，不额外扣层。
func _finish_order(cancelled: bool) -> void:
	_command_left = 0.0
	if is_instance_valid(_command_mark):
		PixelFx.shockwave(self, _command_mark.global_position, 24.0)
		_command_mark.queue_free()
	for enemy: Enemy in _orders:
		if is_instance_valid(enemy) and not enemy.is_dead:
			enemy.call("release_order", cancelled)
	_orders.clear()
	if not cancelled:
		for enemy: Enemy in _standard_targets():
			var stacks: Array = enemy.get_meta(STACK_META, []) as Array
			stacks.resize(maxi(0, stacks.size() - 2))
			_apply_speed(enemy, 1.0)
