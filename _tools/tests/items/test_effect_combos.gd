## ===== 极端效果组合压测：把指定组合挂满后，在真实战斗房里让三人 AI 真打一场 =====
##
## 一般由 `_tools/testing/run_effect_combos.py` 驱动：**一个组合一个 Godot 进程 = 完全隔离的房间**。
## 单独跑：
##   godot --headless --path . --script res://_tools/tests/items/test_effect_combos.gd -- \
##     scenario=trio_full_street scene=res://scene/floor2/floor2_street.tscn frames=2400 \
##     effects=w:full,kingslayer:full,skull:full
##
## 组合写法：
##   `角色:full`            → 该角色全部系列全部等级（用 EffectCatalog 现算，不写死列表）
##   `系列id:等级`          → 该系列从 1 级逐级授予到指定等级
##
## 每个组合会：① 校验"组合确实挂上了"（已有效果数量）② 跑固定帧数收集计数器
## ③ 断言**没有运行时报错 / 有真实击杀 / 帧预算没炸**，并把所有效果触发计数打出来供人工看。
extends "res://_tools/tests/support/test_harness.gd"

var scenario: String = "unnamed"
var scene_path: String = "res://scene/floor2/floor2_street.tscn"
var frames: int = 1200
var effects_arg: String = ""
var settle_frames: int = 8
var debug: bool = false

var gs: Node = null
var room: Node = null
var squad: Node = null
var members: Array = []

var errors: int = 0

## 计数器
var kills: int = 0
var spawns: int = 0
var crit_kills: int = 0
var boxes: int = 0
var sneak_blasts: int = 0
var grenades: int = 0
var grenade_flight: int = 0 ## 台下强化三连（3 颗/轮）
var grenade_sky: int = 0 ## 台上自动炮击（5 颗/轮）或 E 单发
var grenade_chain: int = 0 ## 骨斩IV 连锁（每个其他破防敌人 1 颗）
var _grenade_burst: Dictionary = {} ## 每帧生成的榴弹数（看"一轮 5 颗/3 颗"的节拍）
var _frame_index: int = 0
var hunt_grounds: int = 0
var prey_marks: int = 0
var reflected: int = 0
var pickups: int = 0
var slows: int = 0
var max_break: int = 0
var stun_frames: int = 0
var weaken_frames: int = 0
var elevated_frames: int = 0
var downed_max: int = 0
var wiped: bool = false
var platforms_used: int = 0
var pool_choices: int = 0
var pools_resolved: int = 0
var pool_stall_frames: int = 0
var reward_finished: bool = false
var _last_pool_index: int = -1
var elapsed_ms: int = 0

var _seen_enemies: Dictionary = {}
var _dead_enemies: Dictionary = {}
var _reflect_ids: Dictionary = {}
var _owned_before: int = 0
var pressure_spawns: int = 0
var pressure_index: int = 0
const FRAME_BUDGET_MS: int = 180000 ## 帧预算：跑完固定帧数最多允许花这么久（抓不死循环/连锁爆炸失控）
const PRESSURE_INTERVAL: int = 120 ## 每 2 秒补一批敌人
const PRESSURE_BATCH: int = 5 ## 每批数量
const PRESSURE_CAP: int = 14 ## 场上敌人上限（含房间自己的）
const PRESSURE_SCENES: Array[String] = [
	"res://resources/enemies/common/enemy_basic.tscn",
	"res://resources/enemies/common/enemy_fast.tscn",
	"res://resources/enemies/reunion/enemy_reunion_soldier.tscn",
	"res://resources/enemies/reunion/enemy_reunion_hound.tscn",
	"res://resources/enemies/common/enemy_bomber.tscn",
]


func _initialize() -> void:
	_parse_args()
	_run.call_deferred()


func _parse_args() -> void:
	for raw: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = raw.split("=", true, 1)
		if parts.size() != 2:
			continue
		var key: String = parts[0]
		var value: String = parts[1]
		match key:
			"scenario": scenario = value
			"scene": scene_path = value
			"frames": frames = maxi(60, int(value))
			"effects": effects_arg = value
			"settle": settle_frames = maxi(2, int(value))
			"debug": debug = value == "1" or value == "true"


