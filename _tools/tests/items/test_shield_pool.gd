## ===== 护盾伤害池：1 格 = 1 点、防御先结算、溢出进生命值、守护抵消击破伤害 =====
## 运行: godot --headless --path . --script res://_tools/tests/items/test_shield_pool.gd
##
## 依据用户口径（2026-10-06）：护盾改成伤害池，一格吸收一点伤害，并且**能吃到防御**；
## `C005 近卫局徽章`只在"这一次伤害击破护盾"时把溢出部分免掉，护盾本来就是 0 时无效。
## 只读断言，不改 .tres / .json；结束时清空本局状态。
extends "res://_tools/tests/support/test_harness.gd"

var gs: Node
var room: Node


func _initialize() -> void:
	call_deferred("_run")


## 每次伤害判定前解除无敌/闪避，隔离上一条用例。
func _fresh(member: Node, hp: float = 3.0, shield: float = 0.0) -> void:
	member.set("dev_invincible", false)
	member.set("is_invincible", false)
	member.set("current_hp", hp)
	member.set("shield_cells", shield)
	if member.get("dodge_protection_left") != null:
		member.set("dodge_protection_left", 0.0)


func _shield(member: Node) -> float:
	return float(member.get("shield_cells"))


func _hp(member: Node) -> float:
	return float(member.get("current_hp"))


