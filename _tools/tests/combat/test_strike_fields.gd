## ===== 地面压力波与持续领域的取帧回归 =====
extends SceneTree

const Wave = preload("res://scene/effects/shockwave_fx.gd")
const Art = preload("res://scene/effects/strike_fields.gd")

var _failures: int = 0


## 等待自动加载后再加载正式敌人和道具脚本。
func _initialize() -> void:
	_run.call_deferred()


## 重叠时分别维护施加与退出，暂停不补帧，清场不保留静默标记。
func _test_overlap() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var victim: Node2D = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node2D
	room.add_child(victim)
	victim.set_physics_process(false)
	victim.position = Vector2(80, 0)
	var slow: Node2D = (load("res://scene/effects/slow_field.gd") as Script).new() as Node2D
	room.add_child(slow)
	var fields: Array[Node2D] = []
	for i: int in range(2):
		var hush: Node2D = (load("res://scene/effects/silence_field.gd") as Script).new() as Node2D
		room.add_child(hush)
		fields.append(hush)
	var surface: PixelFxLayer = PixelFxLayer.for_context(room, &"surface")
	var imprint: Node2D = slow.get("_surface") as Node2D
	_expect(surface.z_index == 0 and surface.get_index() < victim.get_index(), "地表在目标身后")
	_expect(imprint.get_parent() == surface.canvas and surface.canvas.get_child_count() == 3, "三个领域共用地表画布")
	_expect(slow.get_parent() == room and fields[0].get_parent() == room, "领域判定留在原世界")
	slow.hide()
	_expect(not imprint.visible, "隐藏领域同时隐藏地面投影")
	slow.show()
	_expect(imprint.visible, "显示后恢复原投影")
	_expect((victim.get_meta(&"silence_field_owners", {}) as Dictionary).size() == 2, "边界上的敌人同时受两个场影响")
	paused = true
	await process_frame
	await process_frame
	_expect(is_zero_approx(float(fields[0].get("_age"))) and is_equal_approx(float(slow.get("_left")), 5.0), "暂停保持双场首帧")
	paused = false
	fields[0].call("_physics_process", 5.1)
	_expect(bool(victim.get_meta(&"attack_suppressed")), "一处到时不解除另一处静默")
	victim.position.x = 80.01
	fields[1].call("_physics_process", 0.01)
	_expect(not bool(victim.get_meta(&"attack_suppressed")), "越过可见边界恢复攻击")
	victim.position.x = 0.0
	fields[1].call("_physics_process", 0.01)
	_expect(bool(victim.get_meta(&"attack_suppressed")), "重入后恢复静默")
	fields[1].free()
	_expect(not bool(victim.get_meta(&"attack_suppressed")) and is_instance_valid(slow), "静默提前清除不干扰滞缓")
	await process_frame
	_expect(surface.canvas.get_child_count() == 1, "领域结束后只剩滞缓投影")
	room.queue_free()
	await process_frame
	_expect(not is_instance_valid(imprint), "房间退出释放剩余投影")
	_expect(not is_instance_valid(slow), "换房时释放领域")


## 连续扩张须在销毁前到达满径，换帧率不能跳回内圈。
func _run() -> void:
	var wave: Node2D = Wave.new()
	wave.set("radius", 80.0)
	_expect(is_equal_approx(float(wave.call("front_radius", 0.15)), 36.0), "弹出段末端为 45%")
	for fps: int in [30, 60, 120]:
		var last: float = 0.0
		for i: int in range(ceili(0.26 * fps)):
			var t: float = float(i) / (0.26 * fps)
			var current: float = float(wave.call("front_radius", t))
			_expect(current >= last and current <= 80.0, "扩张半径单调且不越界")
			last = current
		_expect(is_equal_approx(last, 80.0), "销毁前已达满径")
	wave.free()
	_expect(Art.SHEET.get_size() == Vector2(1920, 480), "三行十二姿态")
	_expect(Art.field_pose(0.0, 5.0) == 0, "两场起效")
	for step: int in range(20, 470):
		var age: float = step * 0.01
		var pose: int = Art.field_pose(age, 5.0 - age)
		_expect(pose >= 4 and pose <= 8, "维持期不重复合拢")
	_expect(Art.field_pose(4.75, 0.25) == 9, "退场起始")
	_expect(Art.field_pose(4.95, 0.05) == 11, "边缘最后松开")
	await _test_overlap()
	print("STRIKE_FIELDS_%s" % ("PASS" if _failures == 0 else "FAIL"))
	quit(0 if _failures == 0 else 1)


## 保留首个错误后的取样结果。
func _expect(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failures += 1