## 场景树里任何节点进入都会过一遍这里，按脚本归类计数（只比脚本路径，开销很小）。
func _watch_node(node: Node) -> void:
	var script: Script = node.get_script() as Script
	if script == null:
		return
	var path: String = script.resource_path
	match path:
		"res://scene/effects/w_time_bomb.gd":
			boxes += 1
		"res://scene/effects/sneak_blast.gd":
			sneak_blasts += 1
		"res://scene/effects/skull_grenade.gd":
			grenades += 1
			## 榴弹来源拆开统计（这是"300+ 颗"到底怎么来的关键）：
			##   飞行（from_sky=false）      → 台下强化三连（3 颗/轮，0.40 秒一轮）
			##   天降 + 有落点圈             → 台上强化自动炮击（5 颗/轮，1 秒一轮）或 E 单发
			##   天降 + 无落点圈             → 骨斩IV 连锁（每个其他破防敌人 1 颗）
			if node.get("from_sky") == true:
				if node.get("show_landing_marker") == true:
					grenade_sky += 1
				else:
					grenade_chain += 1
			else:
				grenade_flight += 1
			_grenade_burst[_frame_index] = int(_grenade_burst.get(_frame_index, 0)) + 1
		"res://scene/effects/hunt_ground.gd":
			hunt_grounds += 1
		"res://scene/effects/prey_mark.gd":
			prey_marks += 1
		"res://scene/effects/slow_field.gd":
			slows += 1


## 单个成员成功拾取一次（含队友支援）。
func _on_pickup(_message: String) -> void:
	pickups += 1


## 把 `effects=` 描述的组合挂到对应角色身上（逐级授予，天然满足升级合法性）。
func _grant_combos() -> void:
	if effects_arg.is_empty():
		return
	for raw: String in effects_arg.split(",", false):
		var item: String = raw.strip_edges()
		if item.is_empty():
			continue
		var parts: PackedStringArray = item.split(":", true, 1)
		if parts.size() != 2:
			_check(false, "组合项写法不对：%s" % item)
			continue
		var head: String = parts[0]
		var value: String = parts[1]
		if value == "full":
			_grant_role_full(head)
		else:
			_grant_series_to_level(head, int(value))


## 某角色全部系列全部等级（等级数由 EffectCatalog 现算）。
func _grant_role_full(role: String) -> void:
	for series_key: Variant in EffectCatalog.series_ids_for(role):
		var series: String = str(series_key)
		_grant_series_to_level(series, EffectCatalog.levels_of(series).size())


## 某系列从 1 级逐级授予到 target（逐级调用保证 `level == current + 1` 合法）。
func _grant_series_to_level(series: String, target: int) -> void:
	var maximum: int = EffectCatalog.max_level(series)
	var want: int = clampi(target, 1, maximum)
	var character: String = str(EffectCatalog.series_row(series).get("character", ""))
	for level: int in range(1, want + 1):
		var effect_id: String = EffectCatalog.effect_id(character, series, level)
		var level_row: Dictionary = EffectCatalog.level_row(series, level)
		if level_row.is_empty():
			_check(false, "效果不存在：%s" % effect_id)
			return
		## 压测要挂满全部等级：授予时临时按最高危机等级通过门槛，战斗仍按默认等级。
		gs.set("crisis_level", CrisisLevel.max_level())
		var granted: bool = bool(gs.call("grant_effect", effect_id))
		gs.set("crisis_level", CrisisLevel.default_level())
		if not granted:
			## 逐级授予仍然失败说明"升级合法性"或注册表有问题——这里必须报出来
			_check(false, "授予失败：%s" % effect_id)


## `角色:full` 组合的期望系列数（owned_effect_ids() 一个系列只报一条）。
func _expected_full_series() -> int:
	var expected: int = 0
	for raw: String in effects_arg.split(",", false):
		var parts: PackedStringArray = raw.strip_edges().split(":", true, 1)
		if parts.size() == 2 and parts[1] == "full":
			expected += EffectCatalog.series_ids_for(parts[0]).size()
	return expected


