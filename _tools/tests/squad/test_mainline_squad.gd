## ===== 正式双人流程验收：真实场景与状态迁移，不替代实战通关 =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node = null
var _manager: Node = null
var _gs: Node = null

## autoload完成初始化后再动态加载正式场景。
func _initialize() -> void:
	call_deferred("_run")

## 所有断言进入报告，失败退出码与ERROR均可被执行器检查。
func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("MAINLINE_SQUAD_FAIL: " + message)

## 完整进入正式场景；不直接调用_ready或绕过关卡初始化。
func _enter(path: String) -> void:
	paused = false
	var packed: PackedScene = load(path) as PackedScene
	_check(packed != null, "正式场景可加载：" + path)
	if packed == null:
		return
	var result: Error = change_scene_to_packed(packed)
	_check(result == OK, "使用引擎正式切场景：" + path)
	await scene_changed
	_room = current_scene
	for frame: int in range(8):
		await process_frame
	for frame: int in range(5):
		await physics_frame
	_manager = _room.get_node_or_null("MainlineSquad")
	## 现行流程每个正式关都先播关卡标题，队伍在标题结束前保持 cinematic（禁 Q/F/AI、不发技巧对白）。
	var intro_ui: Node = _room.get_node_or_null("UI")
	if intro_ui != null and bool(intro_ui.get("level_intro_playing")):
		await intro_ui.level_intro_finished
		await process_frame
	var expected_single: bool = path == "res://scene/floor1/floor1_0.tscn" or path.get_file().begins_with("floor2_") and not bool(_gs.get("kingslayer_unlocked"))
	_check(_manager != null or expected_single, "正式剧情关具有队伍节点：" + path)

## 停止波次和AI自动推进，只保留明确调用的状态验收。
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	var spawner: Node = _room.get_node_or_null("WaveSpawner")
	if spawner != null:
		spawner.set_process(false)
	if _manager == null:
		return
	_manager.set_process(false)
	_manager.set_physics_process(false)
	for member: Node in _manager.get("members"):
		member.set_physics_process(false)
		member.set("velocity", Vector2.ZERO)
		member.set("ai_move_input", Vector2.ZERO)
		member.set("ai_shoot_input", Vector2.ZERO)
	for ai: Node in _manager.get("_ais"):
		ai.set_physics_process(false)

## 对话完成信号由显式模拟发出，不冒充真实战斗清关。
func _finish_dialogue() -> void:
	var dialogue: Node = _manager.get("_dialogue")
	if dialogue == null:
		_check(false, "剧情具有对白节点")
		return
	dialogue.set_process(false)
	for index: int in range(12):
		if not bool(dialogue.call("is_playing")):
			break
		dialogue.call("_process", 30.0)
	_check(not bool(dialogue.call("is_playing")), "完整逐句播放发送finished")

