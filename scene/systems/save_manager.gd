## ===== 五栏存档：独立进度档案、当前档选择与中断局检查点 =====
## 永久档案和银行沿用旧格式；本局纯数据独立写入 slot_N_run.save。
## 继续游戏重建中断房间，沿用入房生命/装备检查点及最新成长、领奖和交易账本。
extends Node

const SLOT_COUNT: int = 5
const RUN_VERSION: int = 2 ## 中断局数据格式；2 起记录危机等级，旧版中断局读到即删除。
var save_dir: String = "user://saves" ## 回归测试改到独立目录，避免碰玩家存档。
const TITLE_SCENE: String = "res://scene/title_screen.tscn"
const SUMMARY_SCENE: String = "res://scene/run_summary.tscn"
const FIRST_ROOM: String = "res://scene/tutorial.tscn"
const FLOOR_NAMES: Array[String] = ["第一层", "第二层", "第三层", "第四层", "第五层"]
## 首次击败庞贝后，该档开局奖励房改为开局补给三选一。
const VETERAN_PROGRESS: String = "boss_pompeii"
## 操作指引：剧情模式每局完整播放，战斗模式一律不播（见 guide_seen）。
## 只收纯操作教学；带剧情的章首/Boss 对白不在此列，两种模式每局照常播放。
const OPERATION_GUIDES: Array[String] = [
	"floor1_intro", "first_loot_surprise", "tutorial", "hint_floor2_street", "hint_floor2_canal",
	"ch3_hint_sandridge", "ch3_hint_quarry", "skull_tutorial", "floor2_practice", "platform_practice",
	"guide_floor4_orders", "guide_floor5_route", "guide_fortress", "guide_misha_seize", "guide_doctor_takeover",
]

const ENDING_KEY: String = "run:ending" ## chapter4_events 中记录本局走到的结局。
const ENDING_MARK_PREFIX: String = "ending:" ## 档案标记前缀：本档达成过的结局。
const TITLE_THEME_ENDING: String = "skull_sacrifice" ## 当前存档达成过此结局时，结算页与开始界面换曲换景。
var active_slot: int = -1 ## 当前局所属的存档槽位；-1 = 不存档。
var pending_summary: Dictionary = {} ## 交给结算场景的档案数据。
var _ending: bool = false
var _checkpoint_room_id: int = 0 ## 初始化完成、可以保存的房间实例。
var _save_elapsed: float = 0.0 ## 每五秒兜底落盘；返回标题和关窗同步保存。
var _selection_dir: String = "" ## 最近读取选择文件的目录，测试目录互不串档。


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	## 进度档案与银行随存档目录切换（测试目录同样隔离）。
	var unlocks: Node = (load("res://scene/systems/permanent_unlocks.gd") as Script).new() as Node
	unlocks.name = "PermanentUnlocks"
	add_child(unlocks)
	get_tree().scene_changed.connect(_on_scene_changed)


func slot_count() -> int:
	return SLOT_COUNT


func slot_path(slot: int) -> String:
	return "%s/slot_%d.save" % [save_dir, slot]


## 该槽位的永久银行文件（与进度档案同生同灭）。
func bank_path(slot: int) -> String:
	return "%s/slot_%d_bank.cfg" % [save_dir, slot]


## 该槽位最近一局结束时的源石锭流水（下一局结束覆盖）。
func ingot_ledger_path(slot: int) -> String:
	return "%s/slot_%d_last_run_ingots.txt" % [save_dir, slot]


## 本局结束时把源石锭流水写到槽位旁，玩家反馈经济异常时可直接取用。
func _write_ingot_ledger(state: Node) -> void:
	if active_slot < 0:
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(save_dir))
	var file: FileAccess = FileAccess.open(ingot_ledger_path(active_slot), FileAccess.WRITE)
	if file == null:
		return
	file.store_string(str(state.call("ingot_ledger_text")))
	file.close()


## 槽位里是否有可用的进度档案（旧版本的当局存档视为空槽）。
func has_slot(slot: int) -> bool:
	return not _read(slot).is_empty()


