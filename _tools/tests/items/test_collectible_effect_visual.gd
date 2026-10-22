## =============================================================================
## test_collectible_effect_visual.gd — C034–C036 藏品纯视觉特效回归
## =============================================================================
## 用法：godot --headless --path . --script res://_tools/tests/items/test_collectible_effect_visual.gd
## 只 load() 视觉脚本本身，宿主用运行时 GDScript 伪造（与 collectible_effect.gd 同名字段），
## 不静态引用 Player / Enemy / CollectibleCatalog，避免 --script 入口在 autoload 前提前编译整条依赖链。
## 覆盖：自动绑定宿主、字段只读、不消耗全局随机数、不改时间缩放、无碰撞/声音/分组、暂停停表、
## 余烬上升与上限、引信加速、魔剑尾迹朝向、一次性特效的半径限制/坐标/自动释放、宿主释放连带清理。
## =============================================================================
extends "res://_tools/tests/support/test_harness.gd"

const VISUAL_PATH: String = "res://scene/items/collectible_effect_visual.gd"
const HOST_SOURCE: String = "extends Node2D\nvar kind: String = \"burn\"\nvar target_ref: WeakRef = null\nvar source_ref: WeakRef = null\nvar left: float = 3.0\nvar tick_left: float = 1.0\nvar launched: bool = false\nvar settled: bool = false\n"

var visual_script: Script = null ## 被测视觉脚本。
var host_script: GDScript = null ## 运行时伪造的宿主脚本。

## 延迟到场景树就绪。
func _initialize() -> void:
	call_deferred("_run")

## 单项断言。
## 生成一个伪造宿主并加入 parent。
func make_host(parent: Node, kind: String, at: Vector2, left: float) -> Node2D:
	var host: Node2D = host_script.new() as Node2D
	host.set("kind", kind)
	host.set("left", left)
	host.position = at
	host.z_index = 8
	parent.add_child(host)
	return host

## 给宿主挂上视觉子节点（与集成方式一致：add_child 后 _ready 自动取父节点）。
func attach(host: Node2D) -> Node2D:
	var visual: Node2D = visual_script.new() as Node2D
	host.add_child(visual)
	return visual

## 宿主可被视觉读取的全部逻辑字段快照。
func snapshot(host: Node2D) -> Array:
	return [host.get("kind"), host.get("left"), host.get("tick_left"), host.get("launched"), host.get("settled"), host.get("target_ref"), host.get("source_ref"), host.position]

## 递归检查是否混入了碰撞、声音或计时器等非视觉节点。
func has_non_visual(node: Node) -> bool:
	for child: Node in node.get_children():
		if child is CollisionObject2D or child is AudioStreamPlayer or child is AudioStreamPlayer2D or child is Timer or has_non_visual(child):
			return true
	return false

