## ===== 迫击炮/炮弹落点预警接口：ai_danger_at 与 ai_escape_direction =====
## 直接验真实脚本的只读查询函数（共享风险层按 has_method("ai_danger_at") 收集）。
extends SceneTree

## 炮弹脚本在运行期才 load：--script 的 SceneTree 测试编译早于 autoload 注册，
## 用 const preload 会让 chapter3/4 炮弹脚本（依赖 GameState / AudioManager）在编译期解析失败。
var _mortar: Script = null
var _shell: Script = null

var _checks: int = 0
var _failures: int = 0
var _room: Node2D = null

## 自动加载完成后再实例化真实敌人来源。
func _initialize() -> void:
	call_deferred("_run")

## 逐项计数；失败项单独打印并让进程退出码非零。
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("MORTAR_WARNING_FAIL: " + label)

## 空房间内逐条验证落点窗口、爆圈分值与墙体遮挡。
func _run() -> void:
	_mortar = load("res://scene/chapter3/chapter3_mortar_shell.gd") as Script
	_shell = load("res://scene/chapter4/chapter4_shell.gd") as Script
	_room = Node2D.new()
	root.add_child(_room)
	current_scene = _room
	await physics_frame
	await _test_warning_window()
	await _test_blast_scoring()
	await _test_escape_direction()
	await _test_wall_cover()
	await _test_invalid_source()
	await _test_faction_split()
	_room.queue_free()
	await process_frame
	print("MORTAR_WARNING_CHECKS=%d FAILURES=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

## 真实炮弹节点 + 真实敌人来源；物理关掉，避免落点计时自行引爆。
func _make_shell(shell_script: Script, landing: Vector2, elapsed: float, team: String = "enemy") -> Node2D:
	var source: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	source.position = Vector2(-400, -400)
	_room.add_child(source)
	source.set_physics_process(false)
	source.remove_from_group(&"enemy")
	var shell: Node2D = shell_script.new() as Node2D
	shell.set("source", source)
	shell.set("start", landing + Vector2(0, -80))
	shell.set("landing", landing)
	shell.set("duration", 1.25)
	shell.set("blast_radius", 28.0)
	shell.set("damage", 2.0)
	if shell.get("attacker_team") != null:
		shell.set("attacker_team", team)
	_room.add_child(shell)
	shell.set_physics_process(false)
	shell.set("_elapsed", elapsed)
	return shell

## 剩余飞行时间超过预测窗口时不得提前触发避险。
func _test_warning_window() -> void:
	var shell: Node2D = _make_shell(_mortar, Vector2(100, 100), 0.0)
	_check(is_zero_approx(float(shell.call("ai_danger_at", Vector2(100, 100), Vector2.ZERO, 0.8))), "飞行剩 1.25 秒（>窗口 0.8）不构成危险")
	shell.set("_elapsed", 0.6)
	_check(float(shell.call("ai_danger_at", Vector2(100, 100), Vector2.ZERO, 0.8)) > 0.0, "飞行剩 0.65 秒进入预测窗口后构成危险")
	shell.queue_free()
	await process_frame
	await physics_frame

## 分值量级对齐 BombMarker 的 6.0：正对落点最高，圈边仍为正，圈外归零。
func _test_blast_scoring() -> void:
	var shell: Node2D = _make_shell(_mortar, Vector2(100, 100), 1.0)
	var center: float = float(shell.call("ai_danger_at", Vector2(100, 100), Vector2.ZERO, 0.8))
	var edge: float = float(shell.call("ai_danger_at", Vector2(127, 100), Vector2.ZERO, 0.8))
	var outside: float = float(shell.call("ai_danger_at", Vector2(140, 100), Vector2.ZERO, 0.8))
	_check(center > 5.9 and center <= 6.01, "正对落点给满 6.0 分（实际 %.2f）" % center)
	_check(edge > 0.0 and edge < 1.0, "圈边仍留小幅危险分（实际 %.2f）" % edge)
	_check(center > edge, "越靠近落点分越高（%.2f > %.2f）" % [center, edge])
	_check(is_zero_approx(outside), "爆圈外 40px 不构成危险（实际 %.2f）" % outside)
	## 预测位移把点带进爆圈时同样要计分，否则托管会朝落点方向躲。
	var predicted: float = float(shell.call("ai_danger_at", Vector2(135, 100), Vector2(-200.0, 0.0), 0.8))
	_check(predicted > 0.0, "按 0.25 秒位移预测进入爆圈时计分（实际 %.2f）" % predicted)
	shell.queue_free()
	await process_frame
	await physics_frame

## 逃逸方向背离落点；正好站在落点中心时没有方向。
func _test_escape_direction() -> void:
	var shell: Node2D = _make_shell(_mortar, Vector2(100, 100), 1.0)
	var away: Vector2 = shell.call("ai_escape_direction", Vector2(118, 100)) as Vector2
	_check(away.is_equal_approx(Vector2.RIGHT), "落点左侧的点向 +X 逃逸（实际 %s）" % str(away))
	_check((shell.call("ai_escape_direction", Vector2(100, 100)) as Vector2).is_zero_approx(), "站在落点正中时逃逸方向为零向量")
	shell.queue_free()
	await process_frame
	await physics_frame

## 墙体遮挡按真实射线（mask 1），与 _detonate 的伤害遮挡同口径。
func _test_wall_cover() -> void:
	var shell: Node2D = _make_shell(_mortar, Vector2(100, 100), 1.0)
	_check(float(shell.call("ai_danger_at", Vector2(112, 100), Vector2.ZERO, 0.8)) > 0.0, "无遮挡时圈内点构成危险")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.position = Vector2(106, 100)
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(2, 24)
	shape.shape = rectangle
	wall.add_child(shape)
	_room.add_child(wall)
	await physics_frame
	await physics_frame
	_check(is_zero_approx(float(shell.call("ai_danger_at", Vector2(112, 100), Vector2.ZERO, 0.8))), "墙体挡住落点到该点的射线后不再构成危险")
	wall.queue_free()
	shell.queue_free()
	await process_frame
	await physics_frame

## 来源已死亡或已释放时不再产生预警（_physics_process 同判据会 queue_free）。
func _test_invalid_source() -> void:
	var dead_shell: Node2D = _make_shell(_mortar, Vector2(100, 100), 1.0)
	var dead_source: Node = dead_shell.get("source") as Node
	dead_source.set("is_dead", true)
	_check(is_zero_approx(float(dead_shell.call("ai_danger_at", Vector2(100, 100), Vector2.ZERO, 0.8))), "来源已死亡时不再预警")
	dead_shell.queue_free()
	var freed_shell: Node2D = _make_shell(_mortar, Vector2(100, 100), 1.0)
	var freed_source: Node = freed_shell.get("source") as Node
	freed_source.queue_free()
	await process_frame
	await physics_frame
	_check(is_zero_approx(float(freed_shell.call("ai_danger_at", Vector2(100, 100), Vector2.ZERO, 0.8))), "来源已释放时不再预警")
	freed_shell.queue_free()
	await process_frame
	await physics_frame

## 我方炮弹不避险；同一颗弹改判敌方后恢复预警。
func _test_faction_split() -> void:
	var friendly: Node2D = _make_shell(_shell, Vector2(100, 100), 1.0, "support")
	_check(is_zero_approx(float(friendly.call("ai_danger_at", Vector2(100, 100), Vector2.ZERO, 0.8))), "我方炮弹恒为 0 危险")
	_check(is_zero_approx(float(friendly.call("ai_danger_at", Vector2(100, 100), Vector2.ZERO, 8.0))), "我方炮弹即使落点在脚下也不预警")
	friendly.queue_free()
	var hostile: Node2D = _make_shell(_shell, Vector2(100, 100), 1.0, "enemy")
	_check(float(hostile.call("ai_danger_at", Vector2(100, 100), Vector2.ZERO, 0.8)) > 5.9, "敌方炮弹沿用第三章落点预警（实际 %.2f）" % float(hostile.call("ai_danger_at", Vector2(100, 100), Vector2.ZERO, 0.8)))
	hostile.queue_free()
	await process_frame
	await physics_frame
