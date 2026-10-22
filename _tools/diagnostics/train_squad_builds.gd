## =============================================================================
## train_squad_builds.gd - 队友AI构筑专项训练：极端组合与完整构筑下的真实走位指标
## =============================================================================
## 运行：godot --headless --path <project> --script res://_tools/diagnostics/train_squad_builds.gd -- \
##        [--builds=baseline,speed,...] [--maps=floor1_0,floor2_canal] [--leaders=w,kingslayer] \
##        [--seconds=20] [--seed=20261017] [--speed=4] [--out=<json 路径>]
## 局面与指标定义见 squad_build_trainer.gd；本脚本只报告，不判失败（阈值在 test_squad_builds.gd）。
## =============================================================================
extends SceneTree

## autoload 就绪后再开始，避免队伍脚本在 GameState 注册前编译。
func _initialize() -> void:
	call_deferred("_run")

## 逐个 地图 × 构筑 × 领队 跑一局，打印并写出 JSON。
func _run() -> void:
	await process_frame
	var trainer: Node = (load("res://_tools/diagnostics/squad_build_trainer.gd") as Script).new() as Node
	root.add_child(trainer)
	var options: Dictionary = {"builds": ",".join((trainer.get("BUILDS") as Dictionary).keys()), "maps": "floor1_0,floor2_canal,floor2_foundry,chapter3_quarry", "leaders": "w,kingslayer", "seconds": "20", "seed": "20261017", "out": "", "speed": "4"}
	for argument: String in OS.get_cmdline_user_args():
		var pieces: PackedStringArray = argument.trim_prefix("--").split("=", true, 1)
		if pieces.size() == 2:
			options[pieces[0]] = pieces[1]
	trainer.call("use_fast_physics", float(options["speed"]))
	var episodes: Array[Dictionary] = []
	for map_name: String in str(options["maps"]).split(","):
		for build_name: String in str(options["builds"]).split(","):
			for leader_role: String in str(options["leaders"]).split(","):
				var result: Dictionary = await trainer.call("run_episode", map_name, build_name, leader_role, float(options["seconds"]), int(options["seed"]))
				episodes.append(result)
				print("SQUAD_BUILD_EPISODE: " + JSON.stringify(result))
	var output: String = str(options["out"])
	if not output.is_empty():
		var file: FileAccess = FileAccess.open(output, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({"episodes": episodes}, "\t"))
			file.close()
	await trainer.call("silence_audio")
	print("SQUAD_BUILD_TRAINING_COMPLETE: episodes=%d" % episodes.size())
	quit(0)