## 正式入队、输入锁、救援、通关对白和跨房存档。
func _run() -> void:
	await process_frame
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	await _enter("res://scene/floor1/floor1_0.tscn")
	_check(_manager == null or not bool(_manager.get("active")), "0-0保留单人规则")
	_check(not _room.get_node("Player").has_method("force_down"), "入队前Player未被替换为队员")
	await _enter("res://scene/floor2/floor2_yard.tscn")
	_check(_manager == null and not _room.get_node("Player").has_method("force_down"), "未招募直接入第二章依然保留单人规则")
	await _enter("res://scene/floor1/floor1_4.tscn")
	if _manager == null:
		await _finish()
		return
	_freeze()
	var members: Array = _manager.get("members")
	_check(bool(_manager.get("active")) and members.size() == 2, "0-4仅W与弑君者两名成员")
	if members.size() != 2:
		await _finish()
		return
	var w: Node2D = members[0]
	var king: Node2D = members[1]
	_check(str(w.get("role_id")) == "w" and str(king.get("role_id")) == "kingslayer", "角色身份与顺序")
	_check(bool(w.get("is_controlled")) and not bool(king.get("is_controlled")), "首次相遇W主控、弑君者AI")
	_check(w.global_position.distance_to(king.global_position) >= 24.0, "入场W与中央弑君者身体不重叠")
	_check(bool(_manager.get("cinematic")), "入场先对白")
	var dialogue: Node = _manager.get("_dialogue")
	dialogue.set_process(false)
	var lines: Array = dialogue.get("_lines")
	_check(lines.size() == 2 and str(lines[0]) == "呼......呼.....W.......是你？" and str(lines[1]) == "附近似乎有高危感染生物出没，大鲍勃也失踪了，快来帮忙！", "入场两句准确台词")
	_check(str((dialogue.get("_text_label") as Label).text) == str(lines[0]), "对白只显示当前首句")
	await _test_pause_resume(dialogue)
	dialogue.call("_process", 30.0)
	_check(int(dialogue.get("_line_index")) == 1 and str((dialogue.get("_text_label") as Label).text) == str(lines[1]), "首句播完自然进入第二句")
	_check(float(dialogue.call("line_hold_seconds", "结束了。")) == 1.0 and float(dialogue.call("line_hold_seconds", str(lines[1]))) == 2.0, "长短对白分别停留一秒与两秒")
	var panel: Control = dialogue.get("_panel") as Control
	var viewport: Vector2 = root.get_visible_rect().size
	_check(is_equal_approx(panel.size.x * panel.size.y / (viewport.x * viewport.y), 1.0 / 6.0), "对话区域面积六分之一窗口")
	_check(panel.position.y < viewport.y * 0.25, "对话区域位于中上方")
	_check(_room.get_node("WaveSpawner").get("_current_wave_index") == -1, "入场对白前不启动第零波")
	_check(get_nodes_in_group("enemy").is_empty(), "对白期间无出生敌人")
	_manager.call("switch_control")
	_check(int(_manager.get("controlled_index")) == 0, "0-4首次合作不允许切角色")
	_check(not bool(_gs.get("kingslayer_unlocked")), "开场不提前招募")
	var ground: TileMapLayer = _room.get_node("GroundTileMapLayer") as TileMapLayer
	var used: Rect2i = ground.get_used_rect()
	var center: Vector2 = ground.to_global(ground.map_to_local(used.position + used.size / 2))
	_check(king.global_position.distance_to(center) <= 24.0, "弑君者位于原0-4场地中央可走地面")
	_check(_manager.call("get_partner", w) == king, "正式AI能找到伙伴")
	_finish_dialogue()
	_check(not bool(_manager.get("cinematic")), "入场对白完成进入战斗")
	_check(int(_room.get_node("WaveSpawner").get("_current_wave_index")) == 0, "对白完成实际启动第一波")
	w.call("force_down")
	_check(bool(w.get("is_downed")) and not bool(_manager.get("failed")), "W单倒不立即失败")
	_check(int(_manager.get("controlled_index")) == 1 and bool(king.get("is_controlled")), "W倒地自动把真人控制交弑君者")
	_manager.call("switch_control")
	_check(int(_manager.get("controlled_index")) == 1 and bool(w.get("is_downed")), "首次合作手动切换仍锁定，自动转交不复活倒地W")
	w.global_position = Vector2(200, 168)
	king.global_position = Vector2(212, 168)
	king.set("velocity", Vector2(60, 0))
	_manager.call("_update_rescue", 3.4)
	_check(bool(w.get("is_downed")), "救援未满3.5秒保持倒地")
	_manager.call("_update_rescue", 0.11)
	_check(not bool(w.get("is_downed")) and int(w.get("current_hp")) == 1, "弑君者移动中实际救援W以一血复活")
	w.call("force_down")
	_manager.call("_update_rescue", 2.0)
	king.global_position = Vector2(320, 200)
	_manager.call("_update_rescue", 2.0)
	var rescue_states: Dictionary = _manager.get("_rescue_states")
	_check(is_equal_approx(float((rescue_states[w.get_instance_id()] as Dictionary)["progress"]), 2.0), "离开前两秒救援进度不衰减")
	_manager.call("_update_rescue", 1.0)
	rescue_states = _manager.get("_rescue_states")
	_check(is_equal_approx(float((rescue_states[w.get_instance_id()] as Dictionary)["progress"]), 1.75), "离开超两秒衰减止于已完成的第一段")
	w.call("revive")
	king.call("force_down")
	var gate: Node = _room.get_node("LevelGate")
	_room.get_node("WaveSpawner").emit_signal("all_waves_cleared")
	_check(bool(_manager.get("cinematic")) and not bool(gate.get("gate_active")), "清关信号进入战后对白，出口延迟")
	lines = dialogue.get("_lines")
	_check(lines.size() == 3 and str(lines[0]) == "结束了。" and str(lines[1]) == "大鲍勃刚刚恢复联系了，他已经安全撤离。" and str(lines[2]) == "接下来......去切城？我没意见。", "战后三句准确台词")
	_check(not bool(king.get("is_downed")) and int(king.get("current_hp")) == 1, "清关无人救援时倒地队员一血复活")
	_finish_dialogue()
	_check(bool(gate.get("gate_active")), "战后对白完成开放出口")
	_check(bool(_gs.get("kingslayer_unlocked")), "战后正式招募弑君者")
	await _test_carry_and_checkpoint()
	await _test_reward_and_route()
	await _test_locked_map4_replay()
	await _test_double_down()
	await _test_final_victory()
	_test_rescue_credit()
	await _finish()

