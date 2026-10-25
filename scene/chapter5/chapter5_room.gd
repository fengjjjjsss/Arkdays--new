## ===== 第五层房间：复用第四层房间流程，独立注册表、十二房正式路线与试玩出口 =====
## 正式路线（chapter5_route.gd）：初始房→十间选路房→Boss，状态存 GameState.floor5_route_state；
## 战斗、商店、奖励、事件与Boss房都用本脚本。F6/F1 直达的战斗图仍走独立试玩选路（chapter5_preview_route.gd）。
## Boss房目前只有地图：占位说明确认后播放未完待续并以胜利结算本局。
extends Chapter4Room
class_name Chapter5Room

const REGISTRY: String = "res://resources/config/chapter5_rooms.json"

@export var enemy_hp_bonus: int = 4 ## 第五层敌方出生时在全部生命倍率之后固定加值。
@export var enemy_defense_bonus: float = 0.5 ## 第五层敌方物防环境加值。
@export var enemy_magic_resistance_bonus: float = 0.5 ## 第五层敌方法抗环境加值。

var ground_blend_cells: int = 0 ## 本房实际铺下的材质过渡格数。
var wall_edge_count: int = 0 ## 本房墙体外露描边条数（轮廓层）。
var _tour_hint: Label = null ## Boss占位巡览时的底部提示。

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

## 第五层正式路线：十二房选路，状态独立于第四层。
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

## Boss场地说明：地图已完成，Boss与配兵后续设计。
func _placeholder_detail(tier: String) -> String:
	if tier != "boss":
		return super._placeholder_detail(tier)
	return "Boss场地已完成：西侧大红门与东侧大蓝门两片开阔广场、两扇小红门与六组小蓝门、三片交错巷战区、源石晶簇带与战壕堡垒区。Boss和配兵后续设计。"

## 第五层Boss占位以结束本次行动收尾。
func _placeholder_finish_label(tier: String) -> String:
	return "结束本次行动" if tier == "boss" else super._placeholder_finish_label(tier)

## 第五层Boss占位：确认后播放未完待续并以胜利结算本局；其余占位沿用第四层流程。
func _acknowledge_placeholder(tier: String) -> void:
	if tier != "boss":
		super._acknowledge_placeholder(tier)
		return
	if _placeholder_panel != null:
		_placeholder_panel.hide()
	if _tour_hint != null:
		_tour_hint.hide()
	if has_node("Chapter4Finale"):
		return
	var ending: Node = (load("res://scene/chapter4/chapter4_finale.gd") as Script).new() as Node
	ending.name = "Chapter4Finale"
	add_child(ending)
	ending.call("show_to_be_continued")

## 巡览Boss场地：隐藏说明并在画面底部提示按 Enter 重新打开。
func _preview_boss_layout() -> void:
	super._preview_boss_layout()
	if _tour_hint == null:
		_tour_hint = Label.new()
		_tour_hint.name = "BossTourHint"
		_tour_hint.text = "巡览Boss场地 · 按 Enter 重新打开说明"
		_tour_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		_tour_hint.offset_top = -64
		_tour_hint.offset_bottom = -24
		_tour_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_tour_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tour_hint.add_theme_font_override("font", preload("res://resources/font/IPix.ttf"))
		_tour_hint.add_theme_font_size_override("font_size", 16)
		_tour_hint.add_theme_color_override("font_outline_color", Color.BLACK)
		_tour_hint.add_theme_constant_override("outline_size", 5)
		get_node("UI").add_child(_tour_hint)
	_tour_hint.show()

## 巡览中按 Enter 重新打开Boss说明；商店交互沿用第四层。
func _input(event: InputEvent) -> void:
	super._input(event)
	if _tour_hint == null or not _tour_hint.visible or _placeholder_panel == null or _placeholder_panel.visible:
		return
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		_tour_hint.hide()
		_placeholder_panel.show()
		get_viewport().set_input_as_handled()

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
