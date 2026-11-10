## ===== 永久解锁：跨局档案、解锁登记与战斗统计 =====
## 登记表 resources/config/unlocks.json 是唯一数据源；未登记的藏品与效果初始开放。
## 进度档案就是存档槽位本身（slot_N.save）：每个存档各自记录解锁、统计、出击/通关次数、
## 已播放的操作指引等标记；整局失败不影响档案，删除或新建存档才清零。
## 没有存档槽位时（回归脚本强制统计）退回存档目录下的 profile.save。
## 只在选择了存档槽位的正式局中统计与锁定（F6 单房、F1 直达与回归脚本看到完整奖励池），
## 规则与条件口径见 docs/gameplay.md。
## 由 SaveManager 在 _ready 中创建为子节点；战斗脚本只调用这里的静态入口，未在正式局时零开销返回。
extends Node
class_name PermanentUnlocks

const CONFIG_PATH: String = "res://resources/config/unlocks.json"
const PROFILE_FILE: String = "profile.save"
const PROFILE_VERSION: int = 2 ## 2 = 存档即进度档案；旧版当局存档与全局档案不再读取。
const NODE_PATH: String = "SaveManager/PermanentUnlocks"
const PARTY_ROLES: Array[String] = ["w", "kingslayer", "skull"] ## 只统计三名队员的真实行动。
const ROLL_KILL_MSEC: int = 3000 ## 追猎：翻滚穿过后多久内击杀仍算数。
const DISMOUNT_KILL_MSEC: int = 3000 ## 机动阿尔法II：离开高台后多久内击杀仍算数。
const BOSS_TRIO_MSEC: int = 3000 ## 战场共鸣：三人命中同一 Boss 的时间窗。
const ROLL_META: StringName = &"unlock_roll_through_msec" ## 敌人身上：弑君者最近一次翻滚穿过的时刻。
const DISMOUNT_META: StringName = &"unlock_dismount_msec" ## 碎骨身上：最近一次离开高台的时刻。
const BOSS_HITS_META: StringName = &"unlock_boss_hits" ## Boss 身上：role -> 最近命中时刻。

static var _config: Dictionary = {} ## 登记表缓存。
static var _collectible_locks: Dictionary = {} ## 藏品 id -> 解锁条目 id。
static var _effect_locks: Dictionary = {} ## 系列 id -> [[锁定等级数组(空=全部), 条目 id], ...]。
static var _stat_entries: Dictionary = {} ## 统计键 -> 使用它的条目数组。

var force_tracking: bool = false ## 回归测试：没有存档槽位也统计并执行锁定。
var profile: Dictionary = {} ## {"version", "unlocked": {条目id: unix时间}, "progress": {统计键: 数值}, "marks": {标记: true}, "runs", "clears", ...}
var _profile_path: String = "" ## 已载入档案的路径；SaveManager.save_dir 改变（测试）时重新读取。
var _profile_dirty: bool = false ## 累计统计有变化但尚未落盘。
var _room_id: int = 0 ## 当前房间实例；变化即清空单场统计。
var _room: Dictionary = {} ## 单场统计：护盾击破、切人、掉血、精英击杀、三人击杀者等。


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group(&"kill_listener")


## 每帧：换房清空单场统计并落盘；正式局中记录源石锭的单局最高持有量。
func _process(_delta: float) -> void:
	var scene: Node = get_tree().current_scene
	var scene_id: int = scene.get_instance_id() if scene != null else 0
	if scene_id != _room_id:
		_room_id = scene_id
		_room.clear()
		flush()
	if not tracking() or get_tree().paused:
		return
	var state: Node = _state()
	if state != null:
		_record_max("run_max_ingots", float(int(state.get("originium_ingots"))))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		flush()


## ===== 登记表 =====

## 读取并建立索引；格式错误时返回空表（等于全部开放，不阻断游戏）。
static func config() -> Dictionary:
	if _config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if parsed is Dictionary:
			_config = parsed as Dictionary
			_build_index()
	return _config


