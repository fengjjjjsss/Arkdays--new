## ===== 碎骨·撤收 I/II 专项：真实受伤回执、内部触发CD、下台完成时序、有限榴弹返还与跨房状态 =====
## 运行: godot --headless --path . --script res://_tools/tests/actors/test_skull_withdrawal.gd
##
## 用三人碎骨训练场的真实 SkullActor、真实高台、真实 take_damage 与 request_platform_toggle 入口；
## 时序用固定 delta 逐帧推进碎骨自身 _physics_process（与战斗同一计时），迷彩概率注入固定 roll。不读写正式存档。
extends SceneTree

const STEP: float = 1.0 / 60.0 ## 固定帧长

var _checks: int = 0
var _failures: int = 0
var _gs: Node = null
var _room: Node = null
var _skull: Node2D = null
var _members: Array = []
var _roll: float = 0.9 ## 注入给迷彩的固定 roll

## autoload 就绪后载入训练场。
func _initialize() -> void:
	call_deferred("_run")

## 断言计数；失败用 push_error 让执行器识别。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("SKULL_WITHDRAWAL_FAIL: " + label)

## 注入的迷彩掷骰。
func _next_roll() -> float:
	return _roll

## 停止房间、AI 与角色自动帧，测试只手动推进碎骨。
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	for actor: Node in _members:
		actor.set_physics_process(false)
		actor.set("ai_move_input", Vector2.ZERO)
		actor.set("ai_shoot_input", Vector2.ZERO)
		actor.set("is_controlled", false)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)

## 训练场内的地图高台。
func _platform() -> Node2D:
	for node: Node in _room.find_children("*", "StaticBody2D", true, false):
		if node.has_method("try_mount"):
			return node as Node2D
	return null

## 正式入口登台；跳过上台过渡与共享冷却，便于从干净状态开始。
func _mount() -> void:
	if not bool(_skull.get("is_elevated")):
		_skull.set("mount_cooldown", 0.0)
		_skull.set("_transition_left", 0.0)
		_skull.set("global_position", _platform().global_position + Vector2(0, 24))
		await physics_frame
		_check(bool(_skull.call("request_platform_toggle")) and bool(_skull.get("is_elevated")), "正式入口登台")
	_skull.set("_transition_left", 0.0)
	_skull.set("mount_cooldown", 0.0)

## 恢复固定生命/护盾并清除保护与撤收状态。
func _prime(hp: float = 2.0, shield: float = 0.0) -> void:
	_skull.set("current_hp", hp)
	_skull.set("shield_cells", shield)
	_skull.set("is_invincible", false)
	_skull.set("invincible_time_left", 0.0)
	_skull.set("dodge_protection_left", 0.0)
	(_skull.get("status") as ActorStatus).break_stealth()

## 清空撤收内部状态（模拟冷却已就绪）。
func _ready_withdrawal() -> void:
	_skull.set("withdrawal_cooldown_left", 0.0)
	_skull.set("_withdrawal_cooldown_total", 0.0)
	_skull.set("withdrawal_window_left", 0.0)

## 在共享冷却 5 秒时吃一击，返回是否清除了共享冷却（即触发）。
func _hit_clears(amount: float = 1.0, kind: StringName = &"direct", hp: float = 2.0, shield: float = 0.0) -> bool:
	_prime(hp, shield)
	_skull.set("mount_cooldown", 5.0)
	var before: int = int(_skull.get("withdrawal_triggers"))
	_skull.call("take_damage", amount, kind)
	var triggered: bool = int(_skull.get("withdrawal_triggers")) == before + 1
	_check(triggered == is_zero_approx(float(_skull.get("mount_cooldown"))), "触发计数与共享冷却清除一致")
	return triggered

## 逐帧推进碎骨自身物理帧。
func _step(seconds: float, delta: float = STEP) -> void:
	var frames: int = int(round(seconds / delta))
	for frame: int in range(frames):
		_skull.call("_physics_process", delta)

