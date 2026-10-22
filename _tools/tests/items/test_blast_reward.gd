## ===== 爆炸减伤（专家系列）+ 真实爆炸路径 + 团队防爆旧值仍可叠加 =====
## 运行: godot --headless --path . --script res://_tools/tests/items/test_blast_reward.gd
##
## 旧奖励房的"防爆整备"已随 P2 退场，爆炸减伤改由 W 的「专家」系列承担：
##   专家I / II / III = W 受到的爆炸伤害上限 1 / 0.5 / 0 点（护盾与生命值同样吃这个上限）。
## 这里用真实爆炸体（bomb_marker、floor2_telegraph、敌方榴弹引信）验证，而不是只看数值。
extends "res://_tools/tests/support/test_harness.gd"
var gs: Node
var room: Node
var w: Node


## 等待autoload再运行实际关卡。
func _initialize() -> void:
	call_deferred("_run")


## 报告每个真实检查结果。
## 正式切房并停掉AI/剧情，只留真实伤害路径。
func _enter(path: String) -> void:
	change_scene_to_file(path)
	await scene_changed
	room = current_scene
	for index: int in range(8):
		await process_frame
	var squad: Node = room.get_node_or_null("MainlineSquad")
	if squad != null:
		squad.set_process(false)
		squad.set_physics_process(false)
		var dialogue: Node = squad.get("_dialogue")
		if dialogue != null:
			dialogue.set_process(false)
			for index: int in range(12):
				if not bool(dialogue.call("is_playing")):
					break
				dialogue.call("_process", 30.0)
		squad.set("cinematic", false)
		for ai: Node in squad.get("_ais"):
			ai.set_physics_process(false)
		for member: Node in squad.get("members"):
			member.set_physics_process(false)
	w = room.get_node("Player")
	w.set_physics_process(false)


## 解除无敌以隔离每次伤害判定。
func _fresh(hp: float = 3.0, shield: float = 0.0) -> void:
	w.set("dev_invincible", false)
	w.set("is_invincible", false)
	w.set("current_hp", hp)
	w.set("shield_cells", shield)
	if w.get("dodge_protection_left") != null:
		w.set("dodge_protection_left", 0.0)


func _hp() -> float:
	return float(w.get("current_hp"))


func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	await _enter("res://scene/floor2/floor2_reward1.tscn")

	# 1. 没有专家时爆炸全额作用
	_fresh()
	w.call("take_damage", 2.0, &"explosion")
	_check(is_equal_approx(_hp(), 1.0), "无专家时 2 点爆炸伤害全额进生命值（实际 %.1f）" % _hp())

	# 2. 专家I：上限 1 点
	_check(bool(gs.call("grant_effect", "w_expert_1")), "授予专家I")
	_fresh()
	w.call("take_damage", 2.0, &"explosion")
	_check(is_equal_approx(_hp(), 2.0), "专家I 把爆炸伤害压到 1 点（实际掉血 %.1f）" % (3.0 - _hp()))

	# 3. 专家II：上限 0.5 点
	_check(bool(gs.call("grant_effect", "w_expert_2")), "授予专家II")
	_fresh()
	w.call("take_damage", 3.0, &"explosion")
	_check(is_equal_approx(_hp(), 2.5), "专家II 把爆炸伤害压到 0.5 点（实际掉血 %.1f）" % (3.0 - _hp()))

	# 4. 专家III：完全免爆炸伤害，且不消耗护盾/不进入无敌
	_check(bool(gs.call("grant_effect", "w_expert_3")), "授予专家III")
	_fresh(3.0, 2.0)
	w.call("take_damage", 3.0, &"explosion")
	_check(is_equal_approx(_hp(), 3.0) and is_equal_approx(float(w.get("shield_cells")), 2.0)
		and not bool(w.get("is_invincible")), "专家III 完全免爆炸伤害（血 %.1f / 盾 %.1f）" % [_hp(), float(w.get("shield_cells"))])

	# 5. 只对爆炸生效：普通伤害照常
	_fresh()
	w.call("take_damage", 2.0, &"direct")
	_check(is_equal_approx(_hp(), 1.0), "专家只挡爆炸，普通伤害照常（实际 %.1f）" % _hp())

	# 6. 旧团队防爆（explosion_resistance）仍然先减 1，再吃上限（上限 0 ⇒ 依旧免伤）
	gs.set("explosion_resistance", 1)
	_fresh()
	w.call("take_damage", 3.0, &"explosion")
	_check(is_equal_approx(_hp(), 3.0), "团队防爆与专家III 叠加后仍然免伤（实际 %.1f）" % _hp())
	gs.set("explosion_resistance", 0)

	# 7. 真实爆炸体：庞贝式爆炸标记
	_fresh()
	var marker: Variant = load("res://scene/effects/bomb_marker.gd").new()
	marker.damage = 2
	room.add_child(marker)
	marker.global_position = w.global_position
	marker.call("_explode")
	_check(is_equal_approx(_hp(), 3.0), "真实爆炸体同样被专家III 免伤（实际 %.1f）" % _hp())

	# 8. 真实敌方引信（榴弹/重击）两条路径
	var source: Variant = load("res://resources/enemies/reunion/enemy_reunion_soldier.tscn").instantiate()
	room.add_child(source)
	source.set_physics_process(false)
	## 榴弹走爆炸类型 → 被专家III 免掉；暴徒圆形重击走普通伤害 → 照常生效
	for grenade: bool in [false, true]:
		_fresh()
		var telegraph: Variant = load("res://scene/floor2/floor2_telegraph.gd").new()
		telegraph.source = source
		telegraph.damage = 2
		telegraph.fall_from_sky = grenade
		room.add_child(telegraph)
		telegraph.global_position = w.global_position
		telegraph.call("_detonate")
		if grenade:
			_check(is_equal_approx(_hp(), 3.0), "真实敌方榴弹被专家III 免伤（实际 %.1f）" % _hp())
		else:
			_check(is_equal_approx(_hp(), 1.0), "暴徒圆形重击是普通伤害，不被专家免掉（实际 %.1f）" % _hp())

	# 9. 奖励房现在发放的是词条（池子流程由 test_reward_pool_room.gd 详细覆盖）
	_check(not (gs.call("owned_effect_ids") as Array).is_empty(), "奖励房发放效果词条（本局已有 %d 条）"
		% (gs.call("owned_effect_ids") as Array).size())

	gs.call("reset_run")
	_check(int(gs.get("explosion_resistance")) == 0 and (gs.call("owned_effect_ids") as Array).is_empty(),
		"新局清空防爆与词条")
	room.queue_free()
	await process_frame
	var audio: Node = root.get_node("AudioManager")
	for child: Node in audio.get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	await create_timer(0.3).timeout
	print("BLAST_REWARD_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
