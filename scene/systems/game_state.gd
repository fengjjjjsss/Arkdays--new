## ===== Run state and room-entry retry checkpoint =====
extends Node

var current_level_index: int = 0 ## Current room in the complete run.
var floor1_parallel_path: String = "" ## 第一层平行图本局只抽一次，重试不换图。
var campaign_dialogue_seen: Dictionary = {} ## 旁支剧情 story_id -> true：完整播完才写入，重试保留，新局清零。
var early_floor_route_state: Dictionary = {} ## 第二、三层种子与实际选图，重试回到入房节点。
var chapter4_route_state: Dictionary = {} ## 第四章固定种子、已选地图与房间深度。
var chapter5_route_state: Dictionary = {} ## 第五层测试选路：visited 已走图、offered 上房出口候选、plan 显式路径串（随中断局保存，新局清空）。
var floor5_route_state: Dictionary = {} ## 第五层正式十一房路线：种子、已走房间与深度；重试回到入房节点。
var battle_layer3_route_state: Dictionary = {} ## 战斗模式第三层八房路线：种子、已走房间与深度；重试回到入房节点。
var chapter4_bank_run: Dictionary = {} ## 存钱限额、故障和提款次数只按整局累计，重试不回退。
var chapter4_events: Dictionary = {} ## room loot_key -> 事件交易与抽奖账本；重试保留，新局清空。
var chapter4_shops: Dictionary = {} ## 房间商店库存、购买和刷新记录，本局重试保留。
var chapter4_loot: Dictionary = {} ## room_key -> 冻结据点、清单、候选与领取记录；重试保留。
var originium_ingots: int = 0: set = _set_originium_ingots ## 本局源石锭，跨房与重试保留，新局清零；每次变动都记入流水。
var ingot_ledger: Array[String] = [] ## 本局源石锭流水，每笔为“来源、说明、变动、余额、房间、秒数”的制表符行；随中断局保存，新局清零。
const INGOT_LEDGER_LIMIT: int = 4000 ## 流水条数上限，超出丢弃最早记录。
var _ingot_source: String = "" ## 下一次变动的来源，记账后清空。
var _ingot_detail: String = "" ## 下一次变动的补充说明。
var _ingot_room: String = "" ## 下一次变动的房间身份，空时取当前场景。
var _ingot_ledger_muted: bool = false ## 新局清零、跳关与读档恢复时不记流水。
var collectibles: Dictionary = {} ## 全队藏品 id -> 数量，独立于角色 Build。
var collectible_boss_claims: Dictionary = {} ## Boss本局战斗掉落判定，重试不回滚。
var collectible_insurance_rooms: Dictionary = {} ## 入房护盾已发身份，检查点重建不重复补盾。
var collectible_elite_claims: Dictionary = {} ## C014 精英出生身份领取记录；重试不回滚，防重复刷币。
var collectible_run_state: Dictionary = {} ## C058-C065 运行账本：获得顺序、已用次数、每房免死与复制记录；重试不回滚，新局清空。
var chapter4_fallback_counts: Dictionary = {} ## 角色默认微量成长次数，每次攻速与移速各 +0.1%。
var role_max_health_bonus: Dictionary = {} ## 事件永久生命上限 role -> 点数（饮料机），重试不回滚，新局清零。
const SCOUT_LEDGER: String = "run:scout" ## 先行一步账目在chapter4_events中的键：暂离角色、归队层与是否已归队。
var player_hp: float = -1.0 ## Negative means a fresh full-health player.
var player_shield: float = 0.0 ## Carried shield cells.
var damage_bonus: int = 0 ## Permanent projectile damage bonus, capped at three.
var speed_bonus: float = 0.0 ## Permanent movement multiplier bonus.
var fire_bonus: float = 0.0 ## Permanent firing multiplier bonus.
var explosion_resistance: int = 0 ## Shared permanent explosion damage reduction, capped at one.
var skill_capacity_upgrade: bool = false ## One shared storage upgrade per run.
var shield_capacity_upgrade: bool = false ## One shared shield capacity upgrade.
var role_effect_levels: Dictionary = {} ## 每角色已有效果（覆盖式）：role -> {series_id: level}；只增不减。
var effect_drawback_removals: Dictionary = {} ## 已移除负面的系列；保留等级与正面效果，本局后续升级沿用。
const ROLE_EFFECT_PREFIX: Dictionary = {"w": "w", "kingslayer": "ks", "skull": "sk"} ## 系列 id 的角色前缀。
var _w_bomb_override: bool = false ## DevMenu/测试的手动解锁（正式获取途径是"惊喜I"）
## W 的小丑盒子是否可用：**惊喜I 才解锁**（用户口径：拿到惊喜之前 W 没有这个技能）。
## 写成带 setter 的属性，让 `w_bomb_unlocked = true` 这类手动解锁继续可用（DevMenu/测试）。
var w_bomb_unlocked: bool:
	get:
		return _w_bomb_override or has_effect("w", "surprise")
	set(value):
		_w_bomb_override = value
