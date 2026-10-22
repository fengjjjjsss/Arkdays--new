## ===== 第三章波次探针：真实加载战斗房并统计实际出怪数 =====
## 用法：godot --headless --path . --script res://_tools/diagnostics/probe_chapter3_waves.gd
## 只读验证：确认 chapter3 战斗房真的按 level_config 出怪（P0 空场阶段不出怪）。
extends SceneTree

const ROOM: String = "res://scene/chapter3/chapter3_sandridge.tscn"
const FRAMES: int = 420 ## 约 7 秒：波次延迟 3 秒后应已有敌人入场。

## 延迟到 autoload 就绪后再跑。
func _initialize() -> void:
	call_deferred("_run")

## 载入房间、推进真实物理帧、统计敌人数与波次进度。
func _run() -> void:
	change_scene_to_file(ROOM)
	await scene_changed
	var spawner: Node = current_scene.get_node_or_null("WaveSpawner")
	var configured: bool = spawner != null and spawner.get("level_config") != null
	for _frame: int in range(FRAMES):
		await physics_frame
	var enemies: int = get_nodes_in_group(&"enemy").size()
	var waves: int = 0
	if spawner != null:
		var total: Variant = spawner.get("_waves")
		if total is Array:
			waves = (total as Array).size()
	print("CH3_WAVE_PROBE level_config=%s waves=%d alive_enemies=%d" % [str(configured), waves, enemies])
	quit(0 if configured and enemies > 0 else 1)
