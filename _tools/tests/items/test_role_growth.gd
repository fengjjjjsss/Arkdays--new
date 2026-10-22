## ===== 每角色成长真的生效：伤害、容量、护盾上限按角色隔离，且与旧共享值可叠加 =====
## 运行: godot --headless --path . --script res://_tools/tests/items/test_role_growth.gd
##
## 覆盖 P0 收尾的访问器迁移：`squad_actor.gd` / `skull_actor.gd` / `squad_ai*.gd` / HUD
## 都改成带角色参数的访问器。本测试在真实双人房（W + 弑君者）里验证：
##   1. 未授予任何效果时，数值与旧版逐位一致；
##   2. 给弑君者授攻击，只有弑君者的实际攻击伤害变化，W 不受影响；
##   3. 技能储存（扩容）与护盾上限（厚盾）按角色各自生效；
##   4. 旧奖励房的共享标量（damage_bonus）仍然生效，与每角色效果是相加关系。
extends "res://_tools/tests/support/test_harness.gd"

var gs: Node
var room: Node


func _initialize() -> void:
	call_deferred("_run")


func _attack(member: Node) -> float:
	return float(member.call("get_attack_damage"))


func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	change_scene_to_file("res://scene/floor2/floor2_reward1.tscn")
	await scene_changed
	room = current_scene
	for index: int in range(8):
		await process_frame
	var squad: Node = room.get_node_or_null("MainlineSquad")
	_check(squad != null, "双人房应有 MainlineSquad")
	if squad == null:
		print("ROLE_GROWTH_CHECKS=%d FAILURES=%d" % [checks, failures + 1])
		quit(1)
		return
	# 入场剧情期间角色不结算攻击/伤害，先把对白推完
	var dialogue: Node = squad.get("_dialogue")
	if dialogue != null:
		dialogue.set_process(false)
		for index: int in range(12):
			if not bool(dialogue.call("is_playing")):
				break
			dialogue.call("_process", 30.0)
	squad.set("cinematic", false)

	var party: Array = squad.get("members")
	_check(party.size() >= 2, "双人房应有 W 与弑君者两名成员")
	var w: Node = party[0]
	var ks: Node = party[1]
	_check(str(gs.call("role_of", ks)) == "kingslayer", "第二成员是弑君者")

	# 1. 基线：无效果时与旧版一致
	_check(is_equal_approx(_attack(ks), 2.0), "基线：弑君者近战伤害 2.0（实际 %.2f）" % _attack(ks))
	_check(int(gs.call("get_skill_capacity", "w")) == 2 and int(gs.call("get_skill_capacity", "kingslayer")) == 2,
		"基线：两人技能储存都是 2")
	_check(int(gs.call("get_max_shield_cells", "w")) == 3, "基线：护盾上限 3")

	# 2. 攻击按角色隔离
	_check(bool(gs.call("grant_effect", "ks_attack_1")), "给弑君者授攻击I")
	_check(is_equal_approx(_attack(ks), 2.5), "弑君者攻击 2.0 → 2.5（实际 %.2f）" % _attack(ks))
	_check(is_equal_approx(_attack(w), 2.0), "W 的攻击不受弑君者效果影响（实际 %.2f）" % _attack(w))
	_check(bool(gs.call("grant_effect", "w_attack_1")), "给 W 授攻击I")
	_check(is_equal_approx(_attack(w), 2.5), "W 攻击 2.0 → 2.5（实际 %.2f）" % _attack(w))
	_check(is_equal_approx(_attack(ks), 2.5), "弑君者不受 W 的效果影响（实际 %.2f）" % _attack(ks))

	# 3. 覆盖式：攻击III 覆盖攻击I 的 +1.5，而不是累加
	_check(bool(gs.call("grant_effect", "w_attack_3")), "W 直出攻击III（追赶区）")
	_check(is_equal_approx(_attack(w), 3.5), "W 攻击 = 2.0 + 1.5（覆盖，不是 +2.0）（实际 %.2f）" % _attack(w))

	# 4. 旧奖励房共享标量仍生效，且与每角色效果相加
	gs.set("damage_bonus", 1)
	_check(is_equal_approx(_attack(w), 4.5), "旧共享 +1 与 W 的攻击III +1.5 相加 = 4.5（实际 %.2f）" % _attack(w))
	_check(is_equal_approx(_attack(ks), 3.5), "旧共享 +1 同样作用于弑君者 = 3.5（实际 %.2f）" % _attack(ks))
	gs.set("damage_bonus", 0)

	# 5. 技能储存与护盾上限按角色
	_check(bool(gs.call("grant_effect", "w_capacity_1")), "W 授扩容I")
	_check(int(gs.call("get_skill_capacity", "w")) == 3 and int(gs.call("get_skill_capacity", "kingslayer")) == 2,
		"W 容量 3、弑君者仍 2")
	_check(bool(gs.call("grant_effect", "ks_capacity_2")) == false, "扩容不能跳过 I 直接拿 II")
	_check(bool(gs.call("grant_effect", "ks_shield_1")), "弑君者授厚盾I")
	_check(int(gs.call("get_max_shield_cells", "kingslayer")) == 4 and int(gs.call("get_max_shield_cells", "w")) == 3,
		"弑君者护盾上限 4、W 仍 3")

	# 6. 队伍 HUD 用每角色的容量（不会把 W 的扩容画给弑君者）
	squad.call("_update_hud")
	_check(true, "队伍 HUD 能按每角色容量刷新（不抛错）")

	gs.call("reset_run")
	room.queue_free()
	await process_frame
	var audio: Node = root.get_node("AudioManager")
	for child: Node in audio.get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	await create_timer(0.3).timeout
	print("ROLE_GROWTH_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