var w_equipment_state: Dictionary = {} ## Single-player and squad rooms share W equipment carry.
var claimed_rewards: Array[String] = [] ## Each reward room is consumed once.
## 奖励房效果池：保护/防饿死计数（跨池累计）与"每间房已完成的池数"（防止死一次重摇池子刷词条）。
var effect_pool_state: Dictionary = {} ## {"protection":{},"lv4_protection":{},"starvation":{}}
var effect_pool_progress: Dictionary = {} ## reward_id -> 已完成池数
var effect_pool_current: Dictionary = {} ## 当前池缓存 {"room","index","effect_ids"}（重试不重摇）
var lv4_pools_enabled: bool = false ## 早层奖励请求的Lv4资格；前三层禁止稀有度4，保持false
var room_checkpoint: Dictionary = {} ## State on room entry, used by retry.
var skullshatterer_unlocked: bool = false ## 碎骨战后招募，跨房与重试保留。
var kingslayer_unlocked: bool = false ## Only the completed 0-4 story explicitly recruits Kingslayer.
var squad_member_states: Dictionary = {} ## Role-keyed room carry: HP, shield and downed state.
var squad_controlled_role: String = "w" ## Human-controlled role carried to the next room.
var squad_formation: String = "spread" ## Shared formation choice carried across rooms.
var squad_support_order: String = "attack" ## 我方小兵号令（长按F切换）：attack 进攻 / defend 防守；与阵型一起跨房携带。
var run_play_seconds: float = 0.0 ## 本局实际游玩时间（暂停不计），随存档保存、结算显示。
var run_timer_active: bool = false ## 由 SaveManager 在开局/读档时打开；标题与结算界面不计时。
var unlock_run_progress: Dictionary = {} ## 永久解锁的单局统计（源石锭最高持有、难图精英等）；随槽位存档，新局清零。
var run_unlocks: Array[String] = [] ## 本局新达成的永久解锁条目 id，结算页"本局解锁"读取。
var crisis_level: int = 2 ## 本局危机等级（0—5），开局选定、整局固定，随中断局保存；直达试玩沿用默认值。
var run_mode: String = "story" ## 本局模式（RunMode.STORY／BATTLE），正式开局按危机等级设定；直达试玩与旧中断局为剧情模式。
var crisis_unlocked_this_run: int = -1 ## 本局通关新解锁的危机等级，结算页提示用；不存档。
var _challenger_bosses: Dictionary = {} ## 挑战者：已真实结束第一阶段的领袖 instance_id -> WeakRef；房内临时，不存档。
var suspended_effect_roles: Dictionary = {} ## 倒地角色 -> true：其效果暂时失效，救起恢复；由队伍逐帧同步，房内临时，不存档。
const OWNED_WHILE_DOWNED: Array[String] = ["rescue_duration_scale"] ## 倒地暂停的例外：作用于倒地状态本身的代价。

## 只在树未暂停时累计本局时间（本节点随树暂停）。
func _process(delta: float) -> void:
	if run_timer_active:
		run_play_seconds += delta

## Reset every run-owned effect for a new game or debug jump.
func reset_run() -> void:
	current_level_index = 0
	run_play_seconds = 0.0
	crisis_level = CrisisLevel.default_level()
	run_mode = RunMode.STORY
	crisis_unlocked_this_run = -1
	unlock_run_progress.clear()
	run_unlocks.clear()
	floor1_parallel_path = ""
	campaign_dialogue_seen.clear()
	early_floor_route_state.clear()
	chapter4_route_state.clear()
	chapter5_route_state.clear()
	floor5_route_state.clear()
	battle_layer3_route_state.clear()
	chapter4_loot.clear()
	chapter4_shops.clear()
	chapter4_events.clear()
	chapter4_bank_run.clear()
	_ingot_ledger_muted = true
	originium_ingots = 0
	_ingot_ledger_muted = false
	ingot_ledger.clear()
	collectibles.clear()
	collectible_elite_claims.clear()
	collectible_boss_claims.clear()
	collectible_insurance_rooms.clear()
	collectible_run_state.clear()
	chapter4_fallback_counts.clear()
	role_max_health_bonus.clear()
	player_hp = -1
	player_shield = 0
	damage_bonus = 0
	speed_bonus = 0.0
	fire_bonus = 0.0
	explosion_resistance = 0
	skill_capacity_upgrade = false
	shield_capacity_upgrade = false
	role_effect_levels.clear()
	effect_drawback_removals.clear()
	effect_pool_state.clear()
	effect_pool_progress.clear()
	effect_pool_current.clear()
	_w_bomb_override = false
	w_equipment_state.clear()
	claimed_rewards.clear()
	room_checkpoint.clear()
	skullshatterer_unlocked = false
	kingslayer_unlocked = false
	squad_member_states.clear()
	squad_controlled_role = "w"
	squad_formation = "spread"
	squad_support_order = "attack"
	_challenger_bosses.clear()
	suspended_effect_roles.clear()

## 带来源的源石锭增减：正数为收入、负数为支出；room 为空时记当前场景。
func add_ingots(amount: int, source: String, detail: String = "", room: String = "") -> void:
	_ingot_source = source
	_ingot_detail = detail
	_ingot_room = room
	originium_ingots += amount

## 源石锭唯一落值入口：先算变动再写流水，来源标签用后即清。
func _set_originium_ingots(value: int) -> void:
	var delta: int = value - originium_ingots
	originium_ingots = value
	var source: String = _ingot_source
	var detail: String = _ingot_detail
	var room: String = _ingot_room
	_ingot_source = ""
	_ingot_detail = ""
	_ingot_room = ""
	if delta == 0 or _ingot_ledger_muted:
		return
	if source.is_empty():
		source = "未标注"
		detail = _ingot_caller()
	if room.is_empty():
		room = _ingot_scene()
	ingot_ledger.append("%s\t%s\t%+d\t%d\t%s\t%.0f" % [source, detail, delta, value, room, run_play_seconds])
	if ingot_ledger.size() > INGOT_LEDGER_LIMIT:
		ingot_ledger.remove_at(0)

## 未标注来源时取调用方脚本与函数名（仅调试构建有调用栈，发布版留空）。
func _ingot_caller() -> String:
	for frame: Dictionary in get_stack():
		var source_path: String = str(frame.get("source", ""))
		if not source_path.ends_with("game_state.gd"):
			return "%s:%s" % [source_path.get_file(), str(frame.get("function", ""))]
	return ""

## 当前场景文件名，作为未指明房间时的位置。
func _ingot_scene() -> String:
	if not is_inside_tree() or get_tree().current_scene == null:
		return ""
	return get_tree().current_scene.scene_file_path.get_file().get_basename()