## 保存两人的独立生命、护盾、主控与阵型，并实际重进房检验恢复。
func _test_carry_and_checkpoint() -> void:
	_gs.set("squad_member_states", {"w": {"hp": 2, "shield": 1, "downed": false}, "kingslayer": {"hp": 3, "shield": 2, "downed": false}})
	_gs.set("player_hp", 2)
	_gs.set("player_shield", 1)
	_gs.set("squad_controlled_role", "kingslayer")
	_gs.set("squad_formation", "spread")
	await _enter("res://scene/floor2/floor2_yard.tscn")
	_freeze()
	var members: Array = _manager.get("members")
	_check(members.size() == 2, "已招募后正式房间恢复两人")
	if members.size() != 2:
		return
	_check(int(members[0].get("current_hp")) == 2 and int(members[1].get("current_hp")) == 3, "两人各自生命跨房恢复")
	_check(int(members[0].get("shield_cells")) == 1 and int(members[1].get("shield_cells")) == 2, "两人各自护盾跨房恢复")
	_check(int(_manager.get("controlled_index")) == 1, "跨房保留弑君者主控")
	var health: Control = _manager.call("pickup_target", members[0], PickupConfig.PickupType.MEDKIT)
	var shield: Control = _manager.call("pickup_target", members[0], PickupConfig.PickupType.SHIELD)
	var ally_shield: Control = _manager.call("pickup_target", members[1], PickupConfig.PickupType.ALLY_SHIELD)
	var charges: Control = _manager.call("pickup_target", members[0], PickupConfig.PickupType.TACTICAL_BATTERY)
	_check(health.get_global_rect().end.x < shield.global_position.x, "血盾分组留出间距")
	_check(is_equal_approx(shield.global_position.x, ally_shield.global_position.x) and shield != ally_shield, "队友护盾归入独立且对齐的行")
	_check(charges.global_position.y > health.global_position.y and is_equal_approx(charges.global_position.x, health.global_position.x), "储能行与生命左对齐")
	var endless: Image = (_manager.get("_infinity_texture") as Texture2D).get_image()
	_check(endless.get_used_rect().size.x == endless.get_width() and endless.get_pixel(9, 5).a > 0.0, "无限储能双环和交点完整")
	var orders: Control = _manager.find_child("FormationOrders", true, false) as Control
	var wave: Label = _room.get_node("UI").get("_wave_label") as Label
	_check(orders.get_global_rect().end.y < wave.global_position.y, "波次位于阵型下方")
	_manager.call("save_party")
	var saved: Dictionary = _gs.get("squad_member_states")
	_check(int((saved["w"] as Dictionary)["hp"]) == 2 and int((saved["kingslayer"] as Dictionary)["shield"]) == 2, "正式出口保存各角色状态")
	_check(str(_gs.get("squad_controlled_role")) == "kingslayer" and str(_gs.get("squad_formation")) == "spread", "正式保存携带主控和阵型")
	_test_autoplay(members)
	_manager.call("switch_control")
	_check(int(_manager.get("controlled_index")) == 0 and bool(members[0].get("is_controlled")) and not bool(members[1].get("is_controlled")), "已解锁正式Q只切换一个主控")
	_manager.call("cycle_formation")
	_check(str(_gs.get("squad_formation")) == "compact", "F切换阵型并持久化")
	_test_command_key()
	_test_downed_effects(members)
	members[0].set("current_hp", 1)
	members[1].set("shield_cells", 0)
	_gs.set("squad_controlled_role", "w")
	_gs.set("squad_formation", "compact")
	_gs.call("restore_room_checkpoint")
	await _enter("res://scene/floor2/floor2_yard.tscn")
	_freeze()
	members = _manager.get("members")
	_check(int(members[0].get("current_hp")) == 2 and int(members[1].get("current_hp")) == 3, "重试恢复实际入房两人生命")
	_check(int(members[1].get("shield_cells")) == 2 and int(_manager.get("controlled_index")) == 1, "重试恢复护盾与入房主控")
	_check(str(_gs.get("squad_formation")) == "spread", "重试恢复入房阵型")