static func _build_index() -> void:
	_collectible_locks.clear()
	_effect_locks.clear()
	_stat_entries.clear()
	for value: Variant in _config.get("unlocks", []):
		var row: Dictionary = value as Dictionary
		var id: String = str(row.get("id", ""))
		var target: String = str(row.get("target", ""))
		if str(row.get("type", "")) == "collectible":
			_collectible_locks[target] = id
		else:
			## JSON 数字一律解析为 float，等级先转 int，否则 has(3) 永远查不到 3.0。
			var levels: Array[int] = []
			for level: Variant in row.get("levels", []) as Array:
				levels.append(int(level))
			var locks: Array = _effect_locks.get(target, [])
			locks.append([levels, id])
			_effect_locks[target] = locks
		var stat: String = str(row.get("stat", ""))
		var users: Array = _stat_entries.get(stat, [])
		users.append(row)
		_stat_entries[stat] = users


## 全部条目（结算页、文档校验共用）。
static func entries() -> Array:
	return config().get("unlocks", []) as Array


static func entry(id: String) -> Dictionary:
	for value: Variant in entries():
		if str((value as Dictionary).get("id", "")) == id:
			return value as Dictionary
	return {}


## Boss 专属藏品首杀解锁的当局是否立即参与掉落判定（统一配置，默认允许）。
static func boss_drops_same_run() -> bool:
	return bool(config().get("boss_unlock_drops_same_run", true))


## ===== 资格查询（奖励池、商店、Boss 掉落、事件统一入口） =====

static func instance() -> PermanentUnlocks:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NODE_PATH) as PermanentUnlocks


## 当前是否执行锁定：只有正式存档局（或测试强制）才隐藏未解锁内容。
static func enforced() -> bool:
	var unlocks: PermanentUnlocks = instance()
	return unlocks != null and unlocks.tracking()


## 藏品能否进入奖励池；未登记 = 初始开放。
static func collectible_available(collectible_id: String) -> bool:
	config()
	if not _collectible_locks.has(collectible_id) or not enforced():
		return true
	return instance().is_unlocked(str(_collectible_locks[collectible_id]))


## 藏品对应的解锁条目 id；未登记返回空。
static func lock_id_of(collectible_id: String) -> String:
	config()
	return str(_collectible_locks.get(collectible_id, ""))


## 效果某一等级能否进入效果池；系列锁定覆盖全部等级，单独效果只锁列出的等级。
static func effect_available(series_id: String, level: int) -> bool:
	config()
	if not _effect_locks.has(series_id) or not enforced():
		return true
	var unlocks: PermanentUnlocks = instance()
	for value: Variant in _effect_locks[series_id] as Array:
		var lock: Array = value as Array
		var levels: Array = lock[0] as Array
		if (levels.is_empty() or levels.has(level)) and not unlocks.is_unlocked(str(lock[1])):
			return false
	return true


## ===== 战斗与进度事件（全部静态入口；非正式局直接返回） =====

## 主控切换（MainlineSquad 真实换人）。
static func on_control_switch() -> void:
	var unlocks: PermanentUnlocks = _active()
	if unlocks != null:
		unlocks._room_add("room_switches", 1.0)


## 本局获得藏品后：记录持有真实藏品份数的单局最高值（复写纸）。
static func on_collectible_count(total: int) -> void:
	var unlocks: PermanentUnlocks = _active()
	if unlocks != null:
		unlocks._record_max("run_max_collectibles", float(total))


## 商店内花费源石锭（购买、刷新、洗效果；存入银行不算）：单局累计（黑市会员卡）。
static func on_shop_spent(amount: int) -> void:
	var unlocks: PermanentUnlocks = _active()
	if unlocks != null and amount > 0:
		unlocks.report("run_shop_spent", float(amount))


## 队员受到一次实际伤害：broke_shield = 这一击把护盾打空；hp_lost = 进入生命值的部分。
static func on_party_damaged(actor: Node, damage_kind: StringName, broke_shield: bool, hp_lost: float, alive: bool) -> void:
	var unlocks: PermanentUnlocks = _active()
	if unlocks == null or _role(actor).is_empty():
		return
	if broke_shield:
		unlocks._room_add("room_shield_breaks", 1.0)
	if hp_lost > 0.0:
		unlocks._room["room_hp_lost"] = true
	if damage_kind == &"explosion" and alive and _role(actor) == "w":
		unlocks.report("w_explosion_survived")