## 流水文本：先按来源汇总收入与支出，再列逐笔明细，供结算落盘与诊断脚本读取。
func ingot_ledger_text() -> String:
	var income: Dictionary = {}
	var spent: Dictionary = {}
	var order: Array[String] = []
	for line: String in ingot_ledger:
		var parts: PackedStringArray = line.split("\t")
		if parts.size() < 3:
			continue
		var source: String = parts[0]
		var delta: int = parts[2].trim_prefix("+").to_int()
		if not order.has(source):
			order.append(source)
		if delta > 0:
			income[source] = int(income.get(source, 0)) + delta
		else:
			spent[source] = int(spent.get(source, 0)) - delta
	var lines: Array[String] = ["源石锭流水  当前余额 %d  共 %d 笔" % [originium_ingots, ingot_ledger.size()], "", "来源\t收入\t支出"]
	for source: String in order:
		lines.append("%s\t%d\t%d" % [source, int(income.get(source, 0)), int(spent.get(source, 0))])
	lines.append("")
	lines.append("来源\t说明\t变动\t余额\t房间\t秒数")
	lines.append_array(ingot_ledger)
	return "\n".join(lines) + "\n"

## Save health when walking through the existing level gate.
func save_player_state(hp: float, shield: float, role_state: Dictionary = {}) -> void:
	player_hp = hp
	player_shield = shield
	if not role_state.is_empty():
		w_equipment_state = role_state.duplicate(true)

## Capture a deep room-entry snapshot without overwriting upgrade ownership.
func capture_room_checkpoint(hp: float, shield: float) -> void:
	room_checkpoint = {"early_floor_route": early_floor_route_state.duplicate(true), "chapter4_route": chapter4_route_state.duplicate(true),
		"floor5_route": floor5_route_state.duplicate(true), "battle_layer3_route": battle_layer3_route_state.duplicate(true), "hp": hp, "shield": shield, "damage": damage_bonus,
		"w_equipment_state": w_equipment_state.duplicate(true),
		"skill_capacity_upgrade": skill_capacity_upgrade, "shield_capacity_upgrade": shield_capacity_upgrade, "w_bomb_override": _w_bomb_override,
		"speed": speed_bonus, "fire": fire_bonus, "explosion_resistance": explosion_resistance, "rewards": claimed_rewards.duplicate(),
		"role_effects": role_effect_levels.duplicate(true),
		"effect_drawback_removals": effect_drawback_removals.duplicate(true),
		"effect_pool_state": effect_pool_state.duplicate(true),
		"effect_pool_progress": effect_pool_progress.duplicate(true),
		"kingslayer_unlocked": kingslayer_unlocked, "skullshatterer_unlocked": skullshatterer_unlocked,
		"squad_members": squad_member_states.duplicate(true),
		"squad_controlled_role": squad_controlled_role, "squad_formation": squad_formation, "squad_support_order": squad_support_order}

## Restore room-entry state on death, preventing repeatable pickup farming.
## 本局积累的成长**只增不减**（用户要求：按 Enter 重开后积累的增益不该消失）：
## 死亡重试只回滚"这一关"的血量/护盾与临时状态，伤害/移速/射速/防爆/容量/已领奖励
## 都取"当前值与快照中的较大者"，这样即使快照是跳关后（或旧版本）的低值也不会把玩家的成长抹掉。
func restore_room_checkpoint() -> void:
	## 小丑盒子的正式解锁来自"惊喜"效果（跟着 role_effects 一起回滚/保留），
	## 这里只恢复手动解锁标记，不再无条件解锁 W 的装备。
	_w_bomb_override = bool(room_checkpoint.get("w_bomb_override", false))
	if room_checkpoint.is_empty():
		player_hp = -1
		player_shield = 0
		return
	early_floor_route_state = (room_checkpoint.get("early_floor_route", {}) as Dictionary).duplicate(true)
	chapter4_route_state = (room_checkpoint.get("chapter4_route", {}) as Dictionary).duplicate(true)
	floor5_route_state = (room_checkpoint.get("floor5_route", {}) as Dictionary).duplicate(true)
	battle_layer3_route_state = (room_checkpoint.get("battle_layer3_route", {}) as Dictionary).duplicate(true)
	player_hp = float(room_checkpoint["hp"])
	player_shield = float(room_checkpoint["shield"])
	skill_capacity_upgrade = skill_capacity_upgrade or bool(room_checkpoint.get("skill_capacity_upgrade", false))
	shield_capacity_upgrade = shield_capacity_upgrade or bool(room_checkpoint.get("shield_capacity_upgrade", false))
	# Historical snapshots may contain false before the first-chapter equipment unlock.
	w_equipment_state = (room_checkpoint.get("w_equipment_state", {}) as Dictionary).duplicate(true)
	damage_bonus = maxi(damage_bonus, int(room_checkpoint["damage"]))
	speed_bonus = maxf(speed_bonus, float(room_checkpoint["speed"]))
	fire_bonus = maxf(fire_bonus, float(room_checkpoint["fire"]))
	explosion_resistance = maxi(explosion_resistance, int(room_checkpoint.get("explosion_resistance", 0)))
	for reward: Variant in room_checkpoint["rewards"] as Array:
		if not claimed_rewards.has(str(reward)):
			claimed_rewards.append(str(reward))
	kingslayer_unlocked = bool(room_checkpoint.get("kingslayer_unlocked", false)) or kingslayer_unlocked
	skullshatterer_unlocked = bool(room_checkpoint.get("skullshatterer_unlocked", false)) or skullshatterer_unlocked
	## 效果集合同样"只增不减"：同一系列保留更高等级，绝不因旧快照而丢进度。
	var saved_effects: Variant = room_checkpoint.get("role_effects", {})
	if saved_effects is Dictionary:
		merge_role_effects(saved_effects as Dictionary)
	for series: Variant in (room_checkpoint.get("effect_drawback_removals", {}) as Dictionary).keys():
		if bool(room_checkpoint["effect_drawback_removals"][series]):
			effect_drawback_removals[str(series)] = true
	## 池子保护/防饿死计数与"每间房已完成池数"同样只增不减（后者防止重试重摇池子）
	var saved_state: Variant = room_checkpoint.get("effect_pool_state", {})
	if saved_state is Dictionary:
		merge_pool_counters(effect_pool_state, saved_state as Dictionary)
	var saved_progress: Variant = room_checkpoint.get("effect_pool_progress", {})
	if saved_progress is Dictionary:
		for room_key: Variant in (saved_progress as Dictionary).keys():
			var room: String = str(room_key)
			var done: int = int((saved_progress as Dictionary)[room_key])
			if done > int(effect_pool_progress.get(room, 0)):
				effect_pool_progress[room] = done
	var saved_members: Dictionary = room_checkpoint.get("squad_members", {})
	squad_member_states = saved_members.duplicate(true)
	squad_controlled_role = str(room_checkpoint.get("squad_controlled_role", "w"))
	squad_formation = str(room_checkpoint.get("squad_formation", "spread"))
	squad_support_order = str(room_checkpoint.get("squad_support_order", "attack"))

