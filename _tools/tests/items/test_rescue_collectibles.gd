## ===== 救援藏品专项：C046 战地止血带（救援时长 -1 秒）与 C047 应急保温毯（复活保护 +1.5 秒） =====
## 运行: godot --headless --path . --script res://_tools/tests/items/test_rescue_collectibles.gd
##
## 用真实第三章三人房（MainlineSquad）的 _update_rescue / revive / take_damage 入口，
## 不读写正式存档；藏品通过 GameState.collectibles 授予，结束时 reset_run 清空。
extends SceneTree

const ROOM_PATH: String = "res://scene/chapter3/chapter3_watchtower.tscn"

var _checks: int = 0
var _failures: int = 0
var _gs: Node = null
var _room: Node = null
var _manager: Node = null
var _members: Array = []

## autoload 初始化完成后再进入正式场景。
func _initialize() -> void:
	call_deferred("_run")

## 断言计数；失败用 push_error 让执行器识别。
func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("RESCUE_COLLECTIBLES_FAIL: " + message)

## 停止房间、波次、队伍与 AI 的自动推进，只保留测试显式调用的状态变化。
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	var spawner: Node = _room.get_node_or_null("WaveSpawner")
	if spawner != null:
		spawner.set_process(false)
	_manager.set_process(false)
	_manager.set_physics_process(false)
	## 正式房先播关卡标题/对白，cinematic 期间 take_damage 直接忽略；这里显式进入战斗态
	_manager.set("cinematic", false)
	for member: Node in _members:
		member.set_physics_process(false)
		member.set("velocity", Vector2.ZERO)
		member.set("ai_move_input", Vector2.ZERO)
		member.set("ai_shoot_input", Vector2.ZERO)
	for ai: Node in _manager.get("_ais"):
		ai.set_physics_process(false)

## 把全队拉回站立、满血、无无敌状态，作为每个用例的起点。
func _stand_all() -> void:
	for member: Node in _members:
		if bool(member.get("is_downed")):
			member.call("revive")
		member.set("is_invincible", false)
		member.set("invincible_time_left", 0.0)
		member.set("last_stand_rescue_penalty", false)
		member.set("current_hp", float(member.call("get_max_health")))
		member.set("velocity", Vector2.ZERO)
		member.set("dodge_time_left", 0.0)
		member.set("dodge_protection_left", 0.0)
	_manager.set("_rescue_states", {})

## 倒地者在 (200,200)，救援者贴身 12px，第三人站远避免抢着救。
func _place(down: Node2D, helper: Node2D, other: Node2D) -> void:
	down.global_position = Vector2(200, 200)
	helper.global_position = Vector2(212, 200)
	other.global_position = Vector2(460, 200)

## 当前倒地成员的救援进度（不存在记录时为 0）。
func _progress(member: Node2D) -> float:
	var states: Dictionary = _manager.get("_rescue_states")
	var state: Variant = states.get(member.get_instance_id(), {})
	return float((state as Dictionary).get("progress", 0.0)) if state is Dictionary else 0.0

## 一次完整救援：未满时长保持倒地，读条分母与完成判定同一时长，满了以 1 血起身。
func _rescue_case(down: Node2D, helper: Node2D, other: Node2D, expected: float, label: String) -> void:
	_stand_all()
	down.call("force_down")
	_place(down, helper, other)
	## 救援者带着移动速度与翻滚状态，读条照常推进
	helper.set("velocity", Vector2(80, 0))
	helper.set("dodge_time_left", 0.2)
	var duration: float = float(_manager.call("rescue_duration_for", down))
	_check(is_equal_approx(duration, expected), "%s：救援时长 %.2f（期望 %.2f）" % [label, duration, expected])
	_manager.call("_update_rescue", expected - 0.1)
	_check(bool(down.get("is_downed")), "%s：读条 %.2f 秒未满仍倒地" % [label, expected - 0.1])
	var fraction: float = _progress(down) / float(_manager.call("rescue_duration_for", down))
	_check(absf(fraction - (expected - 0.1) / expected) < 0.0001, "%s：读条比例与完成判定用同一分母（%.3f）" % [label, fraction])
	_manager.call("_update_rescue", 0.11)
	_check(not bool(down.get("is_downed")) and is_equal_approx(float(down.get("current_hp")), 1.0), "%s：满 %.2f 秒以1血起身" % [label, expected])