## 弑君者翻滚穿过敌人：在敌人身上记时刻，击杀时判定 3 秒窗口。
static func on_roll_through(actor: Node, enemy: Node) -> void:
	if _active() != null and enemy != null and _role(actor) == "kingslayer":
		enemy.set_meta(ROLL_META, Time.get_ticks_msec())


## 碎骨离开高台。
static func on_platform_dismount(actor: Node) -> void:
	if _active() != null and _role(actor) == "skull":
		actor.set_meta(DISMOUNT_META, Time.get_ticks_msec())


## 碎骨施加一次破防（近战或榴弹）。
static func on_break_applied(actor: Node) -> void:
	var unlocks: PermanentUnlocks = _active()
	if unlocks != null and _role(actor) == "skull":
		unlocks.report("sk_breaks")


## 弑君者用防反抵消或反射一发敌弹。
static func on_bullet_deflected(actor: Node) -> void:
	var unlocks: PermanentUnlocks = _active()
	if unlocks != null and _role(actor) == "kingslayer":
		unlocks.report("ks_deflected")


## W 的小丑盒子爆炸：记录单次命中数的历史最高。
static func on_box_detonated(hit_count: int) -> void:
	var unlocks: PermanentUnlocks = _active()
	if unlocks != null:
		unlocks._record_max("w_box_best_hits", float(hit_count))


## 队伍命中（CollectibleCombat.modify_hit）：三名角色在 3 秒内命中同一 Boss。
static func on_party_hit(enemy: Object, role: String) -> void:
	var unlocks: PermanentUnlocks = _active()
	if unlocks == null or not (enemy is Node) or not _is_boss(enemy as Node):
		return
	var boss: Node = enemy as Node
	var now: int = Time.get_ticks_msec()
	var hits: Dictionary = boss.get_meta(BOSS_HITS_META, {})
	hits[role] = now
	boss.set_meta(BOSS_HITS_META, hits)
	for party_role: String in PARTY_ROLES:
		if now - int(hits.get(party_role, -BOSS_TRIO_MSEC - 1)) > BOSS_TRIO_MSEC:
			return
	unlocks.report_event("boss_trio_hits")


## Boss 首次击败（专属藏品解锁）。返回本次新解锁的条目 id。
static func on_boss_defeated(boss_id: String) -> Array[String]:
	var unlocks: PermanentUnlocks = _active()
	var none: Array[String] = []
	if unlocks == null:
		return none
	return unlocks.report_event("boss_" + boss_id)


## 战斗房清场：结算单场条件、难图精英累计与第四层全占领。
static func on_battle_cleared(tier: String, chapter: int, all_captured: bool) -> void:
	var unlocks: PermanentUnlocks = _active()
	if unlocks == null or bool(unlocks._room.get("cleared", false)):
		return
	unlocks._room["cleared"] = true
	var clean: bool = not bool(unlocks._room.get("room_hp_lost", false))
	unlocks._room["room_clean_switches"] = float(unlocks._room.get("room_switches", 0.0)) if clean else 0.0
	for stat: String in ["room_shield_breaks", "room_clean_switches"]:
		unlocks._check(stat, true)
	if tier in ["hard", "extreme"]:
		unlocks.report("run_hard_elite_kills", float(unlocks._room.get("room_elite_kills", 0.0)))
	if chapter == 4 and all_captured and tier in ["normal", "hard", "extreme"]:
		unlocks.report_event("floor4_full_capture")
		if tier == "extreme":
			unlocks.report_event("extreme_full_capture")


## 隐藏 Boss 黑蓑真实击败。
static func on_heisuo_defeated() -> void:
	var unlocks: PermanentUnlocks = _active()
	if unlocks != null:
		unlocks.report_event("boss_heisuo")


