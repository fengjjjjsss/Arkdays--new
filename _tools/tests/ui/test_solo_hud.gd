## ===== 单人房HUD与行军形态：W入队前的头像、技能格，前三层不显示行军形态 =====
extends SceneTree

const ROOM_PATH: String = "res://scene/floor1/floor1_1.tscn" ## 第一层普通单人战斗房。

var _checks: int = 0 ## 已执行断言数。
var _failures: int = 0 ## 失败断言数。

## 等autoload就绪后再运行。
func _initialize() -> void:
	_run.call_deferred()

## 记录失败但继续后续断言。
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("SOLO_HUD_FAIL: " + label)

## 统计当前显示的实心技能格。
func _filled_cells(cells: Control, filled: Texture2D) -> int:
	var count: int = 0
	for child: Node in cells.get_children():
		var icon: TextureRect = child as TextureRect
		if icon.visible and icon.texture == filled:
			count += 1
	return count

## 用真实第一层房间核对惊喜I前后的HUD。
func _test_solo_room() -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("w_bomb_unlocked", false)
	change_scene_to_file(ROOM_PATH)
	for frame: int in range(6):
		await process_frame
	var room: Node = current_scene
	var ui: Node = room.get_node("UI")
	var hud: Control = ui.get("_hud") as Control
	var portrait: Control = hud.get_node("SoloPortrait") as Control
	var cells: Control = hud.get_node("SoloSkillCharges") as Control
	var hearts: Control = hud.get_node("Hearts") as Control
	_check(room.get_node_or_null("MainlineSquad") == null, "第一层普通房没有队伍节点")
	_check(portrait.visible and (portrait as TextureRect).texture != null, "单人房显示W头像")
	_check(not cells.visible, "未获得惊喜I不显示技能格")
	_check(hearts.position.x >= portrait.position.x + portrait.size.x, "生命不压在头像上")
	state.set("w_bomb_unlocked", true)
	await process_frame
	await process_frame
	var capacity: int = int(state.call("get_skill_capacity", "w"))
	var player: Node = room.get_node("Player")
	player.set("bomb_cells", 1)
	await process_frame
	await process_frame
	_check(cells.visible and cells.get_child_count() == capacity, "获得惊喜I后立刻显示全部技能格（%d）" % cells.get_child_count())
	_check(_filled_cells(cells, ui.get("_solo_cell_on") as Texture2D) == 1, "实心格等于当前储能")
	room.queue_free()
	await process_frame
	state.set("w_bomb_unlocked", false)

## 行军形态只在有我方小兵的第四、五层显示；前三层借用第四层目录的商店按原楼层算。
func _test_march_order_label() -> void:
	var squad: Node = load("res://scene/squad/mainline_squad.gd").new() as Node
	for map_name: String in ["floor1_4", "floor2_street", "chapter3_sandridge", "floor2_shop", "chapter3_shop"]:
		squad.set("_map_name", map_name)
		_check(not bool(squad.call("_shows_march_order")), map_name + " 不显示行军形态")
	for map_name: String in ["chapter4_normal_1", "chapter4_shop_floor4", "chapter5_hard_1"]:
		squad.set("_map_name", map_name)
		_check(bool(squad.call("_shows_march_order")), map_name + " 显示行军形态")
	squad.free()

## 依次运行并输出统一标记。
func _run() -> void:
	await process_frame
	await _test_solo_room()
	_test_march_order_label()
	var audio: Node = root.get_node_or_null("AudioManager")
	if audio != null and audio.has_method("stop_bgm"):
		audio.call("stop_bgm")
	await process_frame
	print("SOLO_HUD_PASS: checks=%d failures=%d" % [_checks, _failures] if _failures == 0 else "SOLO_HUD_FAIL: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
