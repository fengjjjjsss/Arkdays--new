## ===== 救援、生存与复制藏品专项：C058–C061、C063–C065 =====
## 运行: godot --headless --path . --script res://_tools/tests/items/test_survival_collectibles.gd
##
## 用真实第三章三人房（MainlineSquad）的倒地、救援、受伤与藏品入账入口；
## 敌人用真实 enemy_basic，停用物理后显式推进计时。不读写正式存档，结束时 reset_run 清空。
extends SceneTree

const ROOM_PATH: String = "res://scene/chapter3/chapter3_watchtower.tscn"
const NEW_IDS: Array[String] = ["C058", "C059", "C060", "C061", "C063", "C064", "C065"]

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
		push_error("SURVIVAL_COLLECTIBLES_FAIL: " + message)

## 停止房间、波次、队伍与 AI 的自动推进，只保留测试显式调用的状态变化。
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	var spawner: Node = _room.get_node_or_null("WaveSpawner")
	if spawner != null:
		spawner.set_process(false)
	_manager.set_process(false)
	_manager.set_physics_process(false)
	_manager.set("cinematic", false)
	for member: Node in _members:
		member.set_physics_process(false)
		member.set("velocity", Vector2.ZERO)
	for ai: Node in _manager.get("_ais"):
		ai.set_physics_process(false)

## 清空藏品与运行账本，把全队拉回站立、满血、无护盾、无无敌的起点。
func _reset(owned: Array[String]) -> void:
	_gs.set("collectibles", {})
	_gs.set("collectible_run_state", {})
	for id: String in owned:
		_gs.get("collectibles")[id] = 1
	_manager.set("failed", false)
	_manager.set("_combat_cleared", false)
	_combat().call("reset_transient")
	for member: Node in _members:
		if bool(member.get("is_downed")):
			member.call("revive")
		member.set("is_invincible", false)
		member.set("invincible_time_left", 0.0)
		member.set("dodge_protection_left", 0.0)
		member.set("shield_cells", 0.0)
		member.set("current_hp", float(member.call("get_max_health")))
	_manager.set("_rescue_states", {})
	_manager.call("_select_member", 0)

## 运行时再加载联动脚本：它依赖 GameState，autoload 就绪前不能静态引用。
func _combat() -> Script:
	return load("res://scene/items/collectible_combat.gd") as Script

## 生成一名停用物理的高血量真实敌人。
func _spawn_enemy(point: Vector2) -> Node2D:
	var enemy: Node2D = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node2D
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = point
	enemy.set("max_hp", 999)
	enemy.set("current_hp", 999.0)
	return enemy

## 目录、图标与投放资格。
func _catalog_case() -> void:
	var general_ids: Array[String] = []
	## 投放资格按最高危机等级校验，C058/C059 的危机门槛另见 test_permanent_unlocks。
	_gs.set("crisis_level", CrisisLevel.max_level())
	for row: Dictionary in CollectibleCatalog.reward_rows("general", 1):
		general_ids.append(str(row["collectible_id"]))
	_gs.set("crisis_level", CrisisLevel.default_level())
	for id: String in NEW_IDS:
		var row: Dictionary = CollectibleCatalog.row(id)
		_check(bool(row.get("enabled", false)) and bool(row.get("unique", false)), id + " 启用且唯一")
		_check(ResourceLoader.exists(str(row.get("icon_path", ""))), id + " 图标资源存在")
		_check(not str(row.get("flavor_text", "")).is_empty(), id + " 有背景小字")
		_check(general_ids.has(id), id + " 进入通用藏品池")
	_check(CollectibleCatalog.row("C062").is_empty(), "C062 已取消，目录中没有定义")

## C058：全员倒地前全队以1血复起并获得3秒无敌；只触发一次，之后正常判负。
func _team_revive_case() -> void:
	_reset(["C058"])
	for member: Node in _members:
		member.set("shield_cells", 1.0)
	for member: Node in _members:
		member.call("force_down")
	var standing: bool = true
	for member: Node in _members:
		standing = standing and not bool(member.get("is_downed")) and is_equal_approx(float(member.get("current_hp")), 1.0) and float(member.get("invincible_time_left")) >= 3.0
	_check(standing and not bool(_manager.get("failed")), "C058 全员倒地后全队1血复起、3秒无敌、不判负")
	_check(CollectibleCatalog.team_revive_charges() == 0 and CollectibleCatalog.status_text("C058") == "已损坏，失去效果。", "C058 触发后损坏")
	_manager.call("_on_all_waves_cleared")
	_manager.set("_combat_cleared", false)
	_check(CollectibleCatalog.team_revive_charges() == 0, "C058 清场与换房不修复")
	for member: Node in _members:
		member.call("force_down")
	_check(bool(_manager.get("failed")), "C058 损坏后全员倒地正常判负")