func _run() -> void:
	await process_frame
	## 固定种子：同一组合、同一帧数下，压测过程可复现（暴击本来就走 CombatRules 的固定种子）
	seed(20261006)
	gs = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	gs.set("skullshatterer_unlocked", true)
	## 组合必须在**进房之前**挂好：奖励房的首个池子在房间初始化时就用当前的已有效果表生成了，
	## 进房后再挂会让面板里的候选变成"点不动的选项"（那是测试顺序的锅，不是玩法问题）。
	_owned_before = (gs.call("owned_effect_ids") as Array).size()
	_grant_combos()
	var owned: int = (gs.call("owned_effect_ids") as Array).size()
	_check(owned > _owned_before, "组合确实挂上了（%d → %d 条系列）" % [_owned_before, owned])
	var expected_series: int = _expected_full_series()
	if expected_series > 0:
		## owned_effect_ids() 每个系列只报一条（最高等级），所以这里比的是**系列数**
		_check(owned == expected_series,
			"全满组合的系列数对得上（期望 %d，实际 %d）" % [expected_series, owned])

	## 极端组合里会立刻出现"护盾/治疗/支援"类效果，先把最容易踩的音频引用稳住
	_watch_node_setup()

	var packed: PackedScene = load(scene_path) as PackedScene
	_check(packed != null, "场景可加载：%s" % scene_path)
	if packed == null:
		_finish()
		return
	change_scene_to_packed(packed)
	await scene_changed
	room = current_scene
	for index: int in range(settle_frames):
		await process_frame
	for index: int in range(5):
		await physics_frame
	squad = room.get_node_or_null("MainlineSquad")
	_check(squad != null, "房间有队伍节点（MainlineSquad）")
	if squad != null:
		members = squad.get("members")
		_check(members.size() >= 2, "队伍至少有 2 名成员（实际 %d）" % members.size())
		var dialogue: Node = squad.get("_dialogue")
		if dialogue != null:
			dialogue.set_process(false)
			for index: int in range(12):
				if not bool(dialogue.call("is_playing")):
					break
				dialogue.call("_process", 30.0)
		squad.set("cinematic", false)
		## 标题淡出是"等真实时间"的：先等它结束，再走游戏自己的开战入口。
		## 压测只跳过剧情，不改战斗逻辑——_start_combat() 就是正常流程里那个函数。
		var ui: Node = room.get_node_or_null("UI")
		if ui != null and bool(ui.get("level_intro_playing")):
			await ui.level_intro_finished
			await process_frame
		if squad.has_method("_start_combat"):
			squad.call("_start_combat")
		await process_frame
		var spawner: Node = room.get_node_or_null("WaveSpawner")
		var reward_room: bool = bool(room.get("reward_room"))
		if spawner != null and not reward_room:
			_check(bool(spawner.get("enabled")), "开战后波次调度器已启用")
		for member: Node in members:
			if member.has_signal("pickup_received"):
				member.connect("pickup_received", _on_pickup)

	await _simulate()
	_finish()


## 固定帧数的真实战斗；每帧收集击杀/状态，每 10 帧采样破防·晕眩·虚弱·高台，
## 每 120 帧在队伍周围补一批敌人（压力），每 30 帧替玩家点一下奖励池。
## 注意：本文件**故意不写 `Enemy` / `Player` / `RangedBullet` 这类类型标注**——那些类会
## 顺着 enemy.gd → player.gd 把角色脚本拉进 `--script` 启动期的早编译，而那时 autoload 还没注册，
## 会让 player.gd 编译失败并污染整场运行（症状：房间加载后半屏错误、AI 完全不动）。
## 全 `_tools` 测试都走 Node + get()/call() 的鸭子类型，这里保持一致。
func _simulate() -> void:
	var started: int = Time.get_ticks_msec()
	for frame: int in range(frames):
		_frame_index = frame
		await physics_frame
		_collect_frame(frame)
		if frame % 10 == 0:
			_sample_states()
		if frame % 30 == 0:
			_drive_reward_room()
		if frame % 15 == 0:
			_skip_story()
		_drive_player_input(frame)
		if frame % PRESSURE_INTERVAL == PRESSURE_INTERVAL - 1:
			_spawn_pressure()
		if frame % 300 == 0 and debug:
			_debug_state(frame)
	elapsed_ms = Time.get_ticks_msec() - started


