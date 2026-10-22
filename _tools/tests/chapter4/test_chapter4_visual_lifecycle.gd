## ===== Chapter-four related regressions; each named case retains its fixtures =====
extends SceneTree

## Source case: test_chapter4_gate_fx
## ===== Boss夺门/锁门标记：真实门状态、独立来源与暂停 =====
const case0_DOOR: Script = preload("res://scene/chapter4/chapter4_door.gd")
var case0_checks: int = 0 ## 总验证数。
var case0_failures: int = 0 ## 失败数。
class case0_Source:
	extends Node2D
	var is_dead: bool = false ## 模拟真实Boss生命周期。

## 延迟到自动加载完成后进入测试。
## 汇总所有失败，退出码不隐藏问题。
func case0_check(value: bool, label: String) -> void:
	case0_checks += 1
	if not value:
		case0_failures += 1
		push_error("GATE_FX_FAIL: " + label)

## 实际门组验证三秒/两秒标记、八叶宽度、中断、剩余来源与暂停。
func case0__run() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	var chen: case0_Source = case0_Source.new()
	var hoshi: case0_Source = case0_Source.new()
	room.add_child(chen)
	room.add_child(hoshi)
	for columns: int in [3, 8]:
		var door: Chapter4Door = case0_DOOR.new() as Chapter4Door
		door.door_columns = columns
		room.add_child(door)
		var fx: Node2D = door.get_node("BossGateFX") as Node2D
		var sprites: int = 0
		for child: Node in door.get_children():
			if child is AnimatedSprite2D:
				sprites += 1
		case0_check(sprites == columns and fx.z_index > 0, "all actual leaves preserved and markers drawn above")
		case0_check(not fx.visible and not fx.is_processing(), "idle door has no animated marker")
		door.support_progress = 7
		door.set_boss_warning(chen, 3.0)
		var state: Dictionary = door.gate_fx_state()
		case0_check(fx.visible and fx.is_processing() and state["warnings"].size() == 1, "warning starts persistent visual immediately")
		case0_check(state["warnings"][0]["duration"] == 3.0 and state["warnings"][0]["left"] == 3.0, "three second segmented countdown follows gate")
		var bracket: Rect2 = fx.call("bracket_rect")
		case0_check(bracket.size.x == float(columns) * 16.0 + 6.0, "bracket matches three/eight leaf width")
		var timer_center: Vector2 = fx.call("warning_timer_center")
		case0_check(timer_center.x - 9.0 > bracket.end.x and timer_center.y - 9.0 > -24.0 and 56.0 + timer_center.y - 9.0 > 0.0, "warning timer beside group fits north Blue5 canvas and avoids text")
		case0_check(bracket.position.y > -22.0 and bracket.end.y == 7.0, "brackets stay below existing label")
		door.advance_capture_locks(1.0)
		state = door.gate_fx_state()
		case0_check(state["warnings"][0]["left"] == 2.0 and state["warnings"][0]["duration"] == 3.0, "elapsed countdown preserves original arc total")
		door.set_boss_warning(hoshi, 2.0)
		door.lock_capture(hoshi, 8.0)
		state = door.gate_fx_state()
		case0_check(state["warnings"].size() == 2 and state["locks"].size() == 1, "independent overlapping warning/lock sources")
		case0_check(state["warnings"][1]["duration"] == 2.0, "two second warning uses two segments")
		case0_check((fx.get("_locks") as Array).size() == 1 and door.capture_is_locked(), "green lock synchronized with actual capture lock")
		case0_check(door.accept_support(100 + columns) and door.support_progress == 7, "visual additions preserve locked support counter behavior")
		door.cancel_boss_effects(chen)
		state = door.gate_fx_state()
		case0_check(state["warnings"].size() == 1 and state["warnings"][0]["source_id"] == hoshi.get_instance_id() and fx.visible, "cancel only own warning and retain other source")
		door.lock_capture(chen, 3.0)
		door.cancel_boss_effects(hoshi)
		state = door.gate_fx_state()
		case0_check(state["warnings"].is_empty() and state["locks"].size() == 1 and fx.visible, "cancel own lock retains other source lock")
		door.advance_capture_locks(1.0)
		state = door.gate_fx_state()
		case0_check(state["locks"][0]["left"] == 2.0 and state["locks"][0]["duration"] == 3.0, "remaining green lock ring matches gameplay timer")
		door.lock_capture(chen, 5.0)
		state = door.gate_fx_state()
		case0_check(state["locks"].size() == 1 and state["locks"][0]["left"] == 5.0 and state["locks"][0]["duration"] == 5.0, "repeat own lock extends single visual timer")
		await process_frame
		paused = true
		var pulse: float = float(fx.get("_pulse"))
		await create_timer(0.04, true).timeout
		case0_check(is_equal_approx(float(fx.get("_pulse")), pulse) and door.gate_fx_state()["locks"][0]["left"] == 5.0, "UI pause freezes pulse and existing skill clocks")
		paused = false
		door.advance_capture_locks(5.01)
		case0_check(not fx.visible and not fx.is_processing() and door.gate_fx_state()["locks"].is_empty(), "expiry clears visual immediately")
		door.set_boss_warning(chen, 3.0)
		door.lock_capture(chen, 8.0)
		chen.is_dead = true
		door.refresh_visual()
		case0_check(not fx.visible and door.gate_fx_state()["warnings"].is_empty() and door.gate_fx_state()["locks"].is_empty(), "dead source disappears immediately on refresh")
		door.cancel_boss_effects(chen)
		chen.is_dead = false
		door.set_boss_warning(hoshi, 2.0)
		door.advance_capture_locks(2.01)
		case0_check(not fx.visible and door.support_progress == 7, "warning expiry does not alter ownership/capture progress")
		door.queue_free()
		await process_frame
	room.queue_free()
	await process_frame
	print("GATE_FX_RESULT checks=%d failures=%d" % [case0_checks, case0_failures])