## 整局结束：通关记录终局，随后统一落盘。
static func on_run_ended(victory: bool) -> void:
	var unlocks: PermanentUnlocks = _active()
	if unlocks == null:
		return
	var record: Dictionary = unlocks._profile()
	record["runs"] = int(record.get("runs", 0)) + 1
	var state: Node = _state()
	if state != null:
		record["play_seconds"] = float(record.get("play_seconds", 0.0)) + float(state.get("run_play_seconds"))
	if victory:
		record["clears"] = int(record.get("clears", 0)) + 1
		unlocks.report_event("campaign_cleared")
		if state != null:
			unlocks._unlock_next_crisis(int(state.get("crisis_level")), state)
	unlocks._profile_dirty = true
	unlocks.flush()


## 击杀事件总线（Enemy._die 延迟通知）：按击杀者角色与当时状态累计。
func on_enemy_killed(enemy: Node, killer: Node) -> void:
	if not tracking() or enemy == null or not is_instance_valid(enemy) or not enemy.is_in_group(&"enemy"):
		return
	var role: String = _role(killer)
	if role.is_empty():
		return
	var killers: Dictionary = _room.get("killers", {})
	killers[role] = true
	_room["killers"] = killers
	_room["room_trio_killers"] = float(killers.size())
	_check("room_trio_killers", false)
	var elite: bool = enemy.get("is_elite") == true
	if elite:
		_room_add("room_elite_kills", 1.0)
	var stealthed: bool = killer.has_method("is_stealthed") and bool(killer.call("is_stealthed"))
	var now: int = Time.get_ticks_msec()
	match role:
		"w":
			if stealthed:
				report("w_stealth_kills")
			if bool(enemy.get_meta(&"kill_by_explosion", false)):
				report("run_w_box_kills")
			if elite:
				report("run_w_elite_kills")
		"kingslayer":
			if stealthed:
				report("ks_stealth_kills")
			if enemy.has_meta(ROLL_META) and now - int(enemy.get_meta(ROLL_META)) <= ROLL_KILL_MSEC:
				report("ks_roll_kills")
			var hp: float = float(killer.get("current_hp"))
			if hp > 0.0 and hp <= 1.0:
				report("ks_low_hp_kills")
			if bool(enemy.get_meta(&"killed_by_crit", false)):
				report("ks_crit_kills")
		"skull":
			if stealthed:
				report("sk_stealth_kills")
			report("sk_platform_kills" if killer.get("is_elevated") == true else "sk_ground_kills")
			if killer.has_meta(DISMOUNT_META) and now - int(killer.get_meta(DISMOUNT_META)) <= DISMOUNT_KILL_MSEC:
				report("sk_dismount_kills")


## ===== 计数与解锁 =====

## 正式局（有存档槽位且未在结算中），或测试强制。
func tracking() -> bool:
	if force_tracking:
		return true
	var saves: Node = get_parent()
	var state: Node = _state()
	return saves != null and int(saves.get("active_slot")) >= 0 and not bool(saves.get("_ending")) and state != null and bool(state.get("run_timer_active"))


func is_unlocked(id: String) -> bool:
	return (_profile().get("unlocked", {}) as Dictionary).has(id)


## 累加一个统计并检查立即解锁；返回本次新解锁的条目 id。
func report(stat: String, amount: float = 1.0) -> Array[String]:
	var none: Array[String] = []
	if not tracking():
		return none
	var store: Dictionary = _store(stat)
	store[stat] = float(store.get(stat, 0.0)) + amount
	_mark_dirty(stat)
	return _check(stat, false)


## 一次性事件（首次击败 Boss、首次全占领等）。
func report_event(stat: String) -> Array[String]:
	var none: Array[String] = []
	if not tracking():
		return none
	return _record_max(stat, 1.0)


## 记录历史最高值（源石锭持有量、单次爆炸命中数）。
func _record_max(stat: String, value: float) -> Array[String]:
	var store: Dictionary = _store(stat)
	var none: Array[String] = []
	if value <= float(store.get(stat, 0.0)):
		return none
	store[stat] = value
	_mark_dirty(stat)
	return _check(stat, false)


func _room_add(stat: String, amount: float) -> void:
	_room[stat] = float(_room.get(stat, 0.0)) + amount
	_check(stat, false)


