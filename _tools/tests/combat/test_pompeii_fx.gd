## ===== 庞贝特效回归入口：复用系统断言，延迟编译并显式释放测试音频 =====
extends SceneTree

## 延迟加载现有庞贝回归，以隔离其它系统测试与autoload预编译问题。
func _initialize() -> void:
	call_deferred("_bootstrap")

## 运行真实Boss场景的全阶段闪烁、转阶段与闪现清理回归。
func _bootstrap() -> void:
	set_script(load("res://_tools/tests/combat/test_rebalance_systems.gd"))
	var world: Node2D = Node2D.new()
	root.add_child(world)
	current_scene = world
	set("_world", world)
	await call("_test_boss_low_hp_glow")
	world.queue_free()
	await process_frame
	var failed: int = int(get("_failures"))
	print("POMPEII_FX_%s: checks=%d failures=%d" % ["PASS" if failed == 0 else "FAIL", int(get("_checks")), failed])
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	await create_timer(0.1).timeout
	quit(0 if failed == 0 else 1)