## 数据与候选资格：两级、稀有度1/3、II需I、无III。
func _data() -> void:
	_check(EffectCatalog.levels_of("sk_withdrawal") == [1, 2], "撤收两级系列 sk_withdrawal，没有III")
	_check(int(EffectCatalog.rarity("sk_withdrawal", 1)) == 1 and int(EffectCatalog.rarity("sk_withdrawal", 2)) == 3, "稀有度 1 / 3")
	_check(is_equal_approx(EffectCatalog.stat("sk_withdrawal", 1, "withdrawal_interval"), 8.0) and is_equal_approx(EffectCatalog.stat("sk_withdrawal", 2, "withdrawal_interval"), 4.0), "触发间隔 8 / 4 秒（II 替换 I）")
	_check(EffectCatalog.stat("sk_withdrawal", 1, "withdrawal_grenade_window") == 0.0 and is_equal_approx(EffectCatalog.stat("sk_withdrawal", 2, "withdrawal_grenade_window"), 2.0), "只有 II 带2秒下台返还窗口")
	var request: Dictionary = {"stage": "final", "chapter": 2, "pool_type": "build", "unlocked": {"w": false, "kingslayer": false, "skull": true}, "role_effects": {"skull": {}}}
	var ids: Array[String] = _ids(request)
	_check(ids.has("sk_withdrawal_1") and ids.has("sk_withdrawal_2"), "I 无跨系列前置；II 可直出")
	request["role_effects"] = {"skull": {"sk_withdrawal": 1}}
	_check(_ids(request).has("sk_withdrawal_2"), "已有 I 可出 II")
	_check(bool(_gs.call("grant_effect", "sk_withdrawal_2")), "碎骨可跳过 I 直接获得 II")
	(_gs.call("get_role_effects", "skull") as Dictionary).erase("sk_withdrawal")