## 检查使用该统计的条目：immediate 条目随时判定，clear 条目只在清场时判定。
func _check(stat: String, at_clear: bool) -> Array[String]:
	var fresh: Array[String] = []
	config()
	for value: Variant in _stat_entries.get(stat, []) as Array:
		var row: Dictionary = value as Dictionary
		var id: String = str(row.get("id", ""))
		if is_unlocked(id):
			continue
		if (str(row.get("check", "immediate")) == "clear") != at_clear:
			continue
		if float(_store(stat).get(stat, 0.0)) >= float(row.get("goal", 1)):
			_unlock(row)
			fresh.append(id)
	return fresh


## 写入永久档案、记进本局解锁清单并立即落盘，在当前房间弹出提示。
func _unlock(row: Dictionary) -> void:
	var id: String = str(row.get("id", ""))
	var unlocked: Dictionary = _profile().get("unlocked", {})
	unlocked[id] = int(Time.get_unix_time_from_system())
	profile["unlocked"] = unlocked
	_profile_dirty = true
	var state: Node = _state()
	if state != null:
		var run_list: Array[String] = state.get("run_unlocks")
		if not run_list.has(id):
			run_list.append(id)
	flush()
	_notice("永久解锁：" + str(row.get("title", id)))


## 统计键对应的存储：单场 -> 房间字典；单局 -> GameState（随槽位存档）；其余 -> 永久档案。
func _store(stat: String) -> Dictionary:
	match _scope(stat):
		"room":
			return _room
		"run":
			var state: Node = _state()
			if state != null:
				return state.get("unlock_run_progress") as Dictionary
			return _room
	var progress: Dictionary = _profile().get("progress", {})
	profile["progress"] = progress
	return progress


static func _scope(stat: String) -> String:
	config()
	var users: Array = _stat_entries.get(stat, [])
	if users.is_empty():
		return "room" if stat.begins_with("room_") else "run" if stat.begins_with("run_") else "profile"
	return str((users[0] as Dictionary).get("scope", "profile"))


func _mark_dirty(stat: String) -> void:
	if _scope(stat) in ["profile", "event"]:
		_profile_dirty = true


## ===== 永久档案读写 =====

## 有存档槽位时就是该槽位文件；否则退回存档目录下的 profile.save。
func profile_path() -> String:
	var saves: Node = get_parent()
	if saves != null and saves.has_method("slot_path") and int(saves.get("active_slot")) >= 0:
		return str(saves.call("slot_path", int(saves.get("active_slot"))))
	var directory: String = str(saves.get("save_dir")) if saves != null and saves.get("save_dir") != null else "user://saves"
	return "%s/%s" % [directory, PROFILE_FILE]


func _profile() -> Dictionary:
	var path: String = profile_path()
	if path == _profile_path and not profile.is_empty():
		return profile
	## 切换槽位前先把上一份档案未落盘的累计写回原文件。
	flush()
	_profile_path = path
	profile = {"version": PROFILE_VERSION, "unlocked": {}, "progress": {}}
	if FileAccess.file_exists(path):
		var file: FileAccess = FileAccess.open(path, FileAccess.READ)
		if file != null:
			var value: Variant = file.get_var()
			file.close()
			if value is Dictionary and int((value as Dictionary).get("version", 0)) == PROFILE_VERSION:
				profile = value as Dictionary
	return profile


## 有变化才写盘：解锁时立即写，累计统计在换房与整局结束时写。
func flush() -> void:
	if not _profile_dirty or profile.is_empty():
		return
	_profile_dirty = false
	var path: String = _profile_path if not _profile_path.is_empty() else profile_path()
	profile["saved_at"] = int(Time.get_unix_time_from_system())
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("永久档案写入失败：%s" % path)
		return
	file.store_var(profile)
	file.close()


## 建立一份全新的档案并落盘（新游戏建档、回归测试清空）；新档只开放初始危机等级。
func reset_profile() -> void:
	_profile_path = profile_path()
	profile = {"version": PROFILE_VERSION, "unlocked": {}, "progress": {},
		"created_at": int(Time.get_unix_time_from_system()), "crisis_unlocked": CrisisLevel.new_profile_unlocked()}
	_profile_dirty = true
	flush()


