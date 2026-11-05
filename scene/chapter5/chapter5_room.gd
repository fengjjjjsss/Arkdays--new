## ===== 第五层房间：复用第四层房间流程，独立注册表、十一房正式路线与试玩出口 =====
## 正式路线（chapter5_route.gd）：初始房→九间选路房→Boss，状态存 GameState.floor5_route_state；
## 战斗、商店、奖励、事件与Boss房都用本脚本。F6/F1 直达的战斗图仍走独立试玩选路（chapter5_preview_route.gd）。
## Boss房是博士关底（Chapter5DoctorBattle）：博士生命归零后播放未完待续并以胜利结算本局；全员倒地按正式规则失败。
## Boss房标题后先播开战剧情 chapter5_doctor_intro（每局一次）交代博士的费用、回费单位与情报来源，剧情期间房间冻结。
extends Chapter4Room
class_name Chapter5Room

const REGISTRY: String = "res://resources/config/chapter5_rooms.json"
const ENDING_DELAY: float = 2.5 ## 博士败退后到未完待续的停顿（战斗时钟，暂停时不走）。

@export var enemy_hp_bonus: int = 4 ## 第五层敌方出生时在全部生命倍率之后固定加值。
@export var enemy_defense_bonus: float = 0.5 ## 第五层敌方物防环境加值。
@export var enemy_magic_resistance_bonus: float = 0.5 ## 第五层敌方法抗环境加值。

var ground_blend_cells: int = 0 ## 本房实际铺下的材质过渡格数。
var wall_edge_count: int = 0 ## 本房墙体外露描边条数（轮廓层）。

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

## 博士关底：标题播完后用剧情交代博士机制（正式路线与直达试玩相同）；其余房沿用第四层开场判定。
func _play_chapter_intro() -> void:
	if room_id != "c5_boss":
		super._play_chapter_intro()
		return
	var dialogue: Script = load("res://scene/systems/campaign_dialogue.gd") as Script
	if bool(dialogue.call("has_seen", "chapter5_doctor_intro")):
		return
	var ui: Node = get_node_or_null("UI")
	while is_inside_tree() and ui != null and bool(ui.get("level_intro_playing")):
		await get_tree().process_frame
	if is_inside_tree():
		await dialogue.call("play_once", self, "chapter5_doctor_intro")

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

## 清房结算沿用第四层；博士关底胜利后接未完待续（正式路线与直达试玩同一终局入口）。
## 终局节点在本信号内同步挂上：随后发出的清波信号据此不走通用胜利画面；只把黑幕延后。
func _on_room_completed(reason: String) -> void:
	var first: bool = not room_cleared
	super._on_room_completed(reason)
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

## 留出博士败退的片刻再显示未完待续；离树或终局已进入后续阶段时不重复。
func _present_ending(ending: Node) -> void:
	if not is_inside_tree():
		return
	await get_tree().create_timer(ENDING_DELAY, false).timeout
	if is_inside_tree() and is_instance_valid(ending) and str(ending.get("phase")) == "waiting":
		ending.call("show_to_be_continued")

const FLOOR_INDEX: int = 5 ## 插曲白名单与回报按第五层独立章节查询。

## P4第五层插曲：普通/难/高难自然门战图按 battle_interludes.json 第五层白名单开战前冻结（30%、每房至多一次）；
## 图内有占位指挥官K不算Boss房；Boss、事件伏击与事件挑战照第四层口径排除。
## 其后判米莎夺取（MishaSeize），再判博士接管插曲（DoctorTakeover）：三者互斥，一房只占一个插曲名额。
func _install_interlude(battle: Chapter4Battle, tier: String) -> void:
	if boss_encounter or bool(get_meta(&"event_ambush_battle", false)) or _is_event_challenge():
		return
	_install_battle_interlude(battle, tier)
	MishaSeize.install(self, battle, tier, loot_key, not standalone_preview)
	DoctorTakeover.install(self, battle, tier, loot_key, route.depth if route != null and not standalone_preview else 0, not standalone_preview)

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