## F短按松开切阵型，长按到时切小兵号令且松开不再切阵型；号令随全队状态持久化。
func _test_command_key() -> void:
	var press: InputEventKey = InputEventKey.new()
	press.keycode = KEY_F
	press.physical_keycode = KEY_F
	press.pressed = true
	var release: InputEventKey = press.duplicate() as InputEventKey
	release.pressed = false
	_manager.call("_unhandled_input", press)
	_manager.call("_unhandled_input", release)
	_check(str(_gs.get("squad_formation")) == "spread" and str(_gs.get("squad_support_order")) == "attack", "F短按松开只切阵型")
	_manager.call("_unhandled_input", press)
	_manager.call("_process", 0.5)
	_manager.call("_unhandled_input", release)
	_check(str(_gs.get("squad_formation")) == "spread" and str(_gs.get("squad_support_order")) == "defend" and str(_manager.get("support_order")) == "defend", "F长按切换小兵防守号令，松开不再切阵型")
	_manager.call("cycle_support_order")
	_manager.call("cycle_formation")
	_check(str(_gs.get("squad_formation")) == "compact" and str(_gs.get("squad_support_order")) == "attack", "号令与阵型都能切回")

## 倒地队员的效果暂停（含强化支援轮次），救起即恢复；已拥有等级与授予判断不受影响。
func _test_downed_effects(members: Array) -> void:
	var w: Node2D = members[0] as Node2D
	_gs.call("grant_effect", "w_mercenary")
	_gs.call("grant_effect", "w_compatriots")
	_check(float(_gs.call("get_role_series_stat", "w", "mercenary", "mercenary_hp_cap")) > 0.0, "站立时佣兵效果生效")
	w.set("is_downed", true)
	_manager.call("_sync_effect_suspension")
	_check(is_zero_approx(float(_gs.call("get_role_series_stat", "w", "mercenary", "mercenary_hp_cap"))) and not bool(_gs.call("has_effect", "w", "compatriots")), "W倒地时其效果暂时失效")
	_check(int(_gs.call("owned_effect_level", "w", "w_mercenary")) == 1 and int(((_gs.get("role_effect_levels") as Dictionary)["w"] as Dictionary)["w_mercenary"]) == 1, "倒地不改已拥有等级")
	var template: String = ""
	for series: Dictionary in ReinforcementCatalog.config().get("series", []):
		if str(series["effect"]) == "w_compatriots":
			template = str(series["template"])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	var downed_hits: int = 0
	for attempt: int in range(80):
		for entry: Dictionary in ReinforcementCatalog.roll_round(rng):
			downed_hits += 1 if str(entry["template"]) == template else 0
	_check(downed_hits == 0, "W倒地时不出同胞强化部队")
	w.set("is_downed", false)
	_manager.call("_sync_effect_suspension")
	var revived_hits: int = 0
	for attempt: int in range(80):
		for entry: Dictionary in ReinforcementCatalog.roll_round(rng):
			revived_hits += 1 if str(entry["template"]) == template else 0
	_check(revived_hits > 0 and float(_gs.call("get_role_series_stat", "w", "mercenary", "mercenary_hp_cap")) > 0.0, "救起后效果恢复，之后的支援轮次再出强化部队")
	var levels: Dictionary = (_gs.get("role_effect_levels") as Dictionary)["w"] as Dictionary
	levels.erase("w_mercenary")
	levels.erase("w_compatriots")

## 全队遗物件数（GameState.collectibles 是 id -> 数量）。
func _relic_count() -> int:
	var total: int = 0
	for count: Variant in (_gs.get("collectibles") as Dictionary).values():
		total += int(count)
	return total