## 删除槽位后丢弃对应的缓存（不写回），避免旧数据被重新落盘。
func forget_profile(path: String) -> void:
	if path == _profile_path:
		_profile_path = ""
		profile = {}
		_profile_dirty = false


## 档案累计统计的当前值（开局福利等进度判定用，不要求正式局）。
func progress_value(stat: String) -> float:
	return float((_profile().get("progress", {}) as Dictionary).get(stat, 0.0))


## 本档已解锁的最高危机等级；没有记录的老档案按配置的老档等级。剧情模式（0级）恒可选，战斗模式至少开放1级。
func crisis_unlocked() -> int:
	return CrisisLevel.clamp_level(maxi(1, int(_profile().get("crisis_unlocked", CrisisLevel.legacy_profile_unlocked()))))


## 上次开局所选危机等级；没有记录时停在剧情模式（0级）。
func crisis_last() -> int:
	return CrisisLevel.clamp_level(int(_profile().get("crisis_last", 0)))


## 记下本次开局所选危机等级并落盘。
func set_crisis_last(level: int) -> void:
	var record: Dictionary = _profile()
	if int(record.get("crisis_last", -1)) == level:
		return
	record["crisis_last"] = level
	_profile_dirty = true
	flush()


## 正式通关：以已解锁的最高级通关才开放下一级，结算页读取本局新解锁的等级。
func _unlock_next_crisis(level: int, state: Node) -> void:
	var unlocked: int = crisis_unlocked()
	if level < unlocked or unlocked >= CrisisLevel.max_level():
		return
	_profile()["crisis_unlocked"] = unlocked + 1
	_profile_dirty = true
	state.set("crisis_unlocked_this_run", unlocked + 1)


## 档案标记（已播放的操作指引等）。
func has_mark(id: String) -> bool:
	return (_profile().get("marks", {}) as Dictionary).has(id)


## 写入档案标记并立即落盘。
func set_mark(id: String) -> void:
	var marks: Dictionary = _profile().get("marks", {})
	if marks.has(id):
		return
	marks[id] = true
	profile["marks"] = marks
	_profile_dirty = true
	flush()


## 结算页使用的状态快照：每个条目的解锁状态与当前进度（单局/单场条件不显示跨局进度）。
func status_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for value: Variant in entries():
		var row: Dictionary = (value as Dictionary).duplicate(true)
		var stat: String = str(row.get("stat", ""))
		row["unlocked"] = is_unlocked(str(row.get("id", "")))
		row["progress"] = float(_store(stat).get(stat, 0.0)) if str(row.get("scope", "")) in ["profile", "event", "run"] else 0.0
		rows.append(row)
	return rows


## ===== 小工具 =====

static func _active() -> PermanentUnlocks:
	var unlocks: PermanentUnlocks = instance()
	return unlocks if unlocks != null and unlocks.tracking() else null


## 不引用 Player 类型：避免工具脚本先于 autoload 编译时连带 GameState 标识符报错。
static func _role(actor: Object) -> String:
	if actor == null or not is_instance_valid(actor) or not (actor is Node) or not (actor as Node).is_in_group(&"player"):
		return ""
	var state: Node = _state()
	var role: String = str(state.call("role_of", actor)) if state != null else ""
	return role if role in PARTY_ROLES else ""


## Boss 判定：配置为 BOSS 的敌人，或带 defeated 信号的专属 Boss 脚本（百夫长、黑蓑、陈/星熊）。
static func _is_boss(enemy: Node) -> bool:
	if enemy.has_signal(&"defeated"):
		return true
	var enemy_config: Variant = enemy.get("config")
	return enemy_config is EnemyConfig and (enemy_config as EnemyConfig).enemy_type == EnemyConfig.EnemyType.BOSS


static func _state() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("GameState") if tree != null and tree.root != null else null


## 沿用共享 HUD 提示；没有 HUD 的房间退回房间自身提示。
func _notice(message: String) -> void:
	var room: Node = get_tree().current_scene
	if room == null:
		return
	var ui: Node = room.get_node_or_null("UI")
	if ui != null and ui.has_method("show_pickup_notice"):
		ui.call_deferred("show_pickup_notice", message)
	elif room.has_method("_show_notice"):
		room.call_deferred("_show_notice", message)