## 剧情节拍（进场提示/战前对话）会把 `cinematic` 置真、AI 停手，而它等的是"对话播完"。
## 压测里把对话直接快进掉（和其它测试同一套做法），让组合尽可能长时间处于真打状态。
func _skip_story() -> void:
	if squad == null or not bool(squad.get("cinematic")):
		return
	var dialogue: Node = squad.get("_dialogue")
	if dialogue == null:
		return
	for index: int in range(4):
		if not bool(dialogue.call("is_playing")):
			break
		dialogue.call("_process", 30.0)


## 回合诊断（--debug 或 effects 里带 debug 时开）：只在排查"AI 怎么不动"时用。
func _debug_state(frame: int) -> void:
	var ais: Array = squad.get("_ais") if squad != null else []
	var alive: int = get_nodes_in_group(&"enemy").size()
	var parts: PackedStringArray = []
	for index: int in range(members.size()):
		var member: Node = members[index]
		var ai: Node = ais[index] if index < ais.size() else null
		var nearest: float = 9999.0
		for node: Node in get_nodes_in_group(&"enemy"):
			nearest = minf(nearest, (member as Node2D).global_position.distance_to((node as Node2D).global_position))
		parts.append("%s hp=%.1f down=%s ctl=%s ai=%s move=%s shoot=%s near=%.0f" % [
			str(member.get("role_id")), float(member.get("current_hp")), str(member.get("is_downed")),
			str(member.get("is_controlled")),
			str(ai.is_physics_processing()) if ai != null else "none",
			str(member.get("ai_move_input")), str(member.get("ai_shoot_input")), nearest])
	print("DEBUG frame=%d phase=%s active=%s cinematic=%s paused=%s alive=%d | %s"
		% [frame, str(squad.get("phase")) if squad != null else "?",
			str(squad.get("active")) if squad != null else "?", str(squad.get("cinematic")) if squad != null else "?",
			str(paused), alive, " | ".join(parts)])


## 模拟真人操作主控成员（W）：E 放盒子、R 回收、朝最近敌人开枪。
## 这是压测里最关键的一步——W 的爆炸链（惊喜/震荡/余波/大奖/诱饵/引信/赏金）全靠 E，
## 而 AI 只驱动非主控成员，不放盒子。用真实输入事件走完整输入路径，不直接调玩法函数。
func _drive_player_input(frame: int) -> void:
	if frame % 90 == 0:
		_tap_key(KEY_E, true)
	elif frame % 90 == 3:
		_tap_key(KEY_E, false)
	if frame % 420 == 0:
		_tap_key(KEY_R, true)
	elif frame % 420 == 5:
		_tap_key(KEY_R, false)
	if frame % 20 == 0:
		_aim_shoot()


func _tap_key(code: Key, pressed: bool) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)


## 把 W 的八向射击按键切到"朝最近敌人"（保留主控走位由 AI 输入决定，不开自动瞄准玩法）。
func _aim_shoot() -> void:
	if members.is_empty():
		return
	var shooter: Node2D = members[0] as Node2D
	var target: Node2D = null
	var best: float = INF
	for node: Node in get_nodes_in_group(&"enemy"):
		if bool(node.get("is_dead")):
			continue
		var candidate: Node2D = node as Node2D
		var gap: float = shooter.global_position.distance_to(candidate.global_position)
		if gap < best:
			best = gap
			target = candidate
	var actions: Array[String] = ["shoot_left", "shoot_right", "shoot_up", "shoot_down"]
	if target == null:
		for action: String in actions:
			Input.action_release(action)
		return
	var offset: Vector2 = target.global_position - shooter.global_position
	var want: Dictionary = {
		"shoot_right": offset.x > 8.0,
		"shoot_left": offset.x < -8.0,
		"shoot_down": offset.y > 8.0,
		"shoot_up": offset.y < -8.0,
	}
	for action: String in actions:
		if bool(want[action]):
			Input.action_press(action)
		else:
			Input.action_release(action)