## 前三层奖励房入房把一件遗物列在搜刮页并开出口（玩家经搜刮领取），不再发角色词条。
func _test_reward_and_route() -> void:
	var relics_before: int = _relic_count()
	var owned_before: int = (_gs.call("owned_effect_ids") as Array).size()
	await _enter("res://scene/floor1/floor1_reward.tscn")
	_freeze()
	_check(bool(_room.get("_reward_done")) and "floor1_reward" in (_gs.get("claimed_rewards") as Array), "奖励房入房即自动结算")
	_open_reward_chest()
	var relic_key: String = str((_room.get_node("EarlyFloorFlow").get("loot_ui") as Node).get("room_key"))
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	var listed: Array[Dictionary] = []
	for item: Dictionary in rewards.call("items", relic_key):
		if str(item["kind"]) == "collectible" and not bool(item["claimed"]):
			listed.append(item)
	_check(listed.size() == 1 and _relic_count() == relics_before, "奖励房把一件遗物列在搜刮页等待领取")
	if not listed.is_empty():
		rewards.call("claim_item", relic_key, str(listed[0]["id"]))
	_check(_relic_count() == relics_before + 1, "搜刮领取后获得一件遗物（实际 %d -> %d）" % [relics_before, _relic_count()])
	_check((_gs.call("owned_effect_ids") as Array).size() == owned_before, "奖励房不再发放角色词条")
	if bool(_manager.get("cinematic")):
		_check(not bool(_room.get_node("LevelGate").get("gate_active")), "教学对白期间出口保持关闭")
		_finish_dialogue()
	_check(bool(_room.get_node("LevelGate").get("gate_active")), "自动领取遗物后开启出口")
	for path: String in ["floor2_street", "floor2_canal", "floor2_yard", "floor2_reward1", "floor2_depot"]:
		var path_relics_before: int = _relic_count()
		await _enter("res://scene/floor2/" + path + ".tscn")
		_freeze()
		_check(bool(_manager.get("active")) and (_manager.get("members") as Array).size() == 2, "正式" + path + "始终两人无第三队员")
		if path == "floor2_reward1":
			_test_shared_damage_reward(path_relics_before)
		if path in ["floor2_street", "floor2_canal"]:
			_check((_manager.get("_hint_lines") as Array).size() >= 2, "前两战斗房有双人技巧对白：" + path)

## 通过真实暂停UI检查剧情与头顶字幕隐藏，恢复同一句而不跳过。
func _test_pause_resume(dialogue: Node) -> void:
	dialogue.set_process(true)
	var line: int = int(dialogue.get("_line_index"))
	var elapsed: float = float(dialogue.get("_elapsed"))
	var text: String = str((dialogue.get("_text_label") as Label).text)
	var ui: Node = _room.get_node("UI")
	ui.call("_pause_game")
	_check(paused and not bool(dialogue.get("visible")), "实际暂停菜单隐藏剧情")
	var hud: CanvasLayer = _manager.get("_hud") as CanvasLayer
	var barks: Node = _manager.get("_barks")
	var captions: CanvasLayer = barks.get("_canvas") as CanvasLayer
	_check(not hud.visible and not captions.visible, "暂停同时隐藏队伍HUD与头顶字幕")
	await create_timer(0.12, true).timeout
	_check(int(dialogue.get("_line_index")) == line and is_equal_approx(float(dialogue.get("_elapsed")), elapsed), "暂停期间打字与自动换句停止")
	ui.call("_resume_game")
	dialogue.set_process(false)
	_check(not paused and bool(dialogue.get("visible")) and hud.visible and captions.visible, "恢复菜单后重新显示剧情与队伍界面")
	_check(int(dialogue.get("_line_index")) == line and str((dialogue.get("_text_label") as Label).text) == text, "恢复继续同一句，无剧情跳转")

## 真正调用F1现有按钮处理器，复用两套角色AI并可恢复真人输入。
func _test_autoplay(members: Array) -> void:
	var menu: Node = root.get_node("DevMenu")
	var ais: Array = _manager.get("_ais")
	var ids: Array[int] = []
	for ai: Node in ais:
		ids.append(ai.get_instance_id())
	var active_index: int = int(_manager.get("controlled_index"))
	menu.call("_toggle_ai")
	_check(bool(_manager.get("player_autoplay")) and not bool(members[active_index].get("is_controlled")), "F1托管接管当前主控真人输入")
	_check(bool(ais[0].get("enabled")) and bool(ais[1].get("enabled")), "托管双方各自原AI均启用")
	_check(_room.get_node_or_null("AIController") == null and (_manager.get("_ais") as Array).size() == 2, "F1不另挂重复AIController")
	## C04：全托管下领导者没有自己的跟随位，队友仍按它的真实站位排槽。
	var leader: Node2D = members[active_index] as Node2D
	var leader_goal: Vector2 = _manager.call("get_follow_goal", leader) as Vector2
	_check(leader_goal.is_equal_approx(leader.global_position), "F1托管时领导者的跟随位就是自己（实际 %s / %s）" % [str(leader_goal), str(leader.global_position)])
	for other_index: int in range(members.size()):
		if other_index == active_index:
			continue
		var peer: Node2D = members[other_index] as Node2D
		var peer_goal: Vector2 = _manager.call("get_follow_goal", peer) as Vector2
		_check(peer_goal.distance_to(leader.global_position) >= 39.0, "队友仍按领导者真实站位排槽（%.1fpx）" % peer_goal.distance_to(leader.global_position))
	menu.call("_toggle_ai")
	_check(not bool(_manager.get("player_autoplay")) and bool(members[active_index].get("is_controlled")), "关闭F1托管恢复原真人角色")
	_check(not bool(ais[active_index].get("enabled")) and bool(ais[1 - active_index].get("enabled")), "关闭托管仅禁用真人角色AI")
	for index: int in range(2):
		_check(ais[index].get_instance_id() == ids[index], "托管开关保留原角色AI实例")

