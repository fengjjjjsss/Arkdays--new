## ===== 第五层帧耗报告（分析工具）：大量演员同屏时脚本/物理/渲染各占多少 =====
## godot --path . --fixed-fps 60 --script res://_tools/diagnostics/report_chapter5_frame_cost.gd            （带窗口，含渲染）
## godot --headless --path . --fixed-fps 60 --script res://_tools/diagnostics/report_chapter5_frame_cost.gd （只看脚本与物理）
## 环境变量：CHAPTER5_ONLY=<图id片段>（默认 extreme_3）、CHAPTER5_BENCH_FRAMES=<帧数>（默认 1200）、
## CHAPTER5_BENCH_WAVES=<开场连发波数>（默认 3，把同屏人数推到峰值附近）。
## CHAPTER5_DOCTOR=off|rich：博士关底（CHAPTER5_ONLY=boss）关闭博士，或每120帧把博士费用补到上限以压测部署。
## 每 120 帧打印一行：同屏演员数、节点数、平均/最差帧耗（毫秒）；最后一行汇总平均、P95 与最差。
extends SceneTree

## 等待 autoload。
func _initialize() -> void:
	_run.call_deferred()

## 载入一张图，连发几波后统计帧耗。
func _run() -> void:
	var only: String = OS.get_environment("CHAPTER5_ONLY")
	if only.is_empty():
		only = "extreme_3"
	var frames: int = int(OS.get_environment("CHAPTER5_BENCH_FRAMES")) if not OS.get_environment("CHAPTER5_BENCH_FRAMES").is_empty() else 1200
	var waves: int = int(OS.get_environment("CHAPTER5_BENCH_WAVES")) if not OS.get_environment("CHAPTER5_BENCH_WAVES").is_empty() else 3
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resources/config/chapter5_rooms.json"))
	var scene_path: String = ""
	for entry: Dictionary in registry["rooms"]:
		if str(entry["id"]).contains(only):
			scene_path = str(entry["scene_path"])
			break
	root.get_node("GameState").call("reset_run")
	var room: Node2D = (load(scene_path) as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	await _frames(30)
	for member: Node in get_nodes_in_group(&"player"):
		member.set("dev_invincible", true)
	var battle: Node = room.get_node("WaveSpawner")
	battle.set("enabled", true)
	battle.set_process(true)
	for index: int in range(waves):
		battle.call("_start_next_wave")
		await _frames(20)
	var doctor_mode: String = OS.get_environment("CHAPTER5_DOCTOR")
	var doctor: Node = battle.get("doctor") as Node if battle.get("doctor") != null else null
	if doctor != null and doctor_mode == "off":
		doctor.call("stop", "bench")
	print("CHAPTER5_BENCH map=%s frames=%d waves=%d" % [scene_path.get_file(), frames, waves])
	## 墙钟逐帧计时：配合 --fixed-fps 60 每个处理帧恰好一次物理步，帧耗 = 脚本 + 物理 + （带窗口时）渲染。
	## 引擎的 TIME_PHYSICS_PROCESS 监视器在无头高速循环里会滞后衰减，不能用来二分定位。
	var window: Array[float] = []
	var all_frames: Array[float] = []
	var last: int = Time.get_ticks_usec()
	for frame: int in range(frames):
		await process_frame
		var now: int = Time.get_ticks_usec()
		window.append(float(now - last) / 1000.0)
		last = now
		if window.size() == 120:
			if doctor != null and doctor_mode == "rich":
				(doctor.get("ledger") as RefCounted).set("cost", 99.0)
			var actors: int = get_nodes_in_group(&"enemy").size() + get_nodes_in_group(&"chapter4_support").size()
			print("CHAPTER5_BENCH t=%4d actors=%3d nodes=%5d frame_avg_ms=%.2f frame_max_ms=%.2f" % [
				frame + 1, actors, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), _avg(window), window.max()])
			all_frames.append_array(window)
			window.clear()
	all_frames.sort()
	print("CHAPTER5_BENCH_RESULT frame_avg_ms=%.2f p95_ms=%.2f p99_ms=%.2f max_ms=%.2f" % [_avg(all_frames),
		all_frames[int(all_frames.size() * 0.95)] if not all_frames.is_empty() else 0.0, all_frames[int(all_frames.size() * 0.99)] if not all_frames.is_empty() else 0.0,
		all_frames.max() if not all_frames.is_empty() else 0.0])
	quit(0)

## 平均值。
func _avg(values: Array[float]) -> float:
	var total: float = 0.0
	for value: float in values:
		total += value
	return total / maxf(1.0, float(values.size()))

## 等待处理帧。
func _frames(count: int) -> void:
	for index: int in range(count):
		await process_frame