## 队伍周围的持续压力：每 2 秒补一批真实敌人（数量封顶），保证组合真的被"打满"。
## 不注册进波次调度器——房间自己的波次照常走，这里只是加压，不参与"清房"判定。
func _spawn_pressure() -> void:
	if room == null or members.is_empty():
		return
	if get_nodes_in_group(&"enemy").size() >= PRESSURE_CAP:
		return
	var center: Vector2 = Vector2.ZERO
	for member: Node in members:
		center += (member as Node2D).global_position
	center /= float(members.size())
	for index: int in range(PRESSURE_BATCH):
		var scene_path: String = PRESSURE_SCENES[(pressure_index + index) % PRESSURE_SCENES.size()]
		var packed: PackedScene = load(scene_path) as PackedScene
		if packed == null:
			continue
		var point: Vector2 = _free_point_near(center, 96.0, 170.0)
		if not point.is_finite():
			continue
		var enemy: Node2D = packed.instantiate() as Node2D
		if enemy == null:
			continue
		room.add_child(enemy)
		enemy.global_position = point
		pressure_spawns += 1
	pressure_index += PRESSURE_BATCH


## 在 center 周围 [minimum, maximum] 距离找一个不压墙的落点（最多试 8 个方向）。
func _free_point_near(center: Vector2, minimum: float, maximum: float) -> Vector2:
	var space: PhysicsDirectSpaceState2D = (members[0] as Node2D).get_world_2d().direct_space_state
	if space == null:
		return Vector2.INF
	for attempt: int in range(8):
		var angle: float = randf() * TAU
		var distance: float = randf_range(minimum, maximum)
		var point: Vector2 = center + Vector2.RIGHT.rotated(angle) * distance
		var query: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
		query.position = point
		query.collision_mask = 1
		if space.intersect_point(query, 1).is_empty():
			return point
	return Vector2.INF


func _collect_frame(_frame: int) -> void:
	for node: Node in get_nodes_in_group(&"enemy"):
		var id: int = node.get_instance_id()
		if not _seen_enemies.has(id):
			_seen_enemies[id] = true
			spawns += 1
		if not bool(node.get("is_dead")):
			continue
		if _dead_enemies.has(id):
			continue
		_dead_enemies[id] = true
		kills += 1
		if bool(node.get_meta(&"killed_by_crit", false)):
			crit_kills += 1
	## 反射弹（防反II/III）：同一发只算一次
	for node: Node in get_nodes_in_group(&"enemy_bullet"):
		if not bool(node.get("reflected")):
			continue
		var id: int = node.get_instance_id()
		if not _reflect_ids.has(id):
			_reflect_ids[id] = true
			reflected += 1


func _sample_states() -> void:
	var downed: int = 0
	for node: Node in get_nodes_in_group(&"enemy"):
		if bool(node.get("is_dead")):
			continue
		var status: Object = node.get("status")
		if status == null:
			continue
		max_break = maxi(max_break, int(status.get("break_level")))
		if bool(status.call("is_stunned")):
			stun_frames += 1
		if float(status.get("weaken_time_left")) > 0.0:
			weaken_frames += 1
	for member: Node in members:
		if member.get("is_downed") == true:
			downed += 1
		if member.get("is_elevated") == true:
			elevated_frames += 1
			platforms_used += 1
	downed_max = maxi(downed_max, downed)
	if downed >= members.size() and not members.is_empty():
		wiped = true


