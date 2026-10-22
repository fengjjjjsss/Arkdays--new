extends SceneTree

## ===== 实际角色头顶字幕、攻击触发与危险权重专项 =====
var failures: int = 0

## 等待autoload就绪后复用双人奖励房。
func _initialize() -> void:
	call_deferred("_run")

## 只在失败时输出错误，不把抽样结果当作实战通关。
func _check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error("KINGSLAYER_BARKS_FAIL: " + message)

## 冷却与攻击边沿使用实际角色字段，读取实际可见字幕。
func _attack(barks: Node, king: Node2D) -> String:
	king.set("_attack_elapsed", -1.0)
	barks.call("_process", 0.001)
	king.set("_attack_elapsed", 0.0)
	barks.call("_process", 0.001)
	var state: Dictionary = (barks.get("_states") as Dictionary)[king.get_instance_id()]
	return str((state["label"] as Label).text) if (state["label"] as Label).visible else ""

## 复用真实角色和爆炸预警，按固定种子验证可见结果与冷却。
func _run() -> void:
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	change_scene_to_file("res://scene/floor1/floor1_reward.tscn")
	await scene_changed
	for index: int in range(10):
		await process_frame
	var room: Node = current_scene
	var manager: Node = room.get_node("MainlineSquad")
	manager.set_physics_process(false)
	(manager.get("_dialogue") as Node).set_process(false)
	for member: Node in manager.get("members"):
		member.set_physics_process(false)
	for ai: Node in manager.get("_ais"):
		ai.set_physics_process(false)
	manager.set("cinematic", false)
	var king: Node2D = manager.get("members")[1] as Node2D
	var barks: Node = manager.get("_barks")
	barks.set_process(false)
	var members: Array[Node2D] = [king]
	barks.call("bind_members", members)
	barks.call("set_enabled", true)
	var rng: RandomNumberGenerator = barks.get("_rng") as RandomNumberGenerator
	rng.seed = 20261004
	var state: Dictionary = (barks.get("_states") as Dictionary)[king.get_instance_id()]
	var enemy: Node2D = load("res://resources/enemies/reunion/enemy_reunion_rioter_elite.tscn").instantiate() as Node2D
	room.add_child(enemy)
	enemy.position = Vector2(400, 90)
	enemy.set_physics_process(false)
	state["cooldown"] = 0.0
	barks.set("_global_cooldown", 8.0)
	_check(_attack(barks, king).is_empty() and float(state["flavor_left"]) == 0.0, "全局冷却中未播攻击台词不占用44秒等待")
	barks.call("_process", 8.01)
	_check(not _attack(barks, king).is_empty() and float(state["flavor_left"]) == 44.0, "冷却结束后的下一次攻击实际显示台词并开始等待")
	var counts: Dictionary = {"哭泣吧，那是你的遗言": 0, "怨恨吧": 0, "我将杀死冠冕": 0}
	for index: int in range(1000):
		barks.call("_process", 44.01)
		var line: String = _attack(barks, king)
		if counts.has(line):
			counts[line] = int(counts[line]) + 1
		else:
			_check(false, "正常攻击应显示弑君者专属进攻字幕")
	_check(int(counts["哭泣吧，那是你的遗言"]) > 250 and int(counts["哭泣吧，那是你的遗言"]) < 450 and int(counts["怨恨吧"]) > 250 and int(counts["怨恨吧"]) < 450 and int(counts["我将杀死冠冕"]) > 250 and int(counts["我将杀死冠冕"]) < 450, "三个专属进攻字幕实际出现且概率近似均等")
	king.set("_attack_elapsed", -1.0)
	var bomb: Node2D = load("res://scene/effects/bomb_marker.gd").new() as Node2D
	room.add_child(bomb)
	bomb.set_process(false)
	bomb.global_position = king.global_position
	bomb.set("_timer", 0.5)
	var warnings: int = 0
	for index: int in range(1000):
		state["danger"] = false
		state["warning_left"] = 0.0
		state["cooldown"] = 0.0
		state["life"] = 0.0
		state["pending"] = ""
		state["priority"] = 0
		barks.set("_sense_left", 0.0)
		barks.set("_global_cooldown", 0.0)
		barks.call("_process", 0.001)
		if (state["label"] as Label).visible:
			warnings += 1
	_check(warnings > 100 and warnings < 300, "真实爆炸遇险边沿只约20%显示警告")
	barks.set("kingslayer_warning_chance", 1.0)
	state["danger"] = false
	state["warning_left"] = 0.0
	barks.set("_sense_left", 0.0)
	barks.set("_global_cooldown", 0.0)
	barks.call("_process", 0.001)
	_check(str((state["label"] as Label).text) == "危险，闪开！" and float(state["warning_left"]) == 32.0, "警告显示后启动32秒重复间隔")
	state["danger"] = false
	barks.set("_sense_left", 0.0)
	barks.call("_process", 8.01)
	_check(not (state["label"] as Label).visible and str(state["pending"]).is_empty(), "8秒后再次遇险不会重复警告")
	state["danger"] = false
	barks.set("_sense_left", 0.0)
	barks.call("_process", 24.01)
	_check((state["label"] as Label).visible and str((state["label"] as Label).text) == "危险，闪开！", "32秒后保留真实危险警告")
	print("KINGSLAYER_BARKS_SAMPLES: attacks=%s warnings=%d/1000" % [counts, warnings])
	barks.call("set_enabled", false)
	room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.3).timeout
	print("KINGSLAYER_BARKS_%s: failures=%d" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)
