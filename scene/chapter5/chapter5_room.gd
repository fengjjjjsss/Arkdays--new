## ===== 第五层固定战斗地图：复用第四层房间流程，独立注册表与试玩出口 =====
## 正式第五层路线、章节房数与终局另议；11图（4普通/4难/3高难）每图可 F6 单图试玩、F1 直达。
## 清场后出口走第五层独立选路（测试性质）：只给本条路线未走过的图，走完回到开始界面。
extends Chapter4Room
class_name Chapter5Room

const REGISTRY: String = "res://resources/config/chapter5_rooms.json"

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
	set_meta(&"chapter5_boss_aura_room", true)
	set_meta(&"enemy_hp_bonus", enemy_hp_bonus)
	set_meta(&"enemy_defense_bonus", enemy_defense_bonus)
	set_meta(&"enemy_magic_resistance_bonus", enemy_magic_resistance_bonus)
	super._enter_tree()

## 先按已保存的地面瓦片铺材质过渡层（不同地面衔接不硬切）与墙体轮廓层，登记独立选路，再走第四层房间流程。
func _ready() -> void:
	ground_blend_cells = int(load("res://scene/chapter5/floor5_ground_blend.gd").call("build", self))
	wall_edge_count = int(load("res://scene/chapter5/floor5_wall_edges.gd").call("build", self))
	if standalone_preview:
		load("res://scene/chapter5/chapter5_preview_route.gd").call("enter", room_id)
	super._ready()

## 第五层房间描述来自独立注册表，ID 带 c5_ 前缀不与第四层同名图冲突。
func registry_path() -> String:
	return REGISTRY

const FLOOR_INDEX: int = 5 ## 插曲白名单与回报按第五层独立章节查询。

## P4第五层插曲：普通/难/高难自然门战图按 battle_interludes.json 第五层白名单开战前冻结（30%、每房至多一次）；
## 图内有占位指挥官K不算Boss房；Boss、事件伏击与事件挑战照第四层口径排除。
func _install_interlude(battle: Chapter4Battle, tier: String) -> void:
	if boss_encounter or bool(get_meta(&"event_ambush_battle", false)) or _is_event_challenge():
		return
	if not BattleInterlude.eligible_tier(tier) or BattleInterlude.candidates_for(FLOOR_INDEX, room_id, tier).is_empty():
		return
	var task: BattleInterludeTask = BattleInterludeTask.new()
	task.setup(self, FLOOR_INDEX, room_id, tier, loot_key)
	add_child(task)
	task.attach_battle(battle)

## 试玩出口（测试性质）：第五层独立选路只给本条路线未走过的图，走完回开始界面；见 chapter5_preview_route.gd。
func _preview_exit_choices() -> Array[Dictionary]:
	return load("res://scene/chapter5/chapter5_preview_route.gd").call("choices", room_id) as Array[Dictionary]
