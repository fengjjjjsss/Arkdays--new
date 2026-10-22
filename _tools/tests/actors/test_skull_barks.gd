extends "res://_tools/tests/support/test_harness.gd"

var barks: Node = null
var skull: Node2D = null
var members: Array[Node2D] = []

## 延迟等待autoload与真实角色场景就绪。
func _initialize() -> void:
	call_deferred("_run")

## 检查实际可见字幕与事件过滤。
## 重绑清除冷却与字幕，保持真实信号链。
func _reset() -> void:
	barks.call("bind_members", members)
	barks.call("set_enabled", true)
	for state: Dictionary in (barks.get("_states") as Dictionary).values():
		state["cooldown"] = 0.0

## 读取角色当前可见字幕。
func _caption(member: Node2D) -> String:
	var state: Dictionary = (barks.get("_states") as Dictionary)[member.get_instance_id()]
	var label: Label = state["label"] as Label
	return label.text if label.visible else ""

## 在真实三人训练场验证共同事件、四句专属及天降起手。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	change_scene_to_file("res://scene/skull_squad_test.tscn")
	await scene_changed
	await process_frame
	current_scene.set_physics_process(false)
	for ai: Node in current_scene.get("_ais"):
		ai.set_physics_process(false)
	var roster: Array = current_scene.get("members")
	skull = roster[2] as Node2D
	var w: Node2D = roster[0] as Node2D
	members.assign([skull, w])
	for actor: Node in roster:
		actor.set_physics_process(false)
	barks = load("res://scene/squad/squad_barks.gd").new() as Node
	current_scene.add_child(barks)
	barks.set_process(false)
	barks.set("common_bark_chance", 1.0)
	barks.set("pickup_bark_chance", 1.0)
	barks.set("explosion_bark_chance", 1.0)
	_reset()
	w.set("shield_cells", 0)
	w.set("is_invincible", false)
	w.call("take_damage", 0.5)
	barks.call("_process", 0.01)
	_check(_caption(skull) == "小心些", "队友实际受伤触发碎骨共同关切")
	_reset()
	skull.set("is_rescuing", true)
	barks.call("_process", 0.01)
	_check(_caption(skull) == "我来救援", "碎骨救援起手共同字幕")
	skull.set("is_rescuing", false)
	_reset()
	skull.emit_signal("member_revived", skull)
	barks.call("_process", 0.01)
	_check(_caption(skull) == "干得漂亮", "碎骨复活信号共同回应")
	_reset()
	skull.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	_check(_caption(skull) == "这一次，我不会退后。", "碎骨强化拾取即时专属字幕")
	_reset()
	skull.call("apply_pickup", load("res://resources/pickups/pickup_rapid.tres"))
	barks.call("_process", 0.01)
	_check(_caption(skull) == "整合运动，继续前进。", "碎骨速射事件使用专属")
	_reset()
	skull.call("apply_pickup", load("res://resources/pickups/pickup_pierce.tres"))
	barks.call("_process", 0.01)
	_check(_caption(skull) == "仇恨滋生仇恨......", "碎骨穿甲事件使用用户台词")
	var enemy: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	current_scene.add_child(enemy)
	enemy.position = Vector2(400, 80)
	enemy.set_physics_process(false)
	_reset()
	skull.set("_grenade_cast_left", 0.4)
	barks.call("_process", 0.01)
	_check(_caption(skull) in ["等着我，米莎", "仇恨滋生仇恨......", "这一次，我不会退后。", "整合运动，继续前进。"], "自动天降抬炮触发专属进攻字幕")
	var seen: Dictionary = {}
	for index: int in range(400):
		seen[str(barks.call("_attack_line", skull, index))] = true
	_check(seen.size() == 4 and seen.has("等着我，米莎"), "四句专属全部可选，包含米莎台词")
	skull.set("_grenade_cast_left", 0.0)
	_reset()
	barks.call("_watch_enemies")
	enemy.call("_take_damage", 999.0, skull, &"explosion", true)
	enemy.queue_free()
	await process_frame
	barks.call("_process", 0.01)
	_check(_caption(skull) == "仇恨滋生仇恨......", "实际榴弹击杀不串用W台词")
	barks.call("set_enabled", false)
	_check(_caption(skull).is_empty(), "战后禁用清理字幕")
	current_scene.queue_free()
	await process_frame
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	OS.delay_msec(250)
	await process_frame
	print("SKULL_BARKS_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)