## 控制台跳关（用户要求：跳关不该清空本局成长）：只把目标关当成"满血重新进场"，
## 局内跳关保留本局模式、危机等级与成长；招募标记由跳关入口按目标章节设置。
func jump_to_level(level_index: int) -> void:
	var kept_damage: int = damage_bonus
	var kept_speed: float = speed_bonus
	var kept_fire: float = fire_bonus
	var kept_explosion: int = explosion_resistance
	var kept_skill: bool = skill_capacity_upgrade
	var kept_shield: bool = shield_capacity_upgrade
	var kept_rewards: Array[String] = claimed_rewards.duplicate()
	var kept_equipment: Dictionary = w_equipment_state.duplicate(true)
	var kept_effects: Dictionary = role_effect_levels.duplicate(true)
	var kept_drawback_removals: Dictionary = effect_drawback_removals.duplicate(true)
	var kept_bank: Dictionary = chapter4_bank_run.duplicate(true)
	var kept_shops: Dictionary = chapter4_shops.duplicate(true)
	var kept_events: Dictionary = chapter4_events.duplicate(true)
	var kept_loot: Dictionary = chapter4_loot.duplicate(true)
	var kept_ingots: int = originium_ingots
	var kept_ledger: Array[String] = ingot_ledger.duplicate()
	var kept_collectibles: Dictionary = collectibles.duplicate(true)
	var kept_elite_claims: Dictionary = collectible_elite_claims.duplicate(true)
	var kept_boss_claims: Dictionary = collectible_boss_claims.duplicate(true)
	var kept_insurance: Dictionary = collectible_insurance_rooms.duplicate(true)
	var kept_run_ledger: Dictionary = collectible_run_state.duplicate(true)
	var kept_fallback: Dictionary = chapter4_fallback_counts.duplicate(true)
	var kept_max_health: Dictionary = role_max_health_bonus.duplicate(true)
	var kept_play_seconds: float = run_play_seconds
	var kept_mode: String = run_mode if run_timer_active else RunMode.STORY
	var kept_crisis: int = crisis_level if run_timer_active else CrisisLevel.default_level()
	reset_run()
	run_mode = kept_mode
	crisis_level = kept_crisis
	run_play_seconds = kept_play_seconds
	damage_bonus = kept_damage
	speed_bonus = kept_speed
	fire_bonus = kept_fire
	explosion_resistance = kept_explosion
	skill_capacity_upgrade = kept_skill
	shield_capacity_upgrade = kept_shield
	claimed_rewards = kept_rewards
	w_equipment_state = kept_equipment
	role_effect_levels = kept_effects
	effect_drawback_removals = kept_drawback_removals
	chapter4_bank_run = kept_bank
	chapter4_shops = kept_shops
	chapter4_events = kept_events
	chapter4_loot = kept_loot
	_ingot_ledger_muted = true
	originium_ingots = kept_ingots
	_ingot_ledger_muted = false
	ingot_ledger.assign(kept_ledger)
	collectibles = kept_collectibles
	collectible_elite_claims = kept_elite_claims
	collectible_boss_claims = kept_boss_claims
	collectible_insurance_rooms = kept_insurance
	collectible_run_state = kept_run_ledger
	chapter4_fallback_counts = kept_fallback
	role_max_health_bonus = kept_max_health
	current_level_index = level_index
	player_hp = -1.0
	player_shield = 0


## Carry each member's own HP/shield, while leaving recruitment to the story controller.
## Temporary pickup effects expire on room change, matching the existing single-player rule.
func save_squad(members: Array[Node2D], controlled_role: String = "w") -> void:
	var carried: Dictionary = {}
	for member: Node2D in members:
		if not is_instance_valid(member) or member.get("role_id") == null:
			continue
		var role: String = str(member.get("role_id"))
		var hp: float = float(member.get("current_hp"))
		var shield: float = float(member.get("shield_cells"))
		carried[role] = {"hp": hp, "shield": shield,
			"downed": bool(member.get("is_downed"))}
		if member.has_method("capture_role_state"):
			carried[role]["role_state"] = member.call("capture_role_state")
		if role == "w":
			w_equipment_state = (carried[role].get("role_state", {}) as Dictionary).duplicate(true)
			save_player_state(hp, shield)
	## 先行一步的队员不在场，沿用离队时的携带状态，归队时原样恢复。
	var away: String = normalize_role(scout_away_role())
	for role_key: Variant in squad_member_states.keys():
		if not away.is_empty() and not carried.has(role_key) and normalize_role(str(role_key)) == away:
			carried[role_key] = (squad_member_states[role_key] as Dictionary).duplicate(true)
	squad_member_states = carried
	## 存档键是原始 role_id（碎骨为 skullshatterer），调用方可能传归一名 skull；
	## 按归一名判断主控是否在队，保留调用方写法，避免主控碎骨时被重置成W。
	var present: bool = false
	for key: Variant in carried.keys():
		if normalize_role(str(key)) == normalize_role(controlled_role):
			present = true
	squad_controlled_role = controlled_role if present else "w"


## 先行一步仍在外的队员原始role_id；没有暂离或已归队时为空。
func scout_away_role() -> String:
	var record: Variant = chapter4_events.get(SCOUT_LEDGER, {})
	if not record is Dictionary or bool((record as Dictionary).get("returned", true)):
		return ""
	return str((record as Dictionary).get("role", ""))