func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	change_scene_to_file("res://scene/floor1/floor1_reward.tscn")
	await scene_changed
	room = current_scene
	for index: int in range(8):
		await process_frame
	var squad: Node = room.get_node_or_null("MainlineSquad")
	if squad != null:
		squad.set_process(false)
		squad.set_physics_process(false)
		for ai: Node in squad.get("_ais"):
			ai.set_physics_process(false)
		for member: Node in squad.get("members"):
			member.set_physics_process(false)
		# 入场剧情期间 take_damage 会被 cinematic 挡掉：先把对白推完再判定
		var dialogue: Node = squad.get("_dialogue")
		if dialogue != null:
			dialogue.set_process(false)
			for index: int in range(12):
				if not bool(dialogue.call("is_playing")):
					break
				dialogue.call("_process", 30.0)
		squad.set("cinematic", false)
	var w: Node = room.get_node("Player")
	w.set_physics_process(false)

	# 1. 基线：没有护盾时伤害全额进生命值
	_fresh(w, 3.0, 0.0)
	w.call("take_damage", 2.0)
	_check(_hp(w) == 1.0, "无护盾：2 点伤害进生命值（实际 %.1f）" % _hp(w))

	# 2. 关键差异：一格只吸收一点（旧模型是一格抵整次伤害）
	_fresh(w, 3.0, 1.0)
	w.call("take_damage", 1.0)
	_check(_shield(w) == 0.0 and _hp(w) == 3.0,
		"1 格护盾吃掉 1 点，生命值不变（盾 %.1f / 血 %.1f）" % [_shield(w), _hp(w)])

	# 3. 溢出进生命值
	_fresh(w, 3.0, 1.0)
	w.call("take_damage", 3.0)
	_check(_shield(w) == 0.0 and _hp(w) == 1.0,
		"1 格盾只吸收 1 点，溢出 2 点进生命值（盾 %.1f / 血 %.1f）" % [_shield(w), _hp(w)])

	# 4. 池化吸收
	_fresh(w, 3.0, 3.0)
	w.call("take_damage", 2.0)
	_check(_shield(w) == 1.0 and _hp(w) == 3.0,
		"3 点护盾吸收 2 点后剩 1 点（盾 %.1f）" % _shield(w))

	# 5. 小数伤害留下半格（HUD 半格的实际来源）
	_fresh(w, 3.0, 3.0)
	w.call("take_damage", 2.5)
	_check(_shield(w) == 0.5 and _hp(w) == 3.0,
		"2.5 点伤害留下 0.5 点护盾（盾 %.1f）" % _shield(w))

	# 6. 守护：这一次伤害击破护盾时，溢出免伤
	gs.get("collectibles")["C005"] = 1
	_check(w.call("has_guardian"), "C005替代角色守护并授予全队护盾保护")
	_fresh(w, 3.0, 1.0)
	w.call("take_damage", 3.0)
	_check(_shield(w) == 0.0 and _hp(w) == 3.0,
		"守护：护盾被击破时溢出伤害不作用于生命值（盾 %.1f / 血 %.1f）" % [_shield(w), _hp(w)])

	# 7. 守护不能变成永久免伤：护盾本来就是 0 时无效
	_fresh(w, 3.0, 0.0)
	w.call("take_damage", 2.0)
	_check(_hp(w) == 1.0, "守护：护盾本来就是 0 时不生效（血 %.1f）" % _hp(w))

	# 8. C005全队共享，旧角色守护定义已删除。
	_check(gs.call("has_collectible", "C005"), "全队持有C005")
	_check(not gs.call("grant_effect", "w_guardian"), "旧角色守护无法重新授予")
	_check(EffectCatalog.series_row("ks_guardian").is_empty() and EffectCatalog.series_row("sk_guardian").is_empty(), "其他两角色也没有遗留守护定义")

	# 9. 防御先于护盾结算：碎骨地面 1 防御，2 点伤害先减为 1 点，正好被 1 格盾吸收
	var skull: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	skull.set_script(load("res://scene/actors/skull_actor.gd"))
	skull.name = "ShieldProbeSkull"
	skull.set("role_id", "skullshatterer")
	if squad != null:
		skull.set("squad_manager", squad)
	room.add_child(skull)
	await process_frame
	skull.set_physics_process(false)
	_check(int(skull.call("get_defense")) == 1, "碎骨地面 1 防御")
	_check(str(gs.call("normalize_role", "skullshatterer")) == "skull",
		"碎骨的 role_id（skullshatterer）会归一成效果表里的 skull")
	_fresh(skull, 2.0, 1.0)
	skull.call("take_damage", 2.0)
	_check(_shield(skull) == 0.0 and _hp(skull) == 2.0,
		"防御先结算：2 点伤害减为 1 点后被 1 格盾完全吸收（盾 %.1f / 血 %.1f）" % [_shield(skull), _hp(skull)])
	## 容量边界：剩半格时队友补盾不得超过角色上限，满盾不得再消耗。
	var support: Resource = load("res://resources/pickups/pickup_ally_shield.tres")
	skull.position = w.position
	_fresh(skull, 2.0, 2.5)
	_check(bool(w.call("_apply_support_pickup", support)), "半格容量允许队友补盾")
	_check(_shield(skull) == 3.0, "队友补盾封顶3（实际 %.1f）" % _shield(skull))
	_check(not (w.call("_support_targets", support) as Array).has(skull), "满盾队员不再成为补盾目标")

	## 厚盾II与旧式护甲叠加后，真实容量和普通HUD都必须显示6格。
	gs.call("grant_effect", "w_shield")
	gs.call("grant_effect", "w_shield")
	gs.get("collectibles")["C008"] = 1
	_check(int(gs.call("get_max_shield_cells", "w")) == 6, "厚盾II与旧式护甲叠加为6格")
	var capacity_ui: Node = room.get_node("UI")
	capacity_ui.call("_on_shield_changed", 5.5)
	var visible_shields: int = 0
	for icon: TextureRect in capacity_ui.get("_shield_blocks"):
		if icon.visible:
			visible_shields += 1
	_check(visible_shields == 6, "普通HUD显示5整格和半格（实际%d个）" % visible_shields)

	## 旧档/跨房状态含超额护盾时，单人Player入树就应截断至当前容量。
	gs.set("player_shield", 9.0)
	var restored: Node = (load("res://scene/player.tscn") as PackedScene).instantiate()
	restored.name = "ShieldRestoreProbe"
	room.add_child(restored)
	restored.set_physics_process(false)
	_check(_shield(restored) == 6.0, "跨房恢复护盾封顶6（实际 %.1f）" % _shield(restored))
	restored.queue_free()
	gs.set("player_shield", 0.0)

	skull.queue_free()

	# 10. HUD 半格图（普通 HUD 与队伍 HUD 都要能给出）
	var ui: Node = room.get_node("UI")
	var half: Texture2D = ui.call("_shield_half_texture") as Texture2D
	_check(half != null and half.get_width() > 0, "普通 HUD 能给出半格盾图")
	if squad != null:
		var squad_half: Texture2D = squad.call("_shield_half_texture") as Texture2D
		_check(squad_half != null and squad_half.get_width() > 0, "队伍 HUD 能给出半格盾图")

	gs.call("reset_run")
	room.queue_free()
	await process_frame
	var audio: Node = root.get_node("AudioManager")
	for child: Node in audio.get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	await create_timer(0.3).timeout
	print("SHIELD_POOL_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