## 槽位概要（标题界面列表用）；空槽或损坏返回空字典。
func slot_info(slot: int) -> Dictionary:
	var data: Dictionary = _read(slot)
	if data.is_empty():
		return {}
	var unlocked_ids: Dictionary = data.get("unlocked", {}) as Dictionary
	var unlocked: int = 0
	for value: Variant in PermanentUnlocks.entries():
		if unlocked_ids.has(str((value as Dictionary).get("id", ""))):
			unlocked += 1
	var progress: Dictionary = data.get("progress", {}) as Dictionary
	return {
		"runs": int(data.get("runs", 0)),
		"clears": int(data.get("clears", 0)),
		"unlocked": unlocked,
		"total": PermanentUnlocks.entries().size(),
		"veteran": float(progress.get(VETERAN_PROGRESS, 0.0)) >= 1.0,
		"play_seconds": float(data.get("play_seconds", 0.0)),
		"saved_at": int(data.get("saved_at", data.get("created_at", 0))),
		"can_continue": can_continue(slot),
		"crisis_unlocked": maxi(1, int(data.get("crisis_unlocked", CrisisLevel.legacy_profile_unlocked()))),
		"room_title": str(_read_run(slot).get("room_title", "")),
	}


## ===== 开局 =====

## 中断局文件与永久进度分开，兼容已有三个档案且不改写旧格式。
func run_path(slot: int) -> String:
	return "%s/slot_%d_run.save" % [save_dir, slot]


## 标题首次进入时恢复最近所选档；没有任何档案时自动建立第一档。
func ensure_active_slot() -> int:
	if _selection_dir != save_dir:
		_selection_dir = save_dir
		active_slot = -1
		var selection: ConfigFile = ConfigFile.new()
		if selection.load(save_dir + "/selection.cfg") == OK:
			active_slot = int(selection.get_value("save", "active_slot", -1))
	if has_slot(active_slot):
		return active_slot
	for slot: int in range(SLOT_COUNT):
		if has_slot(slot):
			select_slot(slot)
			return active_slot
	create_slot(0)
	return active_slot


## 新建只使用空栏位，不开始对局、不覆盖现有进度。
func create_slot(slot: int) -> bool:
	if slot < 0 or slot >= SLOT_COUNT or has_slot(slot) or bool(_state().get("run_timer_active")):
		return false
	_unlocks().call("flush")
	active_slot = slot
	_unlocks().call("reset_profile")
	_write_selection()
	return has_slot(slot)


## 选择档案仅改变当前载入档，不开始游戏。
func select_slot(slot: int) -> bool:
	if not has_slot(slot) or bool(_state().get("run_timer_active")):
		return false
	_unlocks().call("flush")
	active_slot = slot
	_write_selection()
	return true


## 保存选择到当前存档目录；F6 与未选档的测试不会写玩家文件。
func _write_selection() -> void:
	_selection_dir = save_dir
	var selection: ConfigFile = ConfigFile.new()
	selection.set_value("save", "active_slot", active_slot)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(save_dir))
	var path: String = save_dir + "/selection.cfg"
	if selection.save(path + ".tmp") == OK:
		DirAccess.rename_absolute(ProjectSettings.globalize_path(path + ".tmp"), ProjectSettings.globalize_path(path))


## 当前档已解锁的最高危机等级（标题滚轮上限）。
func crisis_unlocked() -> int:
	return int(_unlocks().call("crisis_unlocked"))


## 当前档上次开局所选的危机等级（标题滚轮初始位置）。
func crisis_last() -> int:
	return mini(int(_unlocks().call("crisis_last")), crisis_unlocked())


## 新游戏沿用当前档的永久进度，自动放弃其中尚未结束的一局；crisis < 0 时沿用上次所选危机等级。
func start_new_game(slot: int = -1, crisis: int = -1) -> void:
	if slot < 0:
		slot = active_slot
	if slot < 0 or slot >= SLOT_COUNT:
		return
	if not has_slot(slot) and not create_slot(slot):
		return
	begin_run(slot, crisis)


