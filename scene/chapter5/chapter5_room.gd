## ===== 第五层房间：复用第四层房间流程，独立注册表、十一房正式路线与试玩出口 =====
## 正式路线（chapter5_route.gd）：初始房→九间选路房→Boss，状态存 GameState.floor5_route_state；
## 战斗、商店、奖励、事件与Boss房都用本脚本。F6/F1 直达的战斗图仍走独立试玩选路（chapter5_preview_route.gd）。
## Boss房是博士关底（Chapter5DoctorBattle）：博士生命归零后播放战后剧情、开放中央蓝门并进入终局房；全员倒地按正式规则失败。
## Boss房标题后先播开战剧情 chapter5_doctor_intro（每局一次）交代博士的费用、回费单位与情报来源，剧情期间房间冻结。
## 正式路线按深度触发主线剧情：进房标题后播放，一房至多一段，走过的深度门槛由下一间房补上；米莎被夺后改由关底的 chapter5_taken 收束。
extends Chapter4Room
class_name Chapter5Room

const REGISTRY: String = "res://resources/config/chapter5_rooms.json"
const BOSS_HUD_ROW_HEIGHT: float = 52.0 ## 名字、血量与充能条组成一行。
const TAKEOVER_BOSS_HUD_TOP: float = 156.0 ## 有接管时为名册和指令气泡留出顶部空间。
const ENDING_DELAY: float = 2.5 ## 博士败退后到战后剧情的停顿（战斗时钟，暂停时不走）。
## 路线深度门槛 -> 主线剧情，按顺序取第一段未看过的。
const DEPTH_STORIES: Array[Array] = [[3, "chapter5_misha_doubt"], [5, "chapter5_doctor_shadow"], [7, "chapter5_misha_choice"], [9, "chapter5_bomb"]]

@export var enemy_hp_bonus: int = 4 ## 第五层敌方出生时在全部生命倍率之后固定加值。
@export var enemy_defense_bonus: float = 0.5 ## 第五层敌方物防环境加值。
@export var enemy_magic_resistance_bonus: float = 0.5 ## 第五层敌方法抗环境加值。

var ground_blend_cells: int = 0 ## 本房实际铺下的材质过渡格数。
var wall_edge_count: int = 0 ## 本房墙体外露描边条数（轮廓层）。

var _airdrop_boss_huds: Dictionary[int, BossHud] = {} ## 已验证落地、仍在场的首领，按落地顺序排列。

## 子节点入树前登记环境加值，覆盖驻军、后续波次、精英、Boss与堡垒。
## 房间根与道具层开启 Y 排序：晶簇/残骸道具与角色、敌人按脚底高低前后遮挡，站在道具前方时不再被盖住头。
func _enter_tree() -> void:
	y_sort_enabled = true
	var props: Node2D = get_node_or_null("Props") as Node2D
	if props != null:
		props.y_sort_enabled = true
	if not child_entered_tree.is_connected(_enable_formation_y_sort):
		child_entered_tree.connect(_enable_formation_y_sort)
	set_meta(&"chapter5_boss_aura_room", true)
	set_meta(&"enemy_hp_bonus", enemy_hp_bonus)
	set_meta(&"enemy_defense_bonus", enemy_defense_bonus)
	set_meta(&"enemy_magic_resistance_bonus", enemy_magic_resistance_bonus)
	super._enter_tree()

## 编队本身不画图：开启嵌套 Y 排序，让敌人、Boss 与我方支援按各自脚点与晶簇排序。
## 监听直属子节点可覆盖开场编队、后续波次、博士部署和百夫长，不影响其他章节。
func _enable_formation_y_sort(child: Node) -> void:
	if child is Chapter4Unit:
		(child as Chapter4Unit).y_sort_enabled = true

## 先按已保存的地面瓦片铺材质过渡层（不同地面衔接不硬切）与墙体轮廓层，登记独立选路，再走第四层房间流程。
func _ready() -> void:
	ground_blend_cells = int(load("res://scene/chapter5/floor5_ground_blend.gd").call("build", self))
	wall_edge_count = int(load("res://scene/chapter5/floor5_wall_edges.gd").call("build", self))
	if standalone_preview:
		load("res://scene/chapter5/chapter5_preview_route.gd").call("enter", room_id)
	super._ready()