## 奖励房中央补给箱：主控站到箱前打开，清单在开箱时生成。
func _open_reward_chest() -> void:
	var chest: Node2D = _room.get_node_or_null("RewardChest") as Node2D
	_check(chest != null, "奖励房中央放置补给箱")
	if chest == null:
		return
	if _manager != null and bool(_manager.get("cinematic")):
		_finish_dialogue()
	for actor: Node in get_nodes_in_group("player"):
		(actor as Node2D).global_position = chest.global_position + Vector2(0, 14)
	_check(bool(chest.call("try_open")) or bool(chest.get("is_open")), "主控在箱前打开补给箱")

## 第二层奖励房同样把一件遗物列在搜刮页，重进不重发；W 的实际子弹伤害读取该角色成长。
func _test_shared_damage_reward(relics_before: int) -> void:
	if bool(_manager.get("cinematic")):
		_finish_dialogue()
	var reward_id: String = str(_room.get("reward_id"))
	_check(bool(_room.get("_reward_done")) and reward_id in (_gs.get("claimed_rewards") as Array), "第二层奖励房入房自动结算")
	_open_reward_chest()
	var relic_key: String = str((_room.get_node("EarlyFloorFlow").get("loot_ui") as Node).get("room_key"))
	var rewards: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	for item: Dictionary in rewards.call("items", relic_key):
		if str(item["kind"]) == "collectible" and not bool(item["claimed"]):
			rewards.call("claim_item", relic_key, str(item["id"]))
	_check(_relic_count() == relics_before + 1, "第二层奖励房搜刮领取一件遗物（实际 %d -> %d）" % [relics_before, _relic_count()])
	_check(bool(_room.get_node("LevelGate").get("gate_active")), "第二层奖励房领取后开启出口")
	var relics_after: int = _relic_count()
	_room.call("open_pool_panel")
	_check(_relic_count() == relics_after, "已结算奖励房不重复发放遗物")
	## 给 W 明确授一条攻击词条，再用真实子弹验证"每角色成长"真的进了伤害
	_gs.call("grant_effect", "w_attack_1")
	var members: Array = _manager.get("members")
	var w: Node2D = members[0] as Node2D
	w.global_position = Vector2(200, 168)
	var spawned: bool = bool(w.call("_spawn_bullet", Vector2.RIGHT))
	var bullet: Node = null
	for child: Node in _room.get_children():
		if child.get_script() == load("res://scene/combat/bullet.gd"):
			bullet = child
	_check(spawned and bullet != null, "W实际生成奖励后子弹")
	if bullet != null:
		_check(is_equal_approx(float(bullet.get("damage")), 1.5 + float(_gs.get("damage_bonus"))),
			"W实际子弹伤害包含每角色攻击词条（实际 %.2f）" % float(bullet.get("damage")))
		bullet.queue_free()

## 真人单倒转交站立队友；双倒必须在真实HUD进入失败。
func _test_double_down() -> void:
	await _enter("res://scene/floor2/floor2_yard.tscn")
	_freeze()
	var members: Array = _manager.get("members")
	var active_index: int = int(_manager.get("controlled_index"))
	members[active_index].call("force_down")
	_check(not bool(_manager.get("failed")) and int(_manager.get("controlled_index")) == 1 - active_index, "解锁后主控倒地自动切换站立队友")
	_manager.call("switch_control")
	_check(int(_manager.get("controlled_index")) == 1 - active_index, "手动切人跳过倒地成员")
	members[1 - active_index].call("force_down")
	_check(bool(_manager.get("failed")), "正式队伍双倒判败")
	_check(int(_room.get_node("UI").get("_game_state")) == 3, "真实HUD进入GAME_OVER")
	_check(not (_manager.get("_hud") as CanvasLayer).visible, "双倒失败界面隐藏队伍HUD")
	paused = false