## Source case: test_chapter4_skill_flash
## ===== 斩杀刀线与荆棘闪光：命中快照、来源取消及有限寿命 =====
const case1_FX: Script = preload("res://scene/chapter4/chapter4_skill_flash.gd")
var case1_checks: int = 0
var case1_failures: int = 0
class case1_Source:
	extends Node2D
	var is_dead: bool = false

## 自动加载完成后建立没有战斗替代伤害的视觉夹具。
## 保存失败信息并给出可靠退出码。
func case1__check(value: bool, label: String) -> void:
	case1_checks += 1
	if not value:
		case1_failures += 1
		push_error("SKILL_FLASH_FAIL " + label)

## 构建不同目标的真实视觉节点，验证来源与固定命中位置。
func case1__run() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	var source: case1_Source = case1_Source.new()
	source.position = Vector2(120, 80)
	room.add_child(source)
	var points: Array[Vector2] = [Vector2(200, 80), Vector2(216, 96), Vector2(190, 105)]
	var facings: Array[Vector2] = [Vector2.LEFT, Vector2.UP, Vector2.RIGHT]
	var execution: Node2D = case1_FX.spawn(source, &"execution", points, facings)
	execution.set_process(false)
	case1__check(execution.is_in_group(&"chapter4_boss_skill_fx") and not execution.is_in_group(&"chapter4_boss_effect"), "visual cannot enter damaging contact group")
	case1__check(execution.call("belongs_to", source), "source identity permits exact skill cancellation")
	case1__check((execution.get("endpoints") as Array).size() == 3, "each executed soldier has a separate knife line")
	for index: int in range(points.size()):
		case1__check(execution.to_global(execution.get("endpoints")[index]).is_equal_approx(points[index]), "actual hit position retained")
	for index: int in range(points.size()):
		case1__check(execution.to_global(execution.call("afterimage_position", index)).is_equal_approx(points[index] - facings[index] * 16.0), "Chen afterimage is behind the actual target facing")
	source.position = Vector2(140, 140)
	case1__check(execution.global_position == Vector2(120, 80), "released origin does not follow caster")
	execution.set("age", 0.03)
	var early: Vector2 = execution.call("line_span")
	execution.set("age", 0.12)
	var late: Vector2 = execution.call("line_span")
	case1__check(early.x == 0.0 and early.y > 0.0 and early.y < 1.0 and late.x > 0.0 and late.y == 1.0, "knife grows then erases spatially")
	var thorn_points: Array[Vector2] = [Vector2(160, 170)]
	var thorns: Node2D = case1_FX.spawn(source, &"thorns", thorn_points)
	thorns.set_process(false)
	case1__check(thorns.get("kind") == &"thorns" and thorns.get("lifetime") == 0.26, "reflection has short independent visual lifetime")
	thorns.call("step", 0.27)
	case1__check(thorns.is_queued_for_deletion(), "reflection expires without retaining targets")
	source.is_dead = true
	execution.call("step", 0.0)
	case1__check(execution.is_queued_for_deletion(), "caster death cancels pending visuals")
	await process_frame
	source.is_dead = false
	var detached: Node2D = case1_FX.spawn(source, &"execution", points)
	detached.set_process(false)
	source.queue_free()
	await process_frame
	detached.call("step", 0.0)
	case1__check(detached.is_queued_for_deletion(), "freed caster never leaves a stale visual")
	room.queue_free()
	await process_frame
	print("SKILL_FLASH_RESULT checks=%d failures=%d" % [case1_checks, case1_failures])

## Source case: test_chapter4_slash_fx
## ===== 月牙斩光与隐藏房轻雨生命周期回归 =====
const case2_FX: Script = preload("res://scene/chapter4/chapter4_slash_fx.gd")
const case2_RAIN: Script = preload("res://scene/chapter4/chapter4_rain.gd")
var case2_checks: int = 0 ## 验证数量。
var case2_failures: int = 0 ## 非零失败退出。
class case2_FakeStatus:
	extends RefCounted
	var stunned: bool = false ## 可控中断状态。
	## 模拟公共眩晕接口。
	func is_stunned() -> bool:
		return stunned
