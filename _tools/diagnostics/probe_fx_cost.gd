## ===== 特效压力探针：真实百夫长房 + 真实三人AI + 60fps 上限，量"卡顿" =====
## 目的：定位"三阶段火柱与其他特效一多就卡顿"的原因，分别量三件事：
##   ① 特效本身（AI 危险预测 + 绘制）随危险体数量增加的帧时间；
##   ② 施法瞬间的一次性开销（真房源扫合法地面找火柱落点）；
##   ③ 真实混战（波次 + 三阶段全招式）按"场上危险体数量"分桶的帧时间。
## **关键口径**：必须把帧率锁到 60（否则无上限跑时每"帧"只有 0.8ms 游戏时间，
## 剧情演出都还没走完，AI 根本没接管，量出来全是"特效免费"的假象）。
## 运行：
##   godot --rendering-method gl_compatibility --path . --script res://_tools/diagnostics/probe_fx_cost.gd -- --frames=180 --tag=window
##   godot --headless --path . --script res://_tools/diagnostics/probe_fx_cost.gd -- --frames=180 --tag=headless
## 只读观察：不改任何数值。
extends SceneTree

const HAZARD: Script = preload("res://scene/effects/centurion_hazard.gd")
const STUTTER_MS: float = 16.7 ## 60fps 下的单帧预算：超过就是肉眼可感的卡顿。

var _options: Dictionary = {"frames": "180", "tag": "probe"}

func _initialize() -> void:
	_run.call_deferred()

func _parse_options() -> void:
	for argument: String in OS.get_cmdline_user_args():
		var pieces: PackedStringArray = argument.trim_prefix("--").split("=", true, 1)
		if pieces.size() == 2:
			_options[pieces[0]] = pieces[1]

## 只碰危险体本身：**不能**在探测脚本里静态引用 AI 脚本，否则 `--script` 模式会在 GameState
## 注册前编译 `squad_ai_base.gd`，整套 AI 掉基类（README 已记录该坑，实测会刷几千条错误）。
func _time_danger_at(point: Vector2, motion: Vector2, iterations: int = 200) -> float:
	var hazards: Array[Node] = get_nodes_in_group(&"centurion_hazard")
	if hazards.is_empty():
		return 0.0
	var begin: int = Time.get_ticks_usec()
	for index: int in range(iterations):
		for hazard: Node in hazards:
			hazard.call("ai_danger_at", point, motion, 0.8)
	var calls: int = iterations * hazards.size()
	return float(Time.get_ticks_usec() - begin) / float(maxi(calls, 1)) / 1000.0

func _hazard_count() -> int:
	return get_nodes_in_group(&"centurion_hazard").size()

## 按"离队员多远"摆放火柱：near = 直接压在 AI 的危险预测里。
func _spawn_fire(room: Node2D, origin: Vector2, count: int, spread: float) -> Array[Node2D]:
	var spawned: Array[Node2D] = []
	for index: int in range(count):
		var angle: float = TAU * float(index) / float(maxi(count, 1))
		var hazard: Node2D = HAZARD.new() as Node2D
		hazard.call("configure", "roaming_fire", origin + Vector2.from_angle(angle) * spread,
			Vector2.from_angle(angle), null, {"warning_duration": 1.0, "speed": 75.0, "duration": 30.0})
		room.add_child(hazard)
		spawned.append(hazard)
	return spawned