## 离开/回来/换人接手/救援者倒地沿用旧规则，进度不为负、不越界。
func _decay_case(expected: float) -> void:
	_stand_all()
	var down: Node2D = _members[0] as Node2D
	var helper: Node2D = _members[1] as Node2D
	var other: Node2D = _members[2] as Node2D
	down.call("force_down")
	_place(down, helper, other)
	_manager.call("_update_rescue", 1.0)
	helper.global_position = Vector2(460, 260)
	_manager.call("_update_rescue", 2.0)
	_check(is_equal_approx(_progress(down), 1.0), "离开前两秒救援进度不衰减")
	_manager.call("_update_rescue", 1.0)
	_check(absf(_progress(down) - 0.3) < 0.0001, "超过两秒按原 3.5×20%%/秒衰减（实际 %.3f），衰减策略未改" % _progress(down))
	_manager.call("_update_rescue", 10.0)
	_check(_progress(down) == 0.0, "长时间离开衰减到0，不为负")
	## 换人接手：另一名队员贴身后继续累计已有进度
	other.global_position = Vector2(212, 200)
	_manager.call("_update_rescue", 1.0)
	other.global_position = Vector2(460, 200)
	helper.global_position = Vector2(212, 200)
	_manager.call("_update_rescue", 1.0)
	_check(absf(_progress(down) - 2.0) < 0.0001 or not bool(down.get("is_downed")), "换人接手继续累计（%.2f）" % _progress(down))
	## 救援者倒地：没人救，进度只按离开规则走
	if bool(down.get("is_downed")):
		helper.call("force_down")
		_manager.call("_update_rescue", 0.5)
		_check(bool(down.get("is_downed")) and _progress(down) <= expected, "救援者倒地后不再推进且不越界")
		helper.call("revive")
		helper.set("is_invincible", false)
		helper.global_position = Vector2(212, 200)
	_manager.call("_update_rescue", 30.0)
	_check(not bool(down.get("is_downed")), "回来继续救援直至完成，进度封顶于时长")

## 复活保护：基础 1.5 秒；持有 C047 共 3 秒；重复 revive 不续时；普通受击无敌不变。
func _revive_case(holding: bool) -> void:
	_stand_all()
	var w: Node2D = _members[0] as Node2D
	var expected: float = 3.0 if holding else 1.5
	w.call("force_down")
	w.call("revive")
	_check(bool(w.get("is_invincible")) and is_equal_approx(float(w.get("invincible_time_left")), expected), "复活保护 %.1f 秒（实际 %.2f）" % [expected, float(w.get("invincible_time_left"))])
	_check(is_equal_approx(float(w.get("current_hp")), 1.0), "复活只恢复1生命")
	w.set("shield_cells", 1.0)
	w.call("take_damage", 1.0, &"direct")
	_check(is_equal_approx(float(w.get("current_hp")), 1.0) and is_equal_approx(float(w.get("shield_cells")), 1.0), "保护期内受击不掉血盾")
	w.call("_update_invincibility", expected - 0.1)
	_check(bool(w.get("is_invincible")), "保护在 %.1f 秒前仍有效" % (expected - 0.1))
	w.call("revive")
	_check(absf(float(w.get("invincible_time_left")) - 0.1) < 0.0001, "非倒地重复 revive 不刷新、不累计保护")
	w.call("_update_invincibility", 0.2)
	_check(not bool(w.get("is_invincible")), "保护到期后结束")
	w.set("shield_cells", 0.0)
	w.call("take_damage", 0.5, &"direct")
	_check(float(w.get("current_hp")) < 1.0, "保护结束后恢复正常受伤")
	var normal: float = float((load("res://scene/actors/player.gd") as Script).get_script_constant_map().get("INVINCIBLE_DURATION", -1.0))
	_check(is_equal_approx(float(w.get("invincible_time_left")), normal), "普通受击无敌时长不受藏品影响（%.2f）" % float(w.get("invincible_time_left")))