## 旧读取入口保留为选择档案；继续游戏必须显式调用 continue_game。
func load_slot(slot: int) -> bool:
	return select_slot(slot)


## 开新一局：保留永久档案与银行，移除旧本局并立即保存初始房检查点。
## 危机等级限制在本档已解锁范围内，并记为下次开局的默认选择。
func begin_run(slot: int, crisis: int = -1) -> void:
	if not has_slot(slot):
		return
	_unlocks().call("flush")
	var state: Node = _state()
	state.set("run_timer_active", false)
	state.call("reset_run")
	active_slot = slot
	var chosen: int = crisis if crisis >= 0 else int(_unlocks().call("crisis_last"))
	chosen = clampi(chosen, 0, int(_unlocks().call("crisis_unlocked")))
	state.set("crisis_level", chosen)
	## 危机0为剧情模式；危机1起为战斗模式，三人组从初次补给出发。
	var mode: String = RunMode.for_crisis(chosen)
	state.set("run_mode", mode)
	if mode == RunMode.BATTLE:
		state.set("kingslayer_unlocked", true)
		state.set("skullshatterer_unlocked", true)
	_unlocks().call("set_crisis_last", chosen)
	_ending = false
	pending_summary.clear()
	_checkpoint_room_id = 0
	_remove_run(slot)
	_write_selection()
	state.set("run_timer_active", true)
	var first_room: String = RunMode.first_room(mode, FIRST_ROOM)
	_write_run(first_room, "初始房" if first_room == FIRST_ROOM else "初次补给")
	get_tree().paused = false
	preload("res://scene/world/room_transition.gd").go(first_room)


## 当前档是否有可恢复的中断局；旧进度档案没有本局时返回 false。
func can_continue(slot: int = -1) -> bool:
	return not _read_run(active_slot if slot < 0 else slot).is_empty()


## 恢复本局纯数据，再按现有入房检查点规则重建中断房间。
func continue_game() -> bool:
	var data: Dictionary = _read_run(active_slot)
	if data.is_empty() or bool(_state().get("run_timer_active")):
		return false
	var state: Node = _state()
	if not _restore_bank(data):
		return false
	if not bool(state.call("import_run_state", data["state"])):
		return false
	if not (state.get("room_checkpoint") as Dictionary).is_empty():
		state.call("restore_room_checkpoint")
	_ending = false
	pending_summary.clear()
	_checkpoint_room_id = 0
	state.set("run_timer_active", true)
	get_tree().paused = false
	return preload("res://scene/world/room_transition.gd").go(str(data["scene_path"])) == OK


## 删除档案、银行和中断局；删当前档后优先切到其他现存档案。
func delete_slot(slot: int) -> void:
	if slot < 0 or slot >= SLOT_COUNT:
		return
	_unlocks().call("forget_profile", slot_path(slot))
	for path: String in [slot_path(slot), bank_path(slot), bank_path(slot) + ".tmp", run_path(slot), run_path(slot) + ".tmp", ingot_ledger_path(slot)]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if active_slot == slot:
		active_slot = -1
		_state().set("run_timer_active", false)
		_checkpoint_room_id = 0
		for candidate: int in range(SLOT_COUNT):
			if has_slot(candidate):
				active_slot = candidate
				break
		_write_selection()


## 原子写入中断局，失败保留上一份可用文件。
func _write_run(path: String, title: String) -> bool:
	var target: String = run_path(active_slot)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(save_dir))
	var file: FileAccess = FileAccess.open(target + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_var({"version": RUN_VERSION, "scene_path": path, "room_title": title,
		"saved_at": int(Time.get_unix_time_from_system()), "state": _state().call("export_run_state"),
		"bank_text": FileAccess.get_file_as_string(bank_path(active_slot)) if FileAccess.file_exists(bank_path(active_slot)) else ""})
	file.flush()
	var error: Error = file.get_error()
	file.close()
	if error != OK:
		return false
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(target + ".tmp"), ProjectSettings.globalize_path(target)) == OK