## C059：主控致命伤害免疫并还原护盾、3秒无敌；每房一次，非主控不受保护。
func _lethal_guard_case() -> void:
	_reset(["C059"])
	var w: Node2D = _members[0] as Node2D
	var ks: Node2D = _members[1] as Node2D
	w.set("current_hp", 1.0)
	w.set("shield_cells", 0.5)
	w.call("take_damage", 5.0, &"direct")
	_check(not bool(w.get("is_downed")) and is_equal_approx(float(w.get("current_hp")), 1.0) and is_equal_approx(float(w.get("shield_cells")), 0.5), "C059 主控免疫致命伤害，生命与护盾保持受击前")
	_check(bool(w.get("is_invincible")) and is_equal_approx(float(w.get("invincible_time_left")), 3.0), "C059 获得3秒无敌")
	w.set("is_invincible", false)
	w.set("invincible_time_left", 0.0)
	w.set("shield_cells", 0.0)
	w.set("current_hp", 2.0)
	w.call("take_damage", 1.0, &"direct")
	_check(not bool(w.get("is_downed")) and float(w.get("current_hp")) < 2.0, "C059 非致命伤害照常扣血")
	w.set("is_invincible", false)
	w.set("invincible_time_left", 0.0)
	w.call("take_damage", 5.0, &"direct")
	_check(bool(w.get("is_downed")), "C059 同房第二次致命伤害正常倒地")
	_reset(["C059"])
	ks.set("current_hp", 1.0)
	ks.call("take_damage", 5.0, &"direct")
	_check(bool(ks.get("is_downed")), "C059 不保护非主控队员")
	_reset(["C059"])
	_gs.get("collectible_run_state")["lethal_guard_rooms"] = {_gs.call("collectible_room_key", _room.scene_file_path): 1}
	_gs.get("collectibles")["C059"] = 2
	w.set("current_hp", 1.0)
	w.call("take_damage", 5.0, &"direct")
	_check(not bool(w.get("is_downed")), "C059 复制后每房次数随份数增加")

## C060：救援完成以1.5生命起身；清场起身仍为1血。
func _rescue_health_case() -> void:
	_reset(["C060"])
	var w: Node2D = _members[0] as Node2D
	var ks: Node2D = _members[1] as Node2D
	var skull: Node2D = _members[2] as Node2D
	w.call("force_down")
	w.global_position = Vector2(200, 200)
	ks.global_position = Vector2(212, 200)
	skull.global_position = Vector2(460, 200)
	_manager.call("_update_rescue", 30.0)
	_check(not bool(w.get("is_downed")) and is_equal_approx(float(w.get("current_hp")), 1.5), "C060 救援起身生命为1.5")
	skull.call("force_down")
	_manager.call("_on_all_waves_cleared")
	_check(not bool(skull.get("is_downed")) and is_equal_approx(float(skull.get("current_hp")), 1.0), "C060 不影响清场起身")

## C061：经统一入账获得时，上限+1/护盾上限-1，站立队员当前生命+1，倒地者不变，护盾截断。
func _trade_case() -> void:
	_reset([])
	var w: Node2D = _members[0] as Node2D
	var ks: Node2D = _members[1] as Node2D
	var skull: Node2D = _members[2] as Node2D
	var base_max: int = int(w.call("get_max_health"))
	var base_shield: int = int(_gs.call("get_max_shield_cells", "w"))
	w.set("current_hp", float(base_max) - 1.0)
	w.set("shield_cells", float(base_shield))
	ks.set("current_hp", float(ks.call("get_max_health")))
	skull.call("force_down")
	_check(CollectibleCatalog.grant("C061") == "C061", "C061 统一入账")
	_check(int(w.call("get_max_health")) == base_max + 1 and int(_gs.call("get_max_shield_cells", "w")) == base_shield - 1, "C061 生命上限+1、护盾上限-1")
	_check(is_equal_approx(float(w.get("current_hp")), float(base_max)), "C061 获得时当前生命同步+1")
	_check(is_equal_approx(float(ks.get("current_hp")), float(ks.call("get_max_health"))), "C061 满血队员随上限+1")
	_check(bool(skull.get("is_downed")) and float(skull.get("current_hp")) == 0.0, "C061 倒地队员不变")
	_check(is_equal_approx(float(w.get("shield_cells")), float(base_shield - 1)), "C061 当前护盾截断到新上限")