## 量一段真实帧时间：avg / p95 / max（毫秒）+ 超过 16.7ms 的帧数与队员实际位移。
func _measure(members: Array, frames: int) -> Dictionary:
	for settle: int in range(10):
		await process_frame
	var deltas: Array[float] = []
	var previous: int = Time.get_ticks_usec()
	var before: Array[Vector2] = []
	for member: Node in members:
		var body: Node2D = member as Node2D
		before.append(body.global_position if body != null else Vector2.ZERO)
	for index: int in range(frames):
		await process_frame
		var now: int = Time.get_ticks_usec()
		deltas.append(float(now - previous) / 1000.0)
		previous = now
	var moved: float = 0.0
	for index: int in range(members.size()):
		var body: Node2D = members[index] as Node2D
		if body != null:
			moved += body.global_position.distance_to(before[index])
	deltas.sort()
	var total: float = 0.0
	var late: int = 0
	for value: float in deltas:
		total += value
		if value > STUTTER_MS:
			late += 1
	return {"avg": total / float(deltas.size()), "p95": deltas[mini(int(float(deltas.size()) * 0.95), deltas.size() - 1)],
			"max": deltas[deltas.size() - 1], "late": late, "moved": moved}

func _report(tag: String, label: String, stats: Dictionary) -> void:
	print("FX_COST tag=%-8s case=%-16s avg=%6.2fms p95=%6.2fms max=%7.2fms late=%3d fps=%6.1f squad_moved=%6.0fpx" % [
		tag, label, float(stats["avg"]), float(stats["p95"]), float(stats["max"]), int(stats["late"]),
		1000.0 / maxf(float(stats["avg"]), 0.001), float(stats["moved"])])

## 真实混战分桶：波次照跑、Boss 进三阶段按自己节奏放火柱/剑气/冲刺，
## 按"当前场上危险体数量"分组统计帧时间——这才是"特效一多到底卡不卡"的直接答案。
func _live_fight_case(manager: Node, spawner: Node, centurion: Node, frames: int) -> void:
	if spawner != null:
		spawner.set("enabled", true)
		spawner.set_process(true)
	if centurion != null:
		centurion.set("phase", 3)
		centurion.set("transitioning", false)
		centurion.call("_apply_phase_three_frames")
		centurion.set("_fire_left", 0.6)
		centurion.set("_charge_left", 7.0)
		centurion.set("_wave_left", 999.0)
	manager.call("set_player_autoplay", true)
	for settle: int in range(30):
		await process_frame
	var buckets: Dictionary = {}
	var previous: int = Time.get_ticks_usec()
	for index: int in range(frames):
		await process_frame
		var now: int = Time.get_ticks_usec()
		var cost: float = float(now - previous) / 1000.0
		previous = now
		var count: int = _hazard_count()
		var key: String = "0" if count == 0 else ("1-3" if count <= 3 else ("4-7" if count <= 7 else "8+"))
		var values: Array = buckets.get(key, [])
		values.append(cost)
		buckets[key] = values
	for key: String in ["0", "1-3", "4-7", "8+"]:
		if not buckets.has(key):
			continue
		var values: Array = buckets[key]
		values.sort()
		var total: float = 0.0
		var late: int = 0
		for value: float in values:
			total += value
			if value > STUTTER_MS:
				late += 1
		print("FX_COST tag=live     hazards=%-4s frames=%-5d avg=%6.2fms p95=%6.2fms max=%7.2fms late=%3d" % [
			key, values.size(), total / float(values.size()),
			float(values[mini(int(float(values.size()) * 0.95), values.size() - 1)]), float(values[values.size() - 1]), late])