## Restore room carry into an initialized SquadActor; fresh W falls back to legacy HP/shield.
## Resetting the member also clears attack, pickup and dodge effects before room entry.
func restore_squad_member(member: Node2D) -> bool:
	if not is_instance_valid(member) or member.get("role_id") == null:
		return false
	var role: String = str(member.get("role_id"))
	var saved: Dictionary = squad_member_states.get(role, {})
	if saved.is_empty() and role == "w" and player_hp >= 0:
		saved = {"hp": player_hp, "shield": player_shield, "downed": player_hp == 0, "role_state": w_equipment_state.duplicate(true)}
	if saved.is_empty():
		return false
	if member.has_method("reset_member"):
		member.call("reset_member")
	var maximum: int = int(member.call("get_max_health")) if member.has_method("get_max_health") else 3
	var hp: float = clampf(float(saved.get("hp", maximum)), 0.0, float(maximum))
	var shield: float = clampf(float(saved.get("shield", 0.0)), 0.0, float(get_max_shield_cells(role)))
	member.set("current_hp", hp)
	member.set("shield_cells", shield)
	if member.has_method("restore_role_state"):
		member.call("restore_role_state", saved.get("role_state", {}))
	var acting_at_zero: bool = member.has_method("is_last_stand_active") and bool(member.call("is_last_stand_active"))
	if (bool(saved.get("downed", false)) or (hp == 0 and not acting_at_zero)) and member.has_method("force_down"):
		member.call("force_down")
	if member.has_signal("hp_changed"):
		member.emit_signal("hp_changed", float(member.get("current_hp")))
	if member.has_signal("shield_changed"):
		member.emit_signal("shield_changed", shield)
	return true


## Capture initialized room-entry members after restore, so retry restores the actual party.
func capture_squad_checkpoint(members: Array[Node2D], controlled_role: String = "w") -> void:
	save_squad(members, controlled_role)
	capture_room_checkpoint(player_hp, player_shield)

## Shared maximum for all role shields and HUDs.
## role 为空时返回旧口径（无角色上下文 = 只有共享升级），因此旧调用点行为逐帧不变。
func get_max_shield_cells(role: String = "") -> int:
	var legacy: int = 4 if shield_capacity_upgrade else 3
	return maxi(1, legacy + int(round(get_effect_stat(role, "shield_max") + collectible_stat("shield_capacity_bonus", role))))

## Shared storage for dodge, grenades and W time bombs（基础 2，碎骨榴弹基础 3；扩容系列覆盖式加值）。
func get_skill_capacity(role: String = "") -> int:
	var legacy: int = 3 if skill_capacity_upgrade else 2
	## 碎骨初始技能储存+1。
	var role_base: int = 1 if normalize_role(role) == "skull" else 0
	return maxi(1, legacy + role_base + int(round(get_effect_stat(role, "capacity"))))

## 从节点上取角色 id：SquadActor / SkullActor 自带 role_id，单人 Player 视为 "w"。
## 迁移调用点时统一用它，避免每处各写一套兜底。
func role_of(node: Object) -> String:
	if node == null:
		return ""
	var value: Variant = node.get("role_id")
	if value == null:
		return "w"
	var text: String = str(value)
	return normalize_role(text if not text.is_empty() else "w")


## 角色 id 归一：游戏里碎骨的 role_id 是 "skullshatterer"，效果表与效果池统一用 "skull"。
## 不做这一步，碎骨的效果会永远匹配不上（系列 id 前缀是 sk_）。
func normalize_role(role: String) -> String:
	if role == "skullshatterer":
		return "skull"
	return role


## ===== 每角色效果容器（奖励房效果池，见 docs/effects.md） =====

## 该角色已有效果的 {series_id: level}；未记录时返回空字典（调用方按需写回）。
func get_role_effects(role: String) -> Dictionary:
	if role.is_empty():
		return {}
	var key: String = normalize_role(role)
	var stored: Variant = role_effect_levels.get(key, null)
	if stored is Dictionary:
		return stored as Dictionary
	return {}

## 该角色在某系列上的生效等级（0 = 未获得或倒地暂停）；战斗读取一律走这里。
func get_effect_level(role: String, series_id: String) -> int:
	if role_effects_suspended(role):
		return 0
	return owned_effect_level(role, series_id)

## 已拥有等级，不受倒地暂停影响：授予、升级与直出判断用它。
func owned_effect_level(role: String, series_id: String) -> int:
	return int(get_role_effects(role).get(series_id, 0))

## 倒地暂停效果：倒地期间该角色全部效果（含强化支援轮次）视为未获得，救起即恢复；不改已拥有等级，效果池、商店与面板仍读原表。
func set_role_effects_suspended(role: String, suspended: bool) -> void:
	var key: String = normalize_role(role)
	if key.is_empty():
		return
	if suspended:
		suspended_effect_roles[key] = true
	else:
		suspended_effect_roles.erase(key)

## 该角色的效果是否因倒地暂停。
func role_effects_suspended(role: String) -> bool:
	return not suspended_effect_roles.is_empty() and suspended_effect_roles.has(normalize_role(role))

## 授予效果：target_effect_id 可以是 effect_id（如 `w_attack_3`），也可以是系列 id
## （如 `w_attack`，自动取"当前合法等级"：追赶区取最高直出，投资区取下一级）。
## 覆盖式等级只升不降，未达本局危机门槛的等级拒绝授予；返回是否真的发生了变化。需要注册表可用。
func grant_effect(target_effect_id: String) -> bool:
	if not EffectCatalog.ensure_loaded():
		return false
	var row: Dictionary = EffectCatalog.effect_row(target_effect_id)
	if row.is_empty():
		var series: Dictionary = EffectCatalog.series_row(target_effect_id)
		if series.is_empty():
			return false
		var series_id: String = target_effect_id
		var owner: String = str(series.get("character", ""))
		var target: int = _next_legal_level(owner, series_id)
		if target <= 0:
			return false
		row = EffectCatalog.level_row(series_id, target)
		if row.is_empty():
			return false
	var role: String = normalize_role(str(row.get("character", "")))
	var series_key: String = str(row.get("series_id", ""))
	var level: int = int(row.get("level", 0))
	if role.is_empty() or series_key.is_empty() or level <= 0:
		return false
	## 危机门槛：本局等级未达到的效果等级不能以任何途径授予（开发面板直接写表不受限）。
	if not EffectCatalog.crisis_allowed(series_key, level):
		return false
	var definition: Dictionary = EffectCatalog.series_row(series_key)
	for excluded: String in definition.get("excludes", []):
		if owned_effect_level(role, excluded) > 0:
			return false
	var current: int = owned_effect_level(role, series_key)
	if level <= current:
		return false
	# 追赶区：不超过最高直出等级可以直接获得；投资区/核心系列必须严格 +1 逐级
	var direct: int = EffectCatalog.direct_drop_level(series_key)
	if level > direct and level != current + 1:
		return false
	var levels: Dictionary = get_role_effects(role)
	levels[series_key] = level
	role_effect_levels[role] = levels
	return true


