## ===== 验证 DevMenu 的"无敌"是全员无敌（用户要求）=====
## 覆盖：开关一次打满全队 → 全队免伤 → 换房后新队员节点仍旧免伤 → 关掉后恢复真实受伤。
## 运行: godot --headless --path . --script res://_tools/diagnostics/probe_dev_invincible.gd
extends SceneTree

var _checks: int = 0
var _failures: int = 0

func _initialize() -> void:
	_run.call_deferred()

func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("DEV_INVINCIBLE_FAIL " + label)

func _members() -> Array[Node]:
	var result: Array[Node] = []
	for node: Node in get_nodes_in_group(&"player"):
		result.append(node)
	return result

func _all_flagged(flag: bool) -> bool:
	var members: Array[Node] = _members()
	if members.is_empty():
		return false
	for member: Node in members:
		if bool(member.get("dev_invincible")) != flag:
			return false
	return true

## 真刀真枪扣血：无敌时血量必须不动。
func _survives_damage() -> bool:
	for member: Node in _members():
		var before: float = float(member.get("current_hp"))
		member.call("take_damage", 2.0, &"direct")
		if not is_equal_approx(float(member.get("current_hp")), before):
			return false
	return true

## 对照：关掉无敌后同一发伤害必须真的掉血（证明上面不是"没打中"的假阳性）。
func _takes_damage() -> bool:
	for member: Node in _members():
		member.set("is_invincible", false)
		member.set("invincible_time_left", 0.0)
		member.set("is_downed", false)
		var before: float = float(member.get("current_hp"))
		member.call("take_damage", 1.0, &"direct")
		if float(member.get("current_hp")) >= before:
			return false
	return true

func _load_room(path: String) -> void:
	change_scene_to_file(path)
	await scene_changed
	for index: int in range(14):
		await process_frame
		await physics_frame

func _run() -> void:
	await process_frame
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	state.set("w_bomb_unlocked", true)
	var menu: Node = root.get_node("DevMenu")
	await _load_room("res://scene/chapter3/chapter3_watchtower.tscn")
	var squad_size: int = _members().size()
	_check(squad_size == 3, "第三章队伍有三人（实际 %d）" % squad_size)

	menu.call("_toggle_invincible")
	_check(_all_flagged(true), "开一次无敌后三名队员都带上标记")
	_check(_survives_damage(), "三名队员都免伤（每人各挨一发 2 点）")

	## 换房：队员节点会重建，标记必须由 DevMenu 重新补上（node_added 钩子）。
	await _load_room("res://scene/chapter3/chapter3_canyon.tscn")
	_check(_members().size() == 3 and _all_flagged(true), "换房后新队员节点仍是无敌")
	_check(_survives_damage(), "换房后仍然全队免伤")

	## 训练场同样走同一套 autoload 与角色场景。
	await _load_room("res://scene/squad_test.tscn")
	_check(not _members().is_empty() and _all_flagged(true), "训练场队员同样无敌")
	_check(_survives_damage(), "训练场队员免伤")

	menu.call("_toggle_invincible")
	_check(_all_flagged(false), "再按一次无敌后全队标记清空")
	_check(_takes_damage(), "关掉无敌后真实扣除血量（对照组）")

	print("DEV_INVINCIBLE_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	current_scene.queue_free()
	await process_frame
	quit(1 if _failures > 0 else 0)