## 进房剧情：博士关底交代机制（正式路线与直达试玩相同），米莎被夺时先补 chapter5_taken；
## 其余正式房按深度取一段主线剧情，首次遇到堡垒再接一段操作指引。
func _entry_stories() -> Array[String]:
	var stories: Array[String] = []
	if room_id == "c5_boss":
		if not standalone_preview and MishaState.taken():
			stories.append("chapter5_taken")
		stories.append("chapter5_doctor_intro")
		return stories
	if standalone_preview or route == null:
		return stories
	var dialogue: Script = load("res://scene/systems/campaign_dialogue.gd") as Script
	if not MishaState.taken():
		for entry: Array in DEPTH_STORIES:
			if route.depth >= int(entry[0]) and not bool(dialogue.call("has_seen", str(entry[1]))):
				stories.append(str(entry[1]))
				break
	if not find_children("*", "Chapter5Fortress", true, false).is_empty():
		stories.append("guide_fortress")
	return stories

## 第五层房间描述来自独立注册表，ID 带 c5_ 前缀不与第四层同名图冲突。
func registry_path() -> String:
	return REGISTRY

## 第五层正式路线：十一房选路，状态独立于第四层。
func _new_route() -> Chapter4Route:
	return Chapter5Route.new()

## 第五层路线快照。
func _route_state() -> Dictionary:
	return GameState.floor5_route_state

## 写回第五层路线快照。
func _store_route_state(state: Dictionary) -> void:
	GameState.floor5_route_state = state

## 第五层房间序号接在第四层终局之后。
func _level_index_base() -> int:
	return Chapter5Route.LEVEL_BASE

## 第五层搜刮与关内掉落按第五层规则结算。
func reward_chapter() -> int:
	return FLOOR_INDEX

## 清房结算沿用第四层；博士关底胜利后接战后剧情与中央蓝门（正式路线与直达试玩同一终局入口）。
## 终局节点在本信号内同步挂上：随后发出的清波信号据此不走通用胜利画面；只把黑幕延后。
func _on_room_completed(reason: String) -> void:
	var first: bool = not room_cleared
	super._on_room_completed(reason)
	if first and room_cleared:
		for id: int in _airdrop_boss_huds.keys():
			_remove_airdrop_boss_hud(id)
	MishaSeize.append_loot(loot_key)
	if first and room_id == "c5_boss" and reason in ["doctor", "debug"] and not has_node("Chapter4Finale"):
		var ending: Node = (load("res://scene/chapter4/chapter4_finale.gd") as Script).new() as Node
		ending.name = "Chapter4Finale"
		add_child(ending)
		_present_ending.call_deferred(ending)

## 米莎已被夺走时，本房出口改为只通博士关底；写回快照后中断继续仍按同一路线重放。
func _configure_exits() -> void:
	if not standalone_preview and route is Chapter5Route and MishaState.taken():
		(route as Chapter5Route).jump_to_boss()
		_store_route_state(route.capture())
	super._configure_exits()

## 留出博士败退的片刻再接战后剧情；离树或终局已进入后续阶段时不重复。
func _present_ending(ending: Node) -> void:
	if not is_inside_tree():
		return
	await get_tree().create_timer(ENDING_DELAY, false).timeout
	if is_inside_tree() and is_instance_valid(ending) and str(ending.get("phase")) == "waiting":
		ending.call("begin_doctor_ending")

const FLOOR_INDEX: int = 5 ## 插曲白名单与回报按第五层独立章节查询。

## P4第五层插曲：普通/难/高难自然门战图按 battle_interludes.json 第五层白名单开战前冻结（30%、每房至多一次）；
## 图内有占位指挥官K不算Boss房；Boss、事件伏击与事件挑战照第四层口径排除。
## 其后判米莎夺取（MishaSeize），再判博士接管插曲（DoctorTakeover）：三者互斥，一房只占一个插曲名额。
func _install_interlude(battle: Chapter4Battle, tier: String) -> void:
	set_process(false)
	if has_boss_drop_loot() and battle is Chapter5Battle:
		var gate_battle: Chapter5Battle = battle as Chapter5Battle
		gate_battle.hostile_event.connect(_on_airdrop_event.bind(gate_battle))
	if boss_encounter or bool(get_meta(&"event_ambush_battle", false)) or _is_event_challenge():
		return
	_install_battle_interlude(battle, tier)
	MishaSeize.install(self, battle, tier, loot_key, not standalone_preview)
	DoctorTakeover.install(self, battle, tier, loot_key, route.depth if route != null and not standalone_preview else 0, not standalone_preview)