func _run() -> void:
	await process_frame
	_parse_options()
	var tag: String = str(_options["tag"])
	var frames: int = maxi(int(_options["frames"]), 30)
	## 锁 60fps：否则"140 帧"只等于 0.1 秒游戏时间，剧情都没演完，AI 尚未接管。
	Engine.max_fps = 60
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("skullshatterer_unlocked", true)
	state.set("kingslayer_unlocked", true)
	state.set("w_bomb_unlocked", true)
	change_scene_to_file("res://scene/chapter3/chapter3_heart.tscn")
	await scene_changed
	var room: Node2D = current_scene as Node2D
	for index: int in range(8):
		await process_frame
		await physics_frame
	var manager: Node = room.get_node("MainlineSquad")
	manager.call("set_player_autoplay", true)
	## 等剧情/标题走完（AI 在 cinematic 期间不动，不等就会量出"特效免费"的假数据）。
	for index: int in range(300):
		await process_frame
		if not bool(manager.get("cinematic")):
			break
	print("FX_COST tag=%s preamble cinematic=%s members=%d" % [
		tag, str(manager.get("cinematic")), (manager.get("members") as Array).size()])
	var members: Array = manager.get("members") as Array

	## 冻结房间内容：关波次、队员停在同一点，只有"特效 + AI 危险预测"在跑。
	var spawner: Node = room.get_node_or_null("WaveSpawner")
	if spawner != null:
		spawner.set("enabled", false)
		spawner.set_process(false)
	var park: Vector2 = Vector2(200, 224)
	for member: Node in members:
		var body: Node2D = member as Node2D
		if body != null:
			body.global_position = park + Vector2(randf_range(-8.0, 8.0), randf_range(-8.0, 8.0))
	for index: int in range(6):
		await physics_frame
	var centurion: Node = null
	for node: Node in get_nodes_in_group(&"centurion_boss"):
		centurion = node

	_report(tag, "idle_parked", await _measure(members, frames))
	print("FX_COST tag=%s case=ai_danger_none  ms_per_call=%7.4f hazards=%d" % [
		tag, _time_danger_at(park, Vector2.RIGHT * 96.0), _hazard_count()])
	var near: Array[Node2D] = _spawn_fire(room, park, 5, 26.0)
	_report(tag, "fire5_in_squad", await _measure(members, frames))
	print("FX_COST tag=%s case=ai_danger_fire5 ms_per_call=%7.4f hazards=%d" % [
		tag, _time_danger_at(park, Vector2.RIGHT * 96.0), _hazard_count()])
	for hazard: Node2D in near:
		if is_instance_valid(hazard):
			hazard.queue_free()
	await process_frame
	var ten: Array[Node2D] = _spawn_fire(room, park, 10, 40.0)
	_report(tag, "fire10_in_squad", await _measure(members, frames))
	for hazard: Node2D in ten:
		if is_instance_valid(hazard):
			hazard.queue_free()
	await process_frame
	var many: Array[Node2D] = _spawn_fire(room, park, 20, 56.0)
	_report(tag, "fire20_in_squad", await _measure(members, frames))
	for hazard: Node2D in many:
		if is_instance_valid(hazard):
			hazard.queue_free()
	await process_frame
	_report(tag, "idle_again", await _measure(members, frames))

	## 施法瞬间的一次性开销：真房源扫合法地面并放五根火柱。
	if centurion != null:
		var begin: int = Time.get_ticks_usec()
		centurion.call("_begin_fire")
		var cast_ms: float = float(Time.get_ticks_usec() - begin) / 1000.0
		print("FX_COST tag=%s case=cast_begin_fire  cost=%7.2fms hazards=%d" % [tag, cast_ms, _hazard_count()])
		_report(tag, "fire_cast_live", await _measure(members, frames))
		for node: Node in get_nodes_in_group(&"centurion_hazard"):
			node.queue_free()
		await process_frame

	## 真实混战（波次 + 三阶段全招式 + 满场特效）。
	await _live_fight_case(manager, spawner, centurion, frames * 3)

	## 火柱绘制命令数：从脚本常量与循环结构直接数（每根火柱每帧的 draw_* 调用次数上限）。
	var ribbon_calls: int = 2 * 116 * 3 ## 两条丝带 × 116 级 × 每级最多 3 个 draw_rect
	var tornado_rects: int = 115 * 2 + ribbon_calls + 16 + 1
	print("FX_COST tag=%s case=draw_estimate  pillars=5 rects_per_pillar<=%d total<=%d" % [
		tag, tornado_rects, tornado_rects * 5])
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	room.queue_free()
	await process_frame
	print("FX_COST_DONE tag=%s frames=%d" % [tag, frames])
	quit(0)