class case2_FakeActor:
	extends Node2D
	var is_dead: bool = false ## 可控死亡状态。
	var suppressed: bool = false ## 可控禁攻。
	var status: case2_FakeStatus = case2_FakeStatus.new() ## 模拟Enemy状态。
	## 模拟公共禁攻接口。
	func is_attack_suppressed() -> bool:
		return suppressed
## 延迟到树初始化后验证。
## 每项独立记录失败。
func case2_check(value: bool, label: String) -> void:
	case2_checks += 1
	if not value:
		case2_failures += 1
		push_error("SLASH_RAIN_FAIL: " + label)
## 验证视觉空间进退、固定原点、生命周期和保存场景挂接。
func case2__run() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	var actor: case2_FakeActor = case2_FakeActor.new()
	room.add_child(actor)
	actor.position = Vector2(100.0, 100.0)
	var fx: Node2D = case2_FX.spawn(actor, Vector2.LEFT, 96.0, case2_FX.SILVER, 0.36)
	fx.set_process(false)
	case2_check(fx.get_parent() == room and fx.global_position == actor.global_position, "effect anchored at actual hit in room")
	actor.position += Vector2(20.0, 30.0)
	case2_check(fx.global_position == Vector2(100.0, 100.0), "moving source does not drag released slash")
	case2_check(fx.get("_direction") == Vector2.LEFT and is_equal_approx(float(fx.get("_radius")), 96.0), "direction and radius retained")
	var thrust: Node2D = case2_FX.spawn_thrust(actor, Vector2.UP, 64.0)
	thrust.set_process(false)
	case2_check(thrust.get("_direction") == Vector2.UP and thrust.get("_thrust_length") == 64.0, "dash blade follows actual cardinal direction")
	thrust.queue_free()
	var early: Vector2 = fx.call("angular_span", 0.15)
	var middle: Vector2 = fx.call("angular_span", 0.50)
	var late: Vector2 = fx.call("angular_span", 0.90)
	case2_check(early.x == 0.0 and early.y > 0.0 and early.y < 0.5, "only angular head expands initially")
	case2_check(middle.x > 0.0 and middle.y < 1.0, "head expands while tail erases")
	case2_check(late.y == 1.0 and late.x > middle.x and late.y - late.x < middle.y - middle.x, "late tail spatially erases crescent")
	case2_check(fx.call("angular_span", 1.0) == Vector2.ONE, "complete spatial erasure")
	for index: int in range(1, 100):
		fx.set("_elapsed", float(index) * 0.0035)
		fx.queue_redraw()
		await process_frame
	for progress: float in [0.98, 0.995]:
		fx.set("_elapsed", progress * 0.36)
		fx.queue_redraw()
		await process_frame
	actor.status.stunned = true
	case2_check(bool(fx.call("source_cancelled")), "stun cancels slash")
	actor.status.stunned = false
	actor.suppressed = true
	case2_check(bool(fx.call("source_cancelled")), "suppression cancels slash")
	actor.suppressed = false
	actor.is_dead = true
	fx.call("_process", 0.01)
	case2_check(fx.is_queued_for_deletion(), "death queues slash deletion")
	await process_frame
	actor.is_dead = false
	var timed: Node2D = case2_FX.spawn(actor, Vector2.RIGHT, 64.0, case2_FX.BLUE_WHITE, 0.06)
	timed.call("_process", 0.07)
	case2_check(timed.is_queued_for_deletion(), "finite duration releases slash")
	var rain: Node2D = case2_RAIN.new() as Node2D
	room.add_child(rain)
	rain.set_process(false)
	for index: int in range(600):
		rain.call("_process", 1.0 / 60.0)
		var bounds: Rect2 = rain.get("room_rect")
		var valid: bool = true
		for drop: Vector3 in rain.get("_drops"):
			valid = valid and bounds.has_point(Vector2(drop.x, drop.y))
		if not valid:
			case2_check(false, "all rain positions remain inside room")
			break
	case2_check((rain.get("_drops") as Array).size() == 58 and (rain.get("_rings") as Array).size() <= 4, "bounded rain density and ring count")
	var saved: PackedScene = load("res://scene/chapter4/chapter4_hidden.tscn") as PackedScene
	var hidden: Node = saved.instantiate()
	case2_check(hidden.get_node_or_null("Rain") != null and hidden.get_node("Rain").get_script() == case2_RAIN, "hidden saved scene owns Rain script")
	hidden.free()
	room.queue_free()
	await process_frame
	print("SLASH_RAIN_RESULT checks=%d failures=%d" % [case2_checks, case2_failures])

## Run all related cases after autoload initialization.
func _initialize() -> void:
	_run_cases.call_deferred()

## Aggregate case failures without discarding individual diagnostics.
func _run_cases() -> void:
	await case0__run()
	await case1__run()
	await case2__run()
	var total_failures: int = case0_failures + case1_failures + case2_failures
	print("TEST_CHAPTER4_VISUAL_LIFECYCLE_RESULT failures=%d" % total_failures)
	quit(0 if total_failures == 0 else 1)