## 难图与高难共用清场搜刮页，空降干员的专属藏品在清场时加入该页。
func has_boss_drop_loot() -> bool:
	return str(descriptor.get("tier", "")) in ["hard", "extreme"]


## 只给通过真实落点校验的敌方干员建血条，高难可同时追踪两个独立目标。
func _on_airdrop_event(key: String, action: String, battle: Chapter5Battle) -> void:
	if room_cleared or action != "dispatched" or not key.begins_with("boss_drop:"):
		return
	var template: String = key.trim_prefix("boss_drop:")
	for unit: Chapter4Unit in battle.units:
		if not is_instance_valid(unit) or unit.template_id != template or not unit.has_meta(&"chapter5_boss_drop"):
			continue
		var group: Chapter5BossUnit = unit as Chapter5BossUnit
		if group == null or not is_instance_valid(group.boss) or group.boss.is_dead:
			continue
		var id: int = group.boss.get_instance_id()
		if _airdrop_boss_huds.has(id):
			continue
		var hud: BossHud = BossHud.new()
		_airdrop_boss_huds[id] = hud
		add_child(hud)
		hud.setup(group.boss, "AirdropBossHUD_%d" % id)
		group.boss.defeated.connect(_on_airdrop_boss_defeated.bind(id), CONNECT_ONE_SHOT)
		set_process(true)
		_process(0.0)
		return


## 逐帧读取独立血量与充能，现存血条自动补位；调试移除的Boss也会被清理。
func _process(_delta: float) -> void:
	var battle: Chapter5Battle = get_node("WaveSpawner") as Chapter5Battle
	var doctor_hud: CanvasLayer = battle.doctor.hud if is_instance_valid(battle.doctor) else null
	var top: float = TAKEOVER_BOSS_HUD_TOP if is_instance_valid(doctor_hud) and doctor_hud.visible else BossHud.DEFAULT_TOP
	for id: int in _airdrop_boss_huds.keys():
		var boss: Enemy = instance_from_id(id) as Enemy if is_instance_id_valid(id) else null
		if boss == null or boss.is_dead or boss.is_queued_for_deletion():
			_remove_airdrop_boss_hud(id)
			continue
		var hud: BossHud = _airdrop_boss_huds[id]
		hud.set_top_offset(top)
		hud.refresh()
		top += BOSS_HUD_ROW_HEIGHT


## 首领阵亡时只收起它的血条。
func _on_airdrop_boss_defeated(_boss: Node, id: int) -> void:
	_remove_airdrop_boss_hud(id)


## 清除血条及其低血动画；场上无首领时不再逐帧刷新。
func _remove_airdrop_boss_hud(id: int) -> void:
	var hud: BossHud = _airdrop_boss_huds.get(id) as BossHud
	if hud == null:
		return
	_airdrop_boss_huds.erase(id)
	hud.hide()
	hud.stop_low_hp_tween()
	hud.queue_free()
	if _airdrop_boss_huds.is_empty():
		set_process(false)


## 第五层白名单战斗插曲（编队替换类）。
func _install_battle_interlude(battle: Chapter4Battle, tier: String) -> void:
	if not BattleInterlude.eligible_tier(tier) or BattleInterlude.candidates_for(FLOOR_INDEX, room_id, tier).is_empty():
		return
	var task: BattleInterludeTask = BattleInterludeTask.new()
	task.setup(self, FLOOR_INDEX, room_id, tier, loot_key)
	add_child(task)
	task.attach_battle(battle)

## 试玩出口（测试性质）：第五层独立选路只给本条路线未走过的图，走完回开始界面；见 chapter5_preview_route.gd。
func _preview_exit_choices() -> Array[Dictionary]:
	return load("res://scene/chapter5/chapter5_preview_route.gd").call("choices", room_id) as Array[Dictionary]