## 主流程。
func _run() -> void:
	await process_frame
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	_gs.set("kingslayer_unlocked", true)
	_gs.set("skullshatterer_unlocked", true)
	change_scene_to_file(ROOM_PATH)
	await scene_changed
	for index: int in range(14):
		await process_frame
		await physics_frame
	_room = current_scene
	_manager = _room.get_node_or_null("MainlineSquad")
	_check(_manager != null, "第三章房间有 MainlineSquad")
	if _manager == null:
		await _finish()
		return
	_members = _manager.get("members")
	_check(_members.size() == 3, "三名队员在场（实际 %d）" % _members.size())
	if _members.size() != 3:
		await _finish()
		return
	_freeze()

	## 目录与资格
	var c046: Dictionary = CollectibleCatalog.row("C046")
	var c047: Dictionary = CollectibleCatalog.row("C047")
	_check(str(c046.get("display_name", "")) == "战地止血带" and str(c046.get("rarity", "")) == "普通" and bool(c046.get("unique", false)), "C046 普通、唯一")
	_check(str(c047.get("display_name", "")) == "应急保温毯" and str(c047.get("rarity", "")) == "稀有" and bool(c047.get("unique", false)), "C047 稀有、唯一")
	_check(ResourceLoader.exists(str(c046.get("icon_path", ""))) and ResourceLoader.exists(str(c047.get("icon_path", ""))), "两件专属图标资源存在")
	_check((load(str(c046.get("icon_path", ""))) as AtlasTexture).region == Rect2(0, 0, 64, 64) and (load(str(c047.get("icon_path", ""))) as AtlasTexture).region == Rect2(64, 0, 64, 64), "图标分别引用图集左右两格")
	var general_ids: Array[String] = []
	for row: Dictionary in CollectibleCatalog.reward_rows("general", 1):
		general_ids.append(str(row["collectible_id"]))
	_check(general_ids.has("C046") and general_ids.has("C047"), "两件进入第一层起的通用藏品池")
	var shop_ids: Array[String] = []
	for row: Dictionary in CollectibleCatalog.reward_rows("shop", 1):
		shop_ids.append(str(row["collectible_id"]))
	_check(shop_ids.has("C046") and shop_ids.has("C047"), "允许通用藏品的商店渠道同样可出")
	_check(PermanentUnlocks.collectible_available("C046") and PermanentUnlocks.collectible_available("C047"), "未设永久解锁条件")

	## A. 救援时长：三名成员分别倒地
	var w: Node2D = _members[0] as Node2D
	var ks: Node2D = _members[1] as Node2D
	var skull: Node2D = _members[2] as Node2D
	_rescue_case(w, ks, skull, 3.5, "无藏品·W倒地")
	_rescue_case(ks, skull, w, 3.5, "无藏品·弑君者倒地")
	_rescue_case(skull, w, ks, 3.5, "无藏品·碎骨倒地")
	## 孤注II耗尽倒地：原翻倍 7 秒
	_check(bool(_gs.call("grant_effect", "ks_last_stand_1")) and bool(_gs.call("grant_effect", "ks_last_stand_2")), "授予孤注II")
	_stand_all()
	ks.set("last_stand_rescue_penalty", true)
	ks.call("force_down")
	_place(ks, skull, w)
	_check(is_equal_approx(float(_manager.call("rescue_duration_for", ks)), 7.0), "无藏品孤注倒地救援 7 秒")
	_stand_all()

	_gs.get("collectibles")["C046"] = 1
	_check(bool(_gs.call("has_collectible", "C046")), "持有 C046")
	_rescue_case(w, ks, skull, 2.5, "C046·W倒地")
	_rescue_case(ks, skull, w, 2.5, "C046·弑君者倒地")
	_rescue_case(skull, w, ks, 2.5, "C046·碎骨倒地")
	ks.set("last_stand_rescue_penalty", true)
	ks.call("force_down")
	_place(ks, skull, w)
	_check(is_equal_approx(float(_manager.call("rescue_duration_for", ks)), 5.0), "C046 孤注倒地：先减 1 秒再翻倍 = 5 秒，惩罚未丢失")
	_manager.call("_update_rescue", 4.9)
	_check(bool(ks.get("is_downed")), "孤注惩罚下 4.9 秒仍倒地")
	_manager.call("_update_rescue", 0.11)
	_check(not bool(ks.get("is_downed")), "孤注惩罚下满 5 秒起身")
	## 高台不能救人规则保持
	_stand_all()
	w.call("force_down")
	_place(w, skull, ks)
	skull.set("is_elevated", true)
	_manager.call("_update_rescue", 3.0)
	_check(bool(w.get("is_downed")) and _progress(w) == 0.0, "高台上的碎骨仍不能救人")
	skull.set("is_elevated", false)
	_decay_case(2.5)

	## B. 复活保护
	_gs.get("collectibles").erase("C046")
	_revive_case(false)
	_gs.get("collectibles")["C047"] = 1
	_revive_case(true)
	## 清场起身同样走 revive()：C047 生效，生命仍只恢复 1
	_stand_all()
	skull.call("force_down")
	_manager.call("_on_all_waves_cleared")
	_check(not bool(skull.get("is_downed")) and is_equal_approx(float(skull.get("current_hp")), 1.0), "清场把倒地碎骨以1血拉起")
	_check(is_equal_approx(float(skull.get("invincible_time_left")), 3.0), "清场起身同样获得 3 秒保护")
	var hp_w: float = float(w.get("current_hp"))
	_check(is_equal_approx(hp_w, float(w.call("get_max_health"))), "清场不改变站立队员的生命（未新增治疗）")

	## C. 全员倒地仍失败，藏品不能自动起身
	_manager.set("_combat_cleared", false)
	_stand_all()
	for member: Node in _members:
		member.call("force_down")
	_manager.call("_update_rescue", 30.0)
	var still_down: bool = true
	for member: Node in _members:
		still_down = still_down and bool(member.get("is_downed"))
	_check(still_down and bool(_manager.get("failed")), "全员倒地判负，没有自动起身")
	await _finish()

## 清理并退出。
func _finish() -> void:
	paused = false
	if _gs != null:
		_gs.call("reset_run")
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	if current_scene != null:
		current_scene.queue_free()
	await process_frame
	await process_frame
	## 与 test_mainline_squad 相同：等正式房的淡出/BGM 计时结束再退出，避免资源在退出时仍被占用
	await create_timer(3.7).timeout
	var audio_manager: Node = root.get_node_or_null("AudioManager")
	if audio_manager != null:
		audio_manager.call("stop_bgm")
	await create_timer(0.1).timeout
	print("RESCUE_COLLECTIBLES checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