## 不反序列化对象；只接受本项目仍存在的游戏房间和完整的纯数据字典。
func _read_run(slot: int) -> Dictionary:
	if not has_slot(slot) or not FileAccess.file_exists(run_path(slot)):
		return {}
	var file: FileAccess = FileAccess.open(run_path(slot), FileAccess.READ)
	if file == null:
		return {}
	var value: Variant = file.get_var()
	file.close()
	if not value is Dictionary:
		return {}
	var data: Dictionary = value as Dictionary
	var path: String = RunMode.migrate_battle_scene(str(data.get("scene_path", "")))
	if int(data.get("version", 0)) != RUN_VERSION:
		## 危机等级之前的旧中断局不能补出可靠的等级，直接作废。
		_remove_run(slot)
		return {}
	if not data.get("state") is Dictionary:
		return {}
	if not path.begins_with("res://scene/") or not path.ends_with(".tscn") or path in [TITLE_SCENE, SUMMARY_SCENE] or not ResourceLoader.exists(path):
		return {}
	if not bool(_state().call("validate_run_state", data["state"])) or not data.get("bank_text") is String:
		return {}
	var bank_text: String = str(data["bank_text"])
	if not bank_text.is_empty():
		var bank: ConfigFile = ConfigFile.new()
		if bank.parse(bank_text) != OK:
			return {}
	data["scene_path"] = path
	return data


## 银行与本局钱包使用同一快照；异常中断时回滚到最后一次完整落盘的事务。
func _restore_bank(data: Dictionary) -> bool:
	var text: String = str(data.get("bank_text", ""))
	var path: String = bank_path(active_slot)
	if text.is_empty():
		return not FileAccess.file_exists(path) or DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK
	var bank: ConfigFile = ConfigFile.new()
	if bank.parse(text) != OK or bank.save(path + ".tmp") != OK:
		return false
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(path + ".tmp"), ProjectSettings.globalize_path(path)) == OK