## 候选 effect_id。
func _ids(request: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for row: Variant in EffectPoolEngine.candidate_weights(request):
		result.append(str((row as Dictionary)["effect_id"]))
	return result

## 撤收I：真实受伤回执与各类不触发情形。
func _trigger() -> void:
	await _mount()
	_check(not _hit_clears(), "未持有撤收：高台受伤不清共享冷却")
	_check(bool(_gs.call("grant_effect", "sk_withdrawal_1")), "授予撤收I")
	_ready_withdrawal()
	_check(_hit_clears(), "撤收I：高台实际扣生命清除共享冷却")
	_check(is_equal_approx(float(_skull.get("withdrawal_cooldown_left")), 8.0) and is_zero_approx(float(_skull.get("withdrawal_window_left"))), "开始8秒内部触发CD；I 无返还窗口")
	_check(not _hit_clears(), "内部CD内再次受伤不触发")
	_skull.call("_update_withdrawal_cooldown", 7.9)
	_check(not _hit_clears(), "7.9秒时仍在CD内")
	_skull.call("_update_withdrawal_cooldown", 0.11)
	_check(_hit_clears(2.0, &"direct", 2.0, 1.0) and is_equal_approx(float(_skull.get("shield_cells")), 0.0) and is_equal_approx(float(_skull.get("current_hp")), 2.0), "CD到期后只扣护盾同样触发")
	_ready_withdrawal()
	_check(not _hit_clears(3.0, &"melee"), "台上近战免疫不触发")
	_prime()
	_skull.set("is_invincible", true)
	_skull.set("invincible_time_left", 1.0)
	_skull.set("mount_cooldown", 5.0)
	_skull.call("take_damage", 1.0, &"direct")
	_check(is_equal_approx(float(_skull.get("mount_cooldown")), 5.0), "无敌期间不触发")
	_gs.set("explosion_resistance", 1)
	_check(not _hit_clears(1.0, &"explosion"), "结算为0的伤害不触发")
	_gs.set("explosion_resistance", 0)
	_skull.set("camouflage_roll_source", Callable(self, "_next_roll"))
	_gs.call("grant_effect", "sk_camouflage_1")
	_roll = 0.0
	_check(not _hit_clears(), "迷彩闪避成功不触发")
	_roll = 0.9
	_check(_hit_clears(), "迷彩失败且实际受伤时触发")
	_ready_withdrawal()
	for level: int in [1, 2, 3]:
		_gs.call("grant_effect", "sk_ambush_%d" % level)
	_prime()
	_skull.call("apply_stealth", 5.0)
	_skull.set("mount_cooldown", 5.0)
	_skull.call("take_damage", 1.0, &"direct")
	_check(is_equal_approx(float(_skull.get("mount_cooldown")), 5.0) and is_zero_approx(float(_skull.get("withdrawal_cooldown_left"))), "伏击III 抵消的攻击不触发、不消耗CD")
	_skull.set("mount_cooldown", 0.0)
	_prime()
	var before: int = int(_skull.get("withdrawal_triggers"))
	_skull.call("take_damage", 1.0, &"direct")
	_check(int(_skull.get("withdrawal_triggers")) == before + 1 and is_equal_approx(float(_skull.get("withdrawal_cooldown_left")), 8.0), "原共享CD已为0也算一次有效触发并开始CD")
	_ready_withdrawal()
	_skull.set("is_controlled", true)
	_check(_hit_clears(), "主控碎骨同样触发")
	_skull.set("is_controlled", false)
	_ready_withdrawal()
	## 地面无效
	_skull.set("_transition_left", 0.0)
	_skull.set("mount_cooldown", 0.0)
	_check(bool(_skull.call("request_platform_toggle")) and not bool(_skull.get("is_elevated")), "正式入口下台")
	_skull.set("_transition_left", 0.0)
	_ready_withdrawal()
	_check(not _hit_clears(), "地面受伤不触发")
	## 致死倒地：不清CD、不恢复资源
	await _mount()
	_ready_withdrawal()
	_check(not _hit_clears(5.0, &"direct", 0.5, 0.0) and bool(_skull.get("is_downed")), "致死倒地不触发")
	_skull.call("revive")
	_prime()

## 撤收II：时序窗口、有限库存返还、强制掉台与升级换算。
func _window() -> void:
	await _mount()
	_check(bool(_gs.call("grant_effect", "sk_withdrawal_2")), "授予撤收II")
	var capacity: int = int(_gs.call("get_skill_capacity", "skull"))
	## 1.8秒起手、恰2.0秒完成：返还
	await _mount()
	_ready_withdrawal()
	_check(_hit_clears() and is_equal_approx(float(_skull.get("withdrawal_cooldown_left")), 4.0) and is_equal_approx(float(_skull.get("withdrawal_window_left")), 2.0), "II：4秒CD并开启2秒窗口")
	_skull.set("grenade_charges", capacity - 1)
	_skull.set("grenade_recharge", 0.0)
	_step(1.8)
	var refunds: int = int(_skull.get("withdrawal_refunds"))
	_check(bool(_skull.call("request_platform_toggle")), "1.8秒按下下台")
	_check(int(_skull.get("grenade_charges")) == capacity - 1, "下台起手本身不返还")
	_step(0.2)
	_check(int(_skull.get("grenade_charges")) == capacity and int(_skull.get("withdrawal_refunds")) == refunds + 1, "恰2.0秒完成下台：返还1格")
	_check(is_zero_approx(float(_skull.get("withdrawal_window_left"))), "完成后机会被消费")
	## 1.9秒起手、2.1秒完成：不返还
	await _mount()
	_ready_withdrawal()
	_hit_clears()
	_skull.set("grenade_charges", capacity - 1)
	_step(1.9)
	_skull.call("request_platform_toggle")
	_step(0.2)
	_check(int(_skull.get("grenade_charges")) == capacity - 1, "1.9秒起手、2.1秒完成：超时不返还")
	## 大 delta 跨帧：按时间交叉判定
	await _mount()
	_ready_withdrawal()
	_hit_clears()
	_skull.set("grenade_charges", capacity - 1)
	_step(1.75, 1.75)
	_skull.call("request_platform_toggle")
	_step(0.5, 0.5)
	_check(int(_skull.get("grenade_charges")) == capacity, "大delta：剩0.25秒起手、0.2秒过渡在截止前完成 → 返还")
	await _mount()
	_ready_withdrawal()
	_hit_clears()
	_skull.set("grenade_charges", capacity - 1)
	_step(1.85, 1.85)
	_skull.call("request_platform_toggle")
	_step(0.5, 0.5)
	_check(int(_skull.get("grenade_charges")) == capacity - 1, "大delta：剩0.15秒起手、过渡在截止后完成 → 不返还")
	## 满格：不超上限且机会被消费
	await _mount()
	_ready_withdrawal()
	_hit_clears()
	_skull.set("grenade_charges", capacity)
	_skull.call("request_platform_toggle")
	_step(0.2)
	_check(int(_skull.get("grenade_charges")) == capacity and is_zero_approx(float(_skull.get("withdrawal_window_left"))), "满格不超上限，机会仍消费")
	## 高台强化无限(-1) → 下台重建有限库存后不变0、不重复补
	await _mount()
	_ready_withdrawal()
	_skull.set("form_buff_time_left", 5.0)
	_skull.call("_sync_grenade_mode")
	_check(int(_skull.get("grenade_charges")) == -1, "高台强化为无限哨兵-1")
	_hit_clears()
	_skull.call("request_platform_toggle")
	_step(0.2)
	_check(int(_skull.get("grenade_charges")) == capacity, "无限→有限重建后恢复进入无限前的库存（本夹具进入时为满格），不出现0或超上限")
	## S8：进入无限前只剩一格 → 退出后不补满；这份缺格让撤收II返还第一次真正生效
	_skull.set("form_buff_time_left", 0.0)
	await _mount()
	_ready_withdrawal()
	_skull.set("grenade_charges", 1)
	_skull.set("grenade_recharge", 0.0)
	_skull.set("form_buff_time_left", 5.0)
	_skull.call("_sync_grenade_mode")
	_check(int(_skull.get("grenade_charges")) == -1, "进入无限前先快照1格再转无限哨兵-1")
	_hit_clears()
	_check(bool(_skull.call("request_platform_toggle")), "强化期持撤收II窗口合法下台")
	_check(int(_skull.get("grenade_charges")) == 1, "退出无限态恢复进入前的1格（不借切换刷满）")
	var continuous_before: int = int(_skull.get("withdrawal_refunds"))
	_step(0.2)
	_check(int(_skull.get("grenade_charges")) == 2 and int(_skull.get("withdrawal_refunds")) == continuous_before + 1, "恢复出的缺格让撤收II返还1格真正生效")
	_skull.set("form_buff_time_left", 0.0)
	## 进度规则：返还补满时清空进度
	await _mount()
	_ready_withdrawal()
	_hit_clears()
	_skull.set("grenade_charges", capacity - 1)
	_skull.set("grenade_recharge", 2.0)
	_skull.call("request_platform_toggle")
	_step(0.2)
	_check(int(_skull.get("grenade_charges")) == capacity and is_zero_approx(float(_skull.get("grenade_recharge"))), "补满后沿用满格进度归零")
	## 强制掉台/倒地：机会清除，不冒充合法完成；复活不刷新CD
	await _mount()
	_ready_withdrawal()
	_hit_clears()
	_skull.set("grenade_charges", capacity - 1)
	_skull.call("force_down")
	_check(is_zero_approx(float(_skull.get("withdrawal_window_left"))) and not bool(_skull.get("is_elevated")), "倒地强制离台清除机会")
	var cooldown: float = float(_skull.get("withdrawal_cooldown_left"))
	_skull.call("revive")
	_step(0.5)
	_check(int(_skull.get("grenade_charges")) == capacity - 1, "强制离台不返还")
	_check(float(_skull.get("withdrawal_cooldown_left")) > 0.0 and float(_skull.get("withdrawal_cooldown_left")) < cooldown, "复活不把内部CD刷新为可立即触发（按战斗时间继续递减）")
	_prime()
	## 不自动下台
	await _mount()
	_ready_withdrawal()
	_hit_clears()
	_step(2.5)
	_check(bool(_skull.get("is_elevated")), "撤收不会自动下台")

## I→II 升级保留已过时间；跨房保存剩余CD、清除短机会；重置成员清零。
func _state() -> void:
	_gs.set("role_effect_levels", {"skull": {"sk_withdrawal": 1}})
	await _mount()
	_ready_withdrawal()
	_hit_clears()
	_skull.call("_update_withdrawal_cooldown", 1.0)
	_check(is_equal_approx(float(_skull.get("withdrawal_cooldown_left")), 7.0), "I：8秒CD过1秒剩7秒")
	_gs.call("grant_effect", "sk_withdrawal_2")
	_skull.call("_update_withdrawal_cooldown", 0.0)
	_check(is_equal_approx(float(_skull.get("withdrawal_cooldown_left")), 3.0), "升级II：已过1秒按4秒上限换算为剩3秒，不额外返还")
	_skull.set("withdrawal_window_left", 1.5)
	var saved: Dictionary = _skull.call("capture_role_state")
	_check(is_equal_approx(float(saved.get("withdrawal_cooldown", -1.0)), 3.0), "跨房快照保存剩余战斗秒数")
	_skull.call("reset_member")
	_check(is_zero_approx(float(_skull.get("withdrawal_cooldown_left"))), "重置成员（新局）清零")
	_skull.call("restore_role_state", saved)
	_check(is_equal_approx(float(_skull.get("withdrawal_cooldown_left")), 3.0) and is_zero_approx(float(_skull.get("withdrawal_window_left"))), "恢复后CD保留、II短机会不跨房")
	var typed_members: Array[Node2D] = []
	for actor: Node in _members:
		typed_members.append(actor as Node2D)
	_gs.call("save_squad", typed_members, "w")
	var states: Dictionary = _gs.get("squad_member_states")
	var carried: Dictionary = (states.get("skull", states.get("skullshatterer", {})) as Dictionary)
	_check(is_equal_approx(float((carried.get("role_state", {}) as Dictionary).get("withdrawal_cooldown", -1.0)), 3.0), "GameState 角色跨房状态链携带撤收CD")
	_check(not FileAccess.file_exists("user://p2_withdrawal_probe.json"), "不写永久档案")

## 主流程。
func _run() -> void:
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	var packed: PackedScene = load("res://scene/skull_squad_test.tscn") as PackedScene
	_room = packed.instantiate()
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_members = _room.get("members")
	for actor: Node in _members:
		if actor.get("role_id") == "skullshatterer":
			_skull = actor as Node2D
	_check(_skull != null and _platform() != null, "训练场有碎骨与高台")
	if _skull == null or _platform() == null:
		await _finish()
		return
	_freeze()
	_data()
	await _trigger()
	_gs.set("role_effect_levels", {"skull": {"sk_withdrawal": 1}})
	await _window()
	await _state()
	await _finish()

## 清理并退出。
func _finish() -> void:
	if _gs != null:
		_gs.call("reset_run")
	if is_instance_valid(_room):
		_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.2).timeout
	print("SKULL_WITHDRAWAL checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