## C063：晕眩每满1秒结算1次法术伤害，刚晕眩不立即结算，晕眩结束清空不足1秒的进度。
func _stun_shock_case() -> void:
	_reset(["C063"])
	var enemy: Node2D = _spawn_enemy(Vector2(600, 600))
	var tick: float = float(enemy.call("resolve_received_damage", 1.0, &"spell"))
	enemy.call("apply_stun", 3.0)
	_combat().call("advance_target", enemy, 0.6)
	_check(is_equal_approx(float(enemy.get("current_hp")), 999.0), "C063 不足1秒不结算")
	_combat().call("advance_target", enemy, 0.5)
	_check(is_equal_approx(float(enemy.get("current_hp")), 999.0 - tick), "C063 满1秒结算1次法术伤害")
	enemy.get("status").call("clear")
	_combat().call("advance_target", enemy, 0.1)
	enemy.call("apply_stun", 3.0)
	_combat().call("advance_target", enemy, 0.95)
	_check(is_equal_approx(float(enemy.get("current_hp")), 999.0 - tick), "C063 晕眩结束清空进度，不跨次累计")
	_gs.set("collectibles", {})
	_combat().call("advance_target", enemy, 2.0)
	_check(is_equal_approx(float(enemy.get("current_hp")), 999.0 - tick), "C063 未持有不结算")
	enemy.queue_free()

## C064：新倒地瞬间（含主控）对全体敌人造成5点真实伤害；共享10秒冷却，同帧多人倒地只触发一次。
func _alarm_case() -> void:
	_reset(["C064"])
	var enemy: Node2D = _spawn_enemy(Vector2(620, 600))
	_members[0].call("force_down")
	_check(is_equal_approx(float(enemy.get("current_hp")), 994.0), "C064 主控倒地触发5点真实伤害")
	_members[1].call("force_down")
	_check(is_equal_approx(float(enemy.get("current_hp")), 994.0), "C064 冷却内再次倒地不触发")
	_combat().call("advance_party", 10.0)
	_members[1].call("revive")
	_members[1].call("force_down")
	_check(is_equal_approx(float(enemy.get("current_hp")), 989.0), "C064 冷却结束后再次触发")
	enemy.queue_free()

## C065：复制本件之前最后获得的一件，数值按份数叠加；没有前一件时无效果；热水壶不计入顺序。
func _copy_case() -> void:
	_reset([])
	_check(CollectibleCatalog.grant("C065") == "C065" and CollectibleCatalog.status_text("C065") == "没有可复制的藏品。", "C065 无前一件时无效果")
	_reset([])
	var w: Node2D = _members[0] as Node2D
	var base_max: int = int(w.call("get_max_health"))
	CollectibleCatalog.grant("C011")
	CollectibleCatalog.grant("C011")
	_check(int(_gs.get("collectibles").get("hot_water_kettle", 0)) == 1, "重复唯一藏品改发热水壶")
	CollectibleCatalog.grant("C065")
	_check(int(_gs.get("collectibles")["C011"]) == 2 and int(w.call("get_max_health")) == base_max + 2, "C065 复制 C011（跳过热水壶），生命上限按份数叠加")
	_check(CollectibleCatalog.status_text("C065") == "已复制：医疗补给。", "C065 详情显示复制对象")
	_check(not CollectibleCatalog.acquisition_order().has("hot_water_kettle"), "热水壶不进入获得顺序")
	_reset([])
	## C058 危机门槛4级：低于门槛统一入账改发热水壶，达到后正常入账。
	_check(CollectibleCatalog.grant("C058") == "hot_water_kettle", "C058 低于危机门槛改发热水壶")
	_reset([])
	_gs.set("crisis_level", 4)
	CollectibleCatalog.grant("C058")
	_gs.get("collectible_run_state")["used"] = {"C058": 1}
	CollectibleCatalog.grant("C065")
	_check(CollectibleCatalog.team_revive_charges() == 1, "C065 复制已损坏的 C058 得到一次新次数")
	_gs.set("crisis_level", CrisisLevel.default_level())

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
	_catalog_case()
	_team_revive_case()
	_lethal_guard_case()
	_rescue_health_case()
	_trade_case()
	_stun_shock_case()
	_alarm_case()
	_copy_case()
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
	## 与 test_rescue_collectibles 相同：等正式房的淡出/BGM 计时结束再退出
	await create_timer(3.7).timeout
	var audio_manager: Node = root.get_node_or_null("AudioManager")
	if audio_manager != null:
		audio_manager.call("stop_bgm")
	await create_timer(0.1).timeout
	print("SURVIVAL_COLLECTIBLES checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