## 清除已结束或已放弃的本局，不影响该档永久进度。
func _remove_run(slot: int) -> void:
	for path: String in [run_path(slot), run_path(slot) + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## 等队伍恢复与选路初始化完成，再启用该房间自动保存。
func _on_scene_changed() -> void:
	_checkpoint_room_id = 0
	var room: Node = get_tree().current_scene
	if room == null or room.scene_file_path in [TITLE_SCENE, SUMMARY_SCENE]:
		return
	var room_id: int = room.get_instance_id()
	for frame: int in range(4):
		await get_tree().physics_frame
		if not is_instance_id_valid(room_id) or get_tree().current_scene != instance_from_id(room_id):
			return
	_checkpoint_room_id = room_id
	save_checkpoint()


## 保存最新成长和防重复账本；生命/装备的恢复仍使用房间入场检查点。
func save_checkpoint() -> bool:
	var room: Node = get_tree().current_scene
	if active_slot < 0 or _ending or not bool(_state().get("run_timer_active")) or room == null:
		return false
	if room.get_instance_id() != _checkpoint_room_id or not has_slot(active_slot):
		return false
	_save_elapsed = 0.0
	_unlocks().call("flush")
	return _write_run(room.scene_file_path, room_title(room))


## 五秒兜底保存；暂停期间不推进时间，返回标题/关窗另有同步保存。
func _process(delta: float) -> void:
	if get_tree().paused or not bool(_state().get("run_timer_active")):
		return
	_save_elapsed += delta
	if _save_elapsed >= 5.0:
		save_checkpoint()


## 窗口关闭通知在场景卸载前落盘，直接退出同样可以继续。
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_checkpoint()


## ===== 档案进度 =====

## 开局奖励房是否改为开局补给三选一：战斗模式总是如此（保留惊喜I一项），剧情模式需本档已首次击败庞贝。
func veteran_start() -> bool:
	if RunMode.is_battle():
		return true
	return active_slot >= 0 and float(_unlocks().call("progress_value", VETERAN_PROGRESS)) >= 1.0


## 当前存档是否达成过结局“不可原谅”；开始界面随选中存档切换背景与音乐。
func title_theme_unlocked() -> bool:
	return active_slot >= 0 and bool(_unlocks().call("has_mark", ENDING_MARK_PREFIX + TITLE_THEME_ENDING))


## 操作指引是否视为已看过：不再按存档记录判定，剧情模式每局完整播放，战斗模式一律不播。
func guide_seen(guide_id: String) -> bool:
	return guide_id in OPERATION_GUIDES and RunMode.is_battle()


## 记下本档播放过该操作指引（非指引 id 与无槽位时忽略）；只留档案记录，不再影响是否播放。
func mark_guide_seen(guide_id: String) -> void:
	if active_slot >= 0 and guide_id in OPERATION_GUIDES:
		_unlocks().call("set_mark", "guide:" + guide_id)


func _read(slot: int) -> Dictionary:
	if slot < 0 or slot >= SLOT_COUNT or not FileAccess.file_exists(slot_path(slot)):
		return {}
	var file: FileAccess = FileAccess.open(slot_path(slot), FileAccess.READ)
	if file == null:
		return {}
	var value: Variant = file.get_var()
	file.close()
	if not (value is Dictionary):
		return {}
	var data: Dictionary = value as Dictionary
	if int(data.get("version", 0)) != PermanentUnlocks.PROFILE_VERSION:
		return {}
	return data


## ===== 整局结束 =====

## 失败（全员倒地）或通关：记入档案、生成结算、清空本局，再进入结算画面。进度档案保留。
func end_run(victory: bool) -> void:
	if _ending:
		return
	var ending: String = str((_state().get("chapter4_events") as Dictionary).get(ENDING_KEY, ""))
	if active_slot >= 0 and not ending.is_empty():
		_unlocks().call("set_mark", ENDING_MARK_PREFIX + ending)
	## 先结算终局类永久解锁与出击/通关次数（此时仍是正式局），再进入结算流程。
	PermanentUnlocks.on_run_ended(victory)
	_ending = true
	_remove_run(active_slot)
	_checkpoint_room_id = 0
	var state: Node = _state()
	var room: Node = get_tree().current_scene
	pending_summary = build_summary(state, room, victory)
	_write_ingot_ledger(state)
	state.set("run_timer_active", false)
	state.call("reset_run")
	get_tree().paused = false
	preload("res://scene/world/room_transition.gd").go(SUMMARY_SCENE)


## 结算画面"再来一局"：沿用本局的存档与危机等级继续开新局；没有槽位（开发直开）时回标题选档。
func restart_after_summary() -> void:
	if active_slot < 0 or not has_slot(active_slot):
		return_to_title()
		return
	begin_run(active_slot, int(pending_summary.get("crisis_level", -1)))


## 返回标题：保存可继续的中断局，停止计时并保留当前载入档案。
func return_to_title() -> void:
	save_checkpoint()
	var state: Node = _state()
	state.set("run_timer_active", false)
	_unlocks().call("flush")
	_checkpoint_room_id = 0
	_ending = false
	get_tree().paused = false
	preload("res://scene/world/room_transition.gd").go(TITLE_SCENE)


## 结算档案：小队成员（含各自效果）、藏品、结局、止步位置与本局时间。
func build_summary(state: Node, room: Node, victory: bool) -> Dictionary:
	var effects: Dictionary = (state.get("role_effect_levels") as Dictionary).duplicate(true)
	var fallback: Dictionary = (state.get("chapter4_fallback_counts") as Dictionary).duplicate(true)
	var members: Array[Dictionary] = []
	for role: String in _unlocked_role_list(state):
		members.append({"role": role, "effects": effects.get(role, {}), "fallback": int(fallback.get(role, 0))})
	var room_path: String = room.scene_file_path if room != null else ""
	var unlocks: PermanentUnlocks = get_node_or_null("PermanentUnlocks") as PermanentUnlocks
	return {
		"run_unlocks": (state.get("run_unlocks") as Array).duplicate(),
		"unlock_status": unlocks.status_rows() if unlocks != null else [],
		"victory": victory,
		"ending": str((state.get("chapter4_events") as Dictionary).get(ENDING_KEY, "")),
		"room_title": room_title(room) if room != null else "",
		"floor_label": floor_label(room_path),
		"play_seconds": float(state.get("run_play_seconds")),
		"members": members,
		"collectibles": (state.get("collectibles") as Dictionary).duplicate(true),
		"ingots": int(state.get("originium_ingots")),
		"crisis_level": int(state.get("crisis_level")),
		"crisis_unlocked_now": int(state.get("crisis_unlocked_this_run")),
		"date": Time.get_date_string_from_system(),
	}


func _unlocked_role_list(state: Node) -> Array[String]:
	var roles: Array[String] = ["w"]
	if bool(state.get("kingslayer_unlocked")):
		roles.append("kingslayer")
	if bool(state.get("skullshatterer_unlocked")):
		roles.append("skull")
	return roles


## ===== 房间名称与所属层 =====

## 玩家可见的房间名（与关卡标题同一口径，去掉序号）。
static func room_title(room: Node) -> String:
	if room == null:
		return ""
	var key: String = RunMode.content_scene(room.scene_file_path).get_file().get_basename()
	var names: Dictionary = {
		"tutorial": "初始房", "floor1_0": "小试牛刀", "floor1_1": "虫虫游乐场", "floor1_2": "旋转木马",
		"floor1_3": "皇后大道", "floor1_5": "东南巢穴", "floor1_4": "乐此不疲", "floor1_rabid_hound": "见利忘义", "floor1_reward": "行军补给", "floor1_tutorial_reward": "初次补给", "pompeii_reward": "备战补给",
		"floor2_street": "废城封锁线", "floor2_canal": "排水暗渠", "floor2_yard": "货运堆场",
		"floor2_reward1": "前线补给", "floor2_depot": "废弃仓库", "floor2_junction": "断桥枢纽",
		"floor2_foundry": "冶炼车间", "floor2_reward2": "战前整备", "floor2_arena": "骨肉何在",
		"chapter3_sandridge": "沙脊哨道", "chapter3_quarry": "碎石矿场", "chapter3_canyon": "风蚀峡谷",
		"chapter3_reward3a": "峡谷补给站", "chapter3_wreck": "坠机残骸", "chapter3_watchtower": "白骨哨塔",
		"chapter3_pass": "白石隘口", "chapter3_reward3b": "荒原补给站", "chapter3_camp": "空营计",
		"chapter3_heart": "魔剑所指", "chapter4_boss": "挚彼之手",
	}
	var title: String = str(names.get(key, ""))
	if title.is_empty() and room.get("room_title") != null:
		title = str(room.get("room_title"))
	if title.is_empty():
		title = "未知区域"
	return RoomPresentation.title_without_number(title)


## 场景路径所属的层（教程算第一层）：剧情模式按章节，战斗模式按内容章节所在的层。
static func floor_label(path: String) -> String:
	var chapter: int = _content_chapter(RunMode.canonical(path))
	if chapter <= 0:
		return ""
	return FLOOR_NAMES[clampi(RunMode.rule_floor(chapter), 1, FLOOR_NAMES.size()) - 1]


## 场景路径对应的内容章节；无法归属时返回0。
static func _content_chapter(path: String) -> int:
	var base: String = path.get_file().get_basename()
	## 前三层商店场景与第四层同放 chapter4/，按 shop_floorN 后缀归层。
	for floor_index: int in range(1, 4):
		if base.ends_with("shop_floor%d" % floor_index):
			return floor_index
	if path.begins_with("res://scene/chapter5/"):
		return 5
	if path.begins_with("res://scene/chapter4/"):
		return 4
	if base.begins_with("chapter3_"):
		return 3
	if base.begins_with("floor2_"):
		return 2
	if base.begins_with("floor1_") or base == "tutorial" or base == "pompeii_reward":
		return 1
	return 0


func _unlocks() -> Node:
	return get_node("PermanentUnlocks")


func _state() -> Node:
	return get_node("/root/GameState")