## 该角色在该系列上"下一个合法等级"：追赶区可直接到最高直出等级，投资区只能 +1；已满返回 0。
func _next_legal_level(role: String, series_id: String) -> int:
	var current: int = owned_effect_level(role, series_id)
	var direct: int = EffectCatalog.direct_drop_level(series_id)
	var candidate: int = maxi(direct, current + 1)
	if candidate <= current:
		return 0
	if EffectCatalog.level_row(series_id, candidate).is_empty():
		return 0
	return candidate

## 已拥有效果的 effect_id 列表（UI、探针与存档导出用）。
func owned_effect_ids() -> Array[String]:
	var result: Array[String] = []
	if not EffectCatalog.ensure_loaded():
		return result
	for role_key: Variant in role_effect_levels.keys():
		var role: String = str(role_key)
		var levels: Dictionary = get_role_effects(role)
		for series_key: Variant in levels.keys():
			var level: int = int(levels[series_key])
			if level > 0:
				result.append(EffectCatalog.effect_id(role, str(series_key), level))
	result.sort()
	return result

## 该角色在某数值项上的效果加成合计；注册表不可用或角色为空时恒为 0.0。
func get_effect_stat(role: String, stat_key: String) -> float:
	if role.is_empty() or role_effects_suspended(role):
		return 0.0
	if not EffectCatalog.ensure_loaded():
		return 0.0
	var levels: Dictionary = get_role_effects(role)
	if levels.is_empty():
		return 0.0
	var total: float = 0.0
	for series_key: Variant in levels.keys():
		var level: int = int(levels[series_key])
		if level <= 0:
			continue
		total += effective_effect_stat(str(series_key), level, stat_key)
	return total

## 该角色某"独立/机制"效果的数值项：用短名（如 smoke / shock / lightfoot）取当前等级的值。
## 机制效果要用这个而不是 get_effect_stat——后者会把不同系列里同名的键相加。
## 倒地本身的代价（OWNED_WHILE_DOWNED，如孤注耗尽后的救援惩罚）按已拥有等级读取，不随倒地暂停而消失。
func get_role_series_stat(role: String, short_id: String, stat_key: String) -> float:
	var normalized: String = normalize_role(role)
	var series_id: String = _role_series_id(normalized, short_id)
	if series_id.is_empty():
		return 0.0
	var level: int = owned_effect_level(normalized, series_id) if OWNED_WHILE_DOWNED.has(stat_key) else get_effect_level(normalized, series_id)
	if level <= 0:
		return 0.0
	return effective_effect_stat(series_id, level, stat_key)


## 已净化系列的负面数值改为中性值；注册表仍保留原始配置。
func effective_effect_stat(series_id: String, level: int, stat_key: String) -> float:
	var value: float = EffectCatalog.stat(series_id, level, stat_key)
	return EffectDrawbacks.neutral_stat(series_id, stat_key, value) if effect_drawbacks_removed(series_id) else value


## 查询系列本局是否已移除负面；不受倒地暂停影响。
func effect_drawbacks_removed(series_id: String) -> bool:
	return bool(effect_drawback_removals.get(series_id, false))


## 服务只接受当前持有、确有负面且尚未处理的系列，正面系列不收费。
func can_cleanse_effect(role: String, series_id: String) -> bool:
	var normalized: String = normalize_role(role)
	var owner: String = normalize_role(str(EffectCatalog.series_row(series_id).get("character", "")))
	var level: int = owned_effect_level(normalized, series_id)
	return normalized == owner and level > 0 and not effect_drawbacks_removed(series_id) and EffectDrawbacks.has_drawback(series_id, level)


## 保留整条系列，只记录本局永久免除负面的资格，并同步检查点。
func cleanse_effect(role: String, series_id: String) -> bool:
	if not can_cleanse_effect(role, series_id):
		return false
	effect_drawback_removals[series_id] = true
	if not room_checkpoint.is_empty():
		room_checkpoint["effect_drawback_removals"] = effect_drawback_removals.duplicate(true)
	return true


## 看破/挑战者：角色通用暴击率加成，接入原暴击读取链（不另掷骰）；只有弑君者持有这两条系列。
func get_crit_chance_bonus(role: String) -> float:
	var bonus: float = get_role_series_stat(role, "insight", "crit_chance_bonus")
	if challenger_active():
		bonus += get_role_series_stat(role, "challenger", "challenger_crit_chance")
	return bonus


## 超会心：角色通用暴击倍率加成。
func get_crit_damage_bonus(role: String) -> float:
	return get_role_series_stat(role, "overcrit", "crit_damage_bonus")


## 挑战者：加成有效期间的攻击加值。
func get_challenger_damage(role: String) -> float:
	return get_role_series_stat(role, "challenger", "challenger_damage") if challenger_active() else 0.0


## 挑战者：领袖真实结束第一阶段时登记一次；同Boss重复、后续阶段与多Boss都只保留一份加成。
func note_leader_phase_one_ended(boss: Node) -> void:
	if boss == null or not is_instance_valid(boss):
		return
	_challenger_bosses[boss.get_instance_id()] = weakref(boss)


## 挑战者：任一登记Boss仍在树内且未死亡即有效；Boss死亡/离场、换房节点释放后自动失效并清理。
func challenger_active() -> bool:
	var active: bool = false
	for key: Variant in _challenger_bosses.keys():
		var boss: Node = (_challenger_bosses[key] as WeakRef).get_ref() as Node
		if boss == null or not boss.is_inside_tree() or boss.get("is_dead") == true:
			_challenger_bosses.erase(key)
			continue
		active = true
	return active