## 已招募后重进0-4仍是剧情合作战，战斗阶段禁止Q/F。
func _test_locked_map4_replay() -> void:
	_check(bool(_gs.get("kingslayer_unlocked")), "重入0-4的队友已解锁")
	await _enter("res://scene/floor1/floor1_4.tscn")
	_freeze()
	_finish_dialogue()
	_freeze()
	var previous_formation: String = str(_manager.get("formation"))
	_manager.call("switch_control")
	_manager.call("cycle_formation")
	_check(int(_manager.get("controlled_index")) == 0, "已解锁0-4战斗也固定W主控")
	_check(str(_manager.get("formation")) == previous_formation, "已解锁0-4战斗也不能切换阵型")

## 第二层竞技场招募碎骨后续第三层；第三层末关清场直接接第四章路线，不弹胜利结算。
func _test_final_victory() -> void:
	await _enter("res://scene/floor2/floor2_arena.tscn")
	_freeze()
	var gate: Node = _room.get_node("LevelGate")
	# 用户指定：1-7 之后先进「行军补给」房（碎骨讲双形态），再由该房开门去 2-1。
	# 全链（0-0 → 2-8）由 _tools/tests/floor2/test_floor2_flow.gd 逐张校验。
	_check(str(gate.get("next_level_path")) == "res://scene/chapter3/chapter3_reward0.tscn", "碎骨竞技场接入章首补给房")
	_room.get_node("WaveSpawner").emit_signal("all_waves_cleared")
	_check(str(_manager.get("phase")) == "skull_outro" and not paused, "最终全波完成先播放碎骨多人对白")
	_finish_dialogue()
	_check(int(_room.get_node("UI").get("_game_state")) != 4 and not paused, "碎骨对白完成不提前结算胜利")
	_check(bool(gate.get("gate_active")), "招募后点亮通往第三章的出口")
	var final_members: Array = _manager.get("members")
	_check(final_members.size() == 3 and bool(root.get_node("GameState").get("skullshatterer_unlocked")), "七句对白完成才解锁并创建第三人")
	var recruited: Node = final_members[2] as Node
	_check(recruited.get("role_id") == "skullshatterer" and recruited.get_script() == load("res://scene/actors/skull_actor.gd"), "战后成员使用真实可玩碎骨脚本")
	## 基础2HP＋本局遗物生命加成（前面奖励房自动发的遗物可能带最大生命）。
	var skull_hp: float = 2.0 + float(_gs.call("get_max_health_bonus", "skullshatterer"))
	_check(float(recruited.get("current_hp")) == skull_hp and int(recruited.get("shield_cells")) == 1, "战后新招募碎骨带满血（基础2HP＋遗物）和1盾（实际 %.1fHP %.1f盾，期望 %.1fHP）" % [float(recruited.get("current_hp")), float(recruited.get("shield_cells")), skull_hp])
	var carried: Dictionary = root.get_node("GameState").get("squad_member_states")
	_check(carried.has("skullshatterer") and (carried["skullshatterer"] as Dictionary).has("role_state"), "战后保存第三人真实角色状态")
	_check((_manager.get("_hud") as CanvasLayer).visible, "招募后队伍HUD保持可见")
	await _enter("res://scene/chapter3/chapter3_heart.tscn")
	var ui: Node = _room.get_node("UI")
	if bool(ui.get("level_intro_playing")):
		await ui.level_intro_finished
	await process_frame
	_freeze()
	gate = _room.get_node("LevelGate")
	## 现行口径：第三章末关打完直接进第四章路线，不再弹 VICTORY（early_floor_flow.CHAPTER4_ENTRY）。
	_check(str(gate.get("next_level_path")) == "res://scene/chapter4/chapter4_room.tscn", "第三章章末出口接第四章路线入口")
	_room.get_node("WaveSpawner").emit_signal("all_waves_cleared")
	if bool(_manager.get("cinematic")):
		_finish_dialogue()
	_check(int(ui.get("_game_state")) != 4 and not paused, "第三章章末不再弹VICTORY结算")
	_check(bool(gate.get("gate_active")), "第三章章末清场开启第四章出口")
	_check((_manager.get("_hud") as CanvasLayer).visible, "进入第四章前队伍HUD保持可见")
	paused = false