## 全部回归。
func _run() -> void:
	visual_script = load(VISUAL_PATH) as Script
	check(visual_script != null and visual_script.can_instantiate(), "visual script compiles")
	if visual_script == null:
		quit(1)
		return
	host_script = GDScript.new()
	host_script.source_code = HOST_SOURCE
	check(host_script.reload() == OK, "fake host script compiles")
	var room: Node2D = Node2D.new()
	room.name = "Room"
	root.add_child(room)
	seed(20261015)
	var expected_random: float = randf()
	seed(20261015)
	var time_scale_before: float = Engine.time_scale

	## —— 常驻：自动绑定宿主 ——
	var burn_host: Node2D = make_host(room, "burn", Vector2(40.0, 80.0), 3.0)
	var mine_host: Node2D = make_host(room, "mine", Vector2(110.0, 80.0), 2.0)
	var sword_host: Node2D = make_host(room, "sword", Vector2(180.0, 60.0), 5.0)
	var burn: Node2D = attach(burn_host)
	var mine: Node2D = attach(mine_host)
	var sword: Node2D = attach(sword_host)
	await process_frame
	check(burn.get("host") == burn_host and mine.get("host") == mine_host and sword.get("host") == sword_host, "visual binds parent as host")
	var burn_before: Array = snapshot(burn_host)
	var mine_before: Array = snapshot(mine_host)
	for visual: Node2D in [burn, mine, sword]:
		visual.set_process(false)
	for _step: int in range(90):
		burn.call("advance", 1.0 / 60.0)
		mine.call("advance", 1.0 / 60.0)
		sword.call("advance", 1.0 / 60.0)
	check(snapshot(burn_host) == burn_before, "burn host fields untouched")
	check(snapshot(mine_host) == mine_before, "mine host fields untouched")

	## —— 燃烧：余烬上升且有上限 ——
	var embers: Array = burn.get("embers")
	check(embers.size() > 0 and embers.size() <= 24, "burn embers spawned within cap (%d)" % embers.size())
	var rising: bool = true
	for ember: Dictionary in embers:
		rising = rising and (ember["v"] as Vector2).y < 0.0 and (ember["p"] as Vector2).y < burn_host.global_position.y
	check(rising, "embers rise above the burning target")
	burn_host.set("left", 0.2)
	check(float(burn.call("burn_intensity")) < 1.0, "burn weakens near expiry")

	## —— 地雷：引信越来越快 ——
	check(is_equal_approx(float(mine.get("fuse_total")), 2.0), "fuse length captured from host")
	var slow: float = float(mine.call("fuse_period"))
	mine_host.set("left", 0.2)
	mine.call("advance", 1.0 / 60.0)
	var fast: float = float(mine.call("fuse_period"))
	check(fast < slow and fast < 0.15, "fuse blinks faster near detonation (%.3f -> %.3f)" % [slow, fast])
	mine_host.set("left", 2.0)

	## —— 魔剑：悬浮指向目标，追击时朝运动方向并留尾迹 ——
	check((sword.get("trail") as Array).is_empty(), "hovering sword has no chase trail")
	check((sword.get("heading") as Vector2).dot(Vector2(-14.0, 20.0).normalized()) > 0.99, "hovering blade points at target")
	var sword_left: float = float(sword_host.get("left"))
	sword_host.set("launched", true)
	for _step: int in range(20):
		sword_host.position += Vector2(3.0, 1.0)
		sword.call("advance", 1.0 / 60.0)
	var trail: Array = sword.get("trail")
	check(trail.size() > 0 and trail.size() <= 10, "launched sword leaves bounded trail (%d)" % trail.size())
	check((sword.get("heading") as Vector2).dot(Vector2(3.0, 1.0).normalized()) > 0.99, "blade follows chase direction")
	check(float(sword_host.get("left")) == sword_left and sword_host.get("settled") == false, "sword host left/settled untouched")

	## —— 纯视觉约束 ——
	check(is_equal_approx(randf(), expected_random), "global RNG not consumed by visuals")
	check(Engine.time_scale == time_scale_before, "Engine.time_scale untouched")
	for visual: Node2D in [burn, mine, sword]:
		check(not has_non_visual(visual) and visual.get_child_count() == 0, "visual has no extra nodes")
		check(visual.get_groups().is_empty(), "visual joins no gameplay groups")

	## —— 暂停时停表 ——
	burn.set_process(true)
	paused = true
	var paused_age: float = float(burn.get("age"))
	await process_frame
	await process_frame
	await process_frame
	check(float(burn.get("age")) == paused_age, "visual clock stops while paused")
	paused = false
	await process_frame
	await process_frame
	check(float(burn.get("age")) > paused_age, "visual clock resumes")

	## —— 一次性特效 ——
	var before_count: int = room.get_child_count()
	visual_script.call("spawn_burst", room, Vector2(50.0, 60.0), "mine", 500.0)
	visual_script.call("spawn_burst", room, Vector2(70.0, 60.0), "sword")
	visual_script.call("spawn_burst", room, Vector2(90.0, 60.0), "unknown_kind", 20.0)
	visual_script.call("spawn_burst", null, Vector2.ZERO, "burn", 32.0)
	check(room.get_child_count() == before_count + 3, "three bursts spawned, null parent ignored")
	var bursts: Array[Node2D] = []
	for i: int in range(3):
		bursts.append(room.get_child(before_count + i) as Node2D)
	check(bursts[0].get_script() == visual_script and bursts[0].get("burst_kind") == "mine", "mine burst created")
	check(float(bursts[0].get("burst_radius")) == 128.0, "burst radius is clamped visual-only")
	check(float(bursts[1].get("burst_radius")) == 32.0, "default burst radius 32")
	check(bursts[2].get("burst_kind") == "burn", "unknown kind falls back to burn")
	check(bursts[0].global_position == Vector2(50.0, 60.0), "burst placed at world position")
	for burst: Node2D in bursts:
		check(burst.get("host") == null and not has_non_visual(burst) and burst.get_child_count() == 0, "burst is visual only")
	await create_timer(0.9).timeout
	var all_gone: bool = true
	for burst: Node2D in bursts:
		all_gone = all_gone and not is_instance_valid(burst)
	check(all_gone, "bursts free themselves after their short life")

	## —— 宿主释放连带清理 ——
	burn_host.queue_free()
	await process_frame
	check(not is_instance_valid(burn), "visual freed with host")

	room.queue_free()
	print("COLLECTIBLE_VISUAL checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