## 池子计数按"取较大者"合并：protection / lv4_protection / starvation 三个子表都逐键取 max。
func merge_pool_counters(target: Dictionary, saved: Dictionary) -> void:
	for group_key: Variant in saved.keys():
		var group: String = str(group_key)
		var incoming: Variant = saved[group_key]
		if not (incoming is Dictionary):
			continue
		var current: Dictionary = target.get(group, {}) as Dictionary
		for key: Variant in (incoming as Dictionary).keys():
			var value: int = int((incoming as Dictionary)[key])
			if value > int(current.get(str(key), 0)):
				current[str(key)] = value
		target[group] = current


## 引擎请求用的解锁表（W 始终可用，另两人看招募标记）。
func unlocked_roles() -> Dictionary:
	return {"w": true, "kingslayer": kingslayer_unlocked, "skull": skullshatterer_unlocked}


## 已有效果表（引擎与面板用）。
func effect_table() -> Dictionary:
	return role_effect_levels.duplicate(true)


## 该角色是否拥有某个独立效果（按"短名"查，如 jackpot）。
## 系列 id 以角色前缀开头（w_ / ks_ / sk_），这里统一解析，避免调用点各写一套。
func has_effect(role: String, short_id: String) -> bool:
	var normalized: String = normalize_role(role)
	var series_id: String = _role_series_id(normalized, short_id)
	return not series_id.is_empty() and get_effect_level(normalized, series_id) >= 1

## 系列归属可迁移，但旧效果ID需稳定；短名查询统一解析跨角色系列。
func _role_series_id(role: String, short_id: String) -> String:
	var normalized: String = normalize_role(role)
	if normalized == "kingslayer" and short_id == "long_blade":
		return "sk_long_blade"
	var prefix: String = str(ROLE_EFFECT_PREFIX.get(normalized, ""))
	return "%s_%s" % [prefix, short_id] if not prefix.is_empty() and not short_id.is_empty() else ""


## 按"只增不减"合并效果集合：同一系列取更高等级（重试 / 跳关 / 旧快照）。
func merge_role_effects(saved: Dictionary) -> void:
	for role_key: Variant in saved.keys():
		var role: String = normalize_role(str(role_key))
		var saved_levels: Variant = saved[role_key]
		if not (saved_levels is Dictionary):
			continue
		var levels: Dictionary = get_role_effects(role)
		for series_key: Variant in (saved_levels as Dictionary).keys():
			var series_id: String = str(series_key)
			var level: int = int((saved_levels as Dictionary)[series_key])
			if level > int(levels.get(series_id, 0)):
				levels[series_id] = level
		role_effect_levels[role] = levels
	_migrate_long_blade()

## 旧本局和入房快照中的碎骨长刃转入弑君者，两个桶有值时保留较高等级。
func _migrate_long_blade() -> void:
	var highest: int = int(get_role_effects("kingslayer").get("sk_long_blade", 0))
	for old_role: String in ["skull", "skullshatterer"]:
		var old_levels: Variant = role_effect_levels.get(old_role)
		if not old_levels is Dictionary or not (old_levels as Dictionary).has("sk_long_blade"):
			continue
		highest = maxi(highest, int((old_levels as Dictionary)["sk_long_blade"]))
		(old_levels as Dictionary).erase("sk_long_blade")
	if highest > 0:
		var king_levels: Dictionary = get_role_effects("kingslayer")
		king_levels["sk_long_blade"] = highest
		role_effect_levels["kingslayer"] = king_levels

## 伤害加成 = 旧共享值 + 该角色攻击系列（未授予效果时与旧口径逐位一致）。
func get_damage_bonus(role: String = "") -> float:
	return float(damage_bonus) + get_effect_stat(role, "damage") + collectible_stat("attack_bonus", role)

## 防御加成：效果池防御系列 + 全队藏品正防御（C053）；负面代价走 collectible_defense_penalty。
func get_defense_bonus(role: String = "") -> float:
	return get_effect_stat(role, "defense") + collectible_stat("defense_bonus", role)

## 每角色法抗来自覆盖式法抗系列，不叠加其低级版本。
func get_magic_resistance_bonus(role: String = "") -> float:
	return maxf(0.0, get_effect_stat(role, "magic_resistance") + collectible_stat("magic_resistance_bonus", role))


## 移速加成 = 旧共享值 + 该角色移速系列。
func get_speed_bonus(role: String = "") -> float:
	return speed_bonus + get_effect_stat(role, "speed") + get_role_series_stat(role, "sprint", "move_speed_bonus") + float(chapter4_fallback_counts.get(normalize_role(role), 0)) * 0.001 + collectible_stat("move_speed_bonus", role)

## 射速加成 = 旧共享值 + 该角色射速系列。
func get_fire_bonus(role: String = "") -> float:
	return fire_bonus + get_effect_stat(role, "fire") + float(chapter4_fallback_counts.get(normalize_role(role), 0)) * 0.001 + collectible_stat("attack_speed_bonus", role)

## 技能冷却缩减（秒），充能系列。
func get_recharge_reduction(role: String = "") -> float:
	return get_effect_stat(role, "recharge")

## 碎骨攻击系列的"额外伤害"项（与 damage_scale 配合，见 effects.json 的 stats）。
func get_damage_flat(role: String = "") -> float:
	return get_effect_stat(role, "damage_flat")

## 碎骨攻击系列的"伤害倍率"项。
func get_damage_scale(role: String = "") -> float:
	return get_effect_stat(role, "damage_scale")

## ===== 第一阶段全队藏品动态接口 =====

## 动态读取藏品数值，避免 autoload 与目录加载形成静态预载环。
func collectible_stat(key: String, role: String = "") -> float:
	var catalog: Script = load("res://scene/items/collectible_catalog.gd") as Script
	return float(catalog.call("stat", key, normalize_role(role))) if catalog != null else 0.0

## 全队持有判断供三名角色共用机制。
func has_collectible(collectible_id: String) -> bool:
	var catalog: Script = load("res://scene/items/collectible_catalog.gd") as Script
	return bool(catalog.call("has_owned", collectible_id)) if catalog != null else false