## C079 每房只结算一次：夹具在每轮之前清掉本房的"已用过"标记。
func _clear_rescue_meta() -> void:
	if _room != null and _room.has_meta(&"collectible_manual_rescue_used"):
		_room.remove_meta(&"collectible_manual_rescue_used")

## C03：救援归因按分段贡献——主控实际参与时 C079 必须归给主控，AI 独力完成则不给主控。
func _test_rescue_credit() -> void:
	var members: Array = _manager.get("members")
	_check(members.size() == 3, "救援归因夹具需要三人正式队")
	if members.size() != 3:
		return
	(_gs.get("collectibles") as Dictionary)["C079"] = 1
	_manager.call("_select_member", 0)
	var main: Node2D = members[0] as Node2D
	var peer: Node2D = members[1] as Node2D
	var victim: Node2D = members[2] as Node2D
	_check(bool(main.get("is_controlled")), "救援归因夹具以 W 为主控")
	var spot: Vector2 = Vector2(200, 168)
	for member: Node2D in members:
		member.set("is_downed", false)
		member.set("is_elevated", false)
		member.set("is_rescuing", false)
		member.set("last_stand_left", 0.0)
		member.set("shield_cells", 0)
		member.set("current_hp", 3)
	var duration: float = float(_manager.call("rescue_duration_for", victim))
	## 主控先救 2 秒、AI 补 1 秒、主控离场由 AI 收尾：主控贡献过半，C079 必须归主控。
	_clear_rescue_meta()
	victim.global_position = spot
	main.global_position = spot + Vector2(8, 0)
	peer.global_position = spot + Vector2(200, 0)
	victim.call("force_down")
	_manager.call("_update_rescue", 2.0)
	peer.global_position = spot + Vector2(-8, 0)
	_manager.call("_update_rescue", 1.0)
	main.global_position = spot + Vector2(200, 0)
	_manager.call("_update_rescue", 0.6)
	_check(not bool(victim.get("is_downed")), "三人轮流在场仍按原时长完成救援（%.2f秒）" % duration)
	_check(is_equal_approx(float(main.get("shield_cells")), 0.5), "主控贡献过半时 C079 归给主控（护盾实际 %.2f）" % float(main.get("shield_cells")))
	## AI 全程独力完成：主控没参与，C079 不能生效。
	for member: Node2D in members:
		member.set("shield_cells", 0)
	_clear_rescue_meta()
	main.global_position = spot + Vector2(200, 0)
	peer.global_position = spot + Vector2(-8, 0)
	victim.global_position = spot
	victim.call("force_down")
	for step: int in range(48):
		_manager.call("_update_rescue", 0.1)
	_check(not bool(victim.get("is_downed")), "AI 独力也能救起队友")
	_check(is_zero_approx(float(main.get("shield_cells"))), "主控未参与时 C079 不生效（护盾实际 %.2f）" % float(main.get("shield_cells")))
	## 反向门控：主控只在最后一小段到场（贡献远低于 20%）时不得抢走 AI 整段读条的归因。
	for member: Node2D in members:
		member.set("shield_cells", 0)
	_clear_rescue_meta()
	main.global_position = spot + Vector2(200, 0)
	peer.global_position = spot + Vector2(-8, 0)
	victim.global_position = spot
	victim.call("force_down")
	var lead_steps: int = int(floor(maxf(duration - 0.5, 0.0) / 0.1))
	for step: int in range(lead_steps):
		_manager.call("_update_rescue", 0.1)
	_check(bool(victim.get("is_downed")), "主控补位前读条仍未完成")
	main.global_position = spot + Vector2(8, 0)
	for step: int in range(6):
		_manager.call("_update_rescue", 0.1)
	_check(not bool(victim.get("is_downed")), "主控补位后完成救援")
	_check(is_zero_approx(float(main.get("shield_cells"))), "主控贡献远低于 20%% 时不抢归因（护盾应为 0，实际 %.2f）" % float(main.get("shield_cells")))

## 退出前释放真实场景和导航资源，输出专用标记。
func _finish() -> void:
	paused = false
	if is_instance_valid(_room):
		_room.queue_free()
	await process_frame
	await process_frame
	await create_timer(3.7).timeout
	await preload("res://_tools/tests/support/test_harness.gd").release_test_audio(self)
	print("MAINLINE_SQUAD_%s: checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)