## 奖励房：池子开着就替玩家选第一个候选。同一池只点一次，并统计"池子开着却没有任何候选"
## 的帧数——这正是"效果快被拿光"时的极端边界（真出现就是软锁，必须报出来）。
func _drive_reward_room() -> void:
	if room == null or not room.has_method("choose_pool_index"):
		return
	if not bool(room.get("reward_room")):
		return ## 战斗房用的是同一个房间脚本，但没有池子——别把它记成"空池"
	if bool(room.get("_reward_done")):
		reward_finished = true
		return
	## 剧情/暂停期间 `choose_pool_effect` 会被直接忽略（它自己会 return），这时候别点也别计数
	if paused or (squad != null and bool(squad.get("cinematic"))):
		return
	var index: int = int(room.get("_pool_index"))
	var candidates: Array = room.get("_current_effects")
	if candidates.is_empty():
		pool_stall_frames += 1
		return
	if index == _last_pool_index:
		return
	room.call("choose_pool_index", 0)
	## 只有真的推进了池序号才算"领到了"（被忽略的情况会下一轮重试）
	if int(room.get("_pool_index")) != index:
		_last_pool_index = index
		pools_resolved += 1


func _watch_node_setup() -> void:
	node_added.connect(_watch_node)


## 打印一行机器可读结果，人也能直接看。
func _finish() -> void:
	var combat: bool = not scene_path.contains("reward")
	if room != null and bool(room.get("reward_room")):
		reward_finished = bool(room.get("_reward_done"))
	if combat:
		_check(kills > 0, "组合在房间里确实打出了击杀（kills=%d）" % kills)
	else:
		_check(pools_resolved >= 1 or reward_finished,
			"奖励房的池子流程走通了（resolved=%d finished=%s）" % [pools_resolved, str(reward_finished)])
		_check(reward_finished, "奖励房最终完成、出口已开（效果快拿光时也不能卡住）")
		_check(pool_stall_frames < 60, "奖励房没有出现空池软锁（空池帧=%d）" % pool_stall_frames)
	_check(elapsed_ms < FRAME_BUDGET_MS, "帧预算没炸（%d 帧 / %d ms）" % [frames, elapsed_ms])
	## 说明：运行期脚本错误（SCRIPT ERROR / Invalid call 之类）走 stderr，GDScript 里看不到，
	## 由 `_tools/testing/run_effect_combos.py` 扫进程输出后合并进结论。
	print("COMBO_RESULT scenario=%s scene=%s frames=%d ms=%d checks=%d failures=%d errors=%d "
		% [scenario, scene_path.get_file(), frames, elapsed_ms, checks, failures, errors]
		+ "owner_effects=%d kills=%d spawns=%d crit_kills=%d boxes=%d sneak=%d grenades=%d "
		% [int((gs.call("owned_effect_ids") as Array).size()) if gs != null else 0,
			kills, spawns, crit_kills, boxes, sneak_blasts, grenades]
		+ "hunt=%d prey=%d reflected=%d pickups=%d slows=%d maxbreak=%d stun=%d weaken=%d "
		% [hunt_grounds, prey_marks, reflected, pickups, slows, max_break, stun_frames, weaken_frames]
		+ "grenade_flight=%d grenade_sky=%d grenade_chain=%d gburst=%s "
		% [grenade_flight, grenade_sky, grenade_chain, _burst_summary()]
		+ "elevated=%d pool_choices=%d pools_resolved=%d pool_stall=%d reward_finished=%s downed_max=%d wiped=%s pressure=%d"
		% [elevated_frames, pool_choices, pools_resolved, pool_stall_frames, str(reward_finished),
			downed_max, str(wiped), pressure_spawns])
	quit(0 if failures == 0 else 1)


## 每帧榴弹数量的直方图（`5x1,1x137` 这种），用来核对"一轮 5 颗 / 3 颗"的节拍。
func _burst_summary() -> String:
	var histogram: Dictionary = {}
	for key: Variant in _grenade_burst.keys():
		var size: int = int(_grenade_burst[key])
		histogram[size] = int(histogram.get(size, 0)) + 1
	var sizes: Array = histogram.keys()
	sizes.sort()
	var parts: PackedStringArray = []
	for size: Variant in sizes:
		parts.append("%dx%d" % [int(size), int(histogram[size])])
	return ",".join(parts) if not parts.is_empty() else "none"