## 治疗事件统一在接受者入口计算一次，清房与战斗共用相同规则。
func collectible_heal_amount(base: float, in_combat: bool = true) -> float:
	var catalog: Script = load("res://scene/items/collectible_catalog.gd") as Script
	return float(catalog.call("heal_amount", base, in_combat)) if catalog != null else base

## 生命上限只改变上限，取得藏品不会即时填满生命；事件永久上限按角色另计。
func get_max_health_bonus(role: String = "") -> int:
	return int(round(collectible_stat("max_health_bonus", role))) + int(role_max_health_bonus.get(normalize_role(role), 0))

## C027 非主控防御惩罚（正数）；角色 get_defense 在自身下限截断之后减去。
func collectible_defense_penalty(role: String = "") -> float:
	var catalog: Script = load("res://scene/items/collectible_catalog.gd") as Script
	return float(catalog.call("defense_penalty", normalize_role(role))) if catalog != null else 0.0

## 藏品改变容量后（C030 护盾上限 -1）把在场队员与携带状态的护盾截到新上限；不补满。
func apply_collectible_capacity() -> void:
	var tree: SceneTree = get_tree()
	if tree != null:
		for node: Node in tree.get_nodes_in_group(&"player"):
			if node.has_method("clamp_shield_to_capacity"):
				node.call("clamp_shield_to_capacity")
	for role_key: Variant in squad_member_states.keys():
		var saved: Dictionary = squad_member_states[role_key]
		saved["shield"] = minf(float(saved.get("shield", 0.0)), float(get_max_shield_cells(str(role_key))))
	player_shield = minf(player_shield, float(get_max_shield_cells("w")))

## 主动技能最终冷却倍率，不用于射击或普通近战间隔。
func skill_cooldown_multiplier(role: String = "") -> float:
	return maxf(0.01, 1.0 - collectible_stat("skill_cooldown_reduction", role))

## 碎骨上下台冷却倍率：沿用 C012/C042 等既有技能减时口径，但 C054 只缩短技能充能，不作用于上下台冷却。
func platform_cooldown_multiplier(role: String = "") -> float:
	var catalog: Script = load("res://scene/items/collectible_catalog.gd") as Script
	var charge_only: float = float(catalog.call("owned_parameter", "C054", "skill_cooldown_reduction", 0.0)) if catalog != null else 0.0
	return maxf(0.01, 1.0 - (collectible_stat("skill_cooldown_reduction", role) - charge_only))

## 藏品"每房一次"类账目共用的房间身份：场景、房间序号与本局路线种子；重试同房不变。
func collectible_room_key(room_path: String) -> String:
	return "%s:%d:%s" % [RunMode.collectible_scene_key(room_path), current_level_index, str(chapter4_route_state.get("seed_value", early_floor_route_state.get("seed_value", 0)))]

## 只在真实战斗房领取一次入房护盾；重试恢复的是已补盾的检查点。
func claim_collectible_entry_shield(room_path: String) -> bool:
	var key: String = collectible_room_key(room_path)
	if collectible_insurance_rooms.has(key):
		return false
	collectible_insurance_rooms[key] = true
	return true

## ===== 中断局持久化：只序列化明确列出的纯数据，不包含节点或资源 =====
const RUN_SAVE_FIELDS: Array[String] = [
	"current_level_index", "floor1_parallel_path", "campaign_dialogue_seen",
	"early_floor_route_state", "chapter4_route_state", "chapter5_route_state", "floor5_route_state", "battle_layer3_route_state", "chapter4_bank_run", "chapter4_events",
	"chapter4_shops", "chapter4_loot", "originium_ingots", "ingot_ledger", "collectibles",
	"collectible_boss_claims", "collectible_insurance_rooms", "collectible_elite_claims", "collectible_run_state", "chapter4_fallback_counts", "role_max_health_bonus",
	"player_hp", "player_shield", "damage_bonus", "speed_bonus",
	"fire_bonus", "explosion_resistance", "skill_capacity_upgrade", "shield_capacity_upgrade",
	"role_effect_levels", "effect_drawback_removals", "_w_bomb_override", "w_equipment_state", "claimed_rewards",
	"effect_pool_state", "effect_pool_progress", "effect_pool_current", "lv4_pools_enabled",
	"room_checkpoint", "skullshatterer_unlocked", "kingslayer_unlocked", "squad_member_states",
	"squad_controlled_role", "squad_formation", "squad_support_order", "run_play_seconds", "unlock_run_progress",
	"run_unlocks", "crisis_level", "run_mode",
]


## 导出本局成长、路线、交易/领奖账本和入房检查点的深拷贝。
func export_run_state() -> Dictionary:
	var data: Dictionary = {}
	for field: String in RUN_SAVE_FIELDS:
		var value: Variant = get(field)
		data[field] = value.duplicate(true) if value is Dictionary or value is Array else value
	return data


## 不修改内存的格式验证；拒绝缺少核心字段或类型不匹配的中断局。
func validate_run_state(data: Dictionary) -> bool:
	for required: String in ["current_level_index", "room_checkpoint", "run_play_seconds", "claimed_rewards", "crisis_level"]:
		if not data.has(required):
			return false
	for field: String in RUN_SAVE_FIELDS:
		if not data.has(field):
			continue
		if typeof(data[field]) != typeof(get(field)):
			return false
		if get(field) is Array:
			for item: Variant in data[field]:
				if not item is String:
					return false
	return true


## 先验证再恢复；数组保持声明的元素类型，新增字段沿用新局默认值。
func import_run_state(data: Dictionary) -> bool:
	if not validate_run_state(data):
		return false
	reset_run()
	_ingot_ledger_muted = true
	for field: String in RUN_SAVE_FIELDS:
		if not data.has(field):
			continue
		var value: Variant = data[field]
		if get(field) is Array:
			var target: Array = get(field)
			target.assign(value as Array)
		elif value is Dictionary:
			set(field, (value as Dictionary).duplicate(true))
		else:
			set(field, value)
	_ingot_ledger_muted = false
	_migrate_long_blade()
	return true
