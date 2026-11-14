## ===== 本局模式：剧情模式（危机0）与战斗模式（危机1起） =====
## 本局模式存于 GameState.run_mode，正式开局按危机等级设定；局内跳关沿用本局模式。
## 章节只适用剧情模式，层级只适用战斗模式：内容按所在章节识别，奖励、效果池与商店等规则按“规则层”取值。
## 敌人与子弹脚本会在无 autoload 的上下文编译，这里只动态取 GameState，不静态引用单例。
extends RefCounted
class_name RunMode

const STORY: String = "story" ## 剧情模式：现行章节流程，完整剧情与操作引导。
const BATTLE: String = "battle" ## 战斗模式：三人组出发，不播操作引导。
## 战斗模式各层所用的内容章节：第一层沿用第1章，第二层为第3章，第三层另做（沿用第2章瓦片与关卡名），四五层不变。
const LAYER_CHAPTERS: Dictionary = {1: 1, 2: 3, 3: 2, 4: 4, 5: 5}
const MAX_LAYER: int = 5 ## 战斗模式层数。
const AFTER_FLOOR1: String = "res://scene/chapter3/chapter3_reward0.tscn" ## 战斗模式第一层安全房之后接第二层（第3章）章首。
const OPENING_ROOM: String = "res://scene/floor1/floor1_tutorial_reward.tscn" ## 战斗模式不进初始教学房，直接从初次补给开局。
const LAYER3_START: String = "res://scene/battle/layer3/layer3_start.tscn" ## 战斗模式第二层Boss之后进入第三层初始房。
const BATTLE_ROOT: String = "res://scene/battle/" ## 战斗模式独立场景目录，镜像 res://scene/ 下的相对路径与文件名。
## 战斗模式第一层商店之后的平行大道：皇后大道与东南巢穴（东南巢穴只有战斗版）。
const FLOOR1_AVENUES: Array[String] = ["res://scene/floor1/floor1_3.tscn", "res://scene/floor1/floor1_5.tscn"]
## 战斗模式第一层在备战补给后抽庞贝或狂躁猎犬，两个房间共用关底身份。
const LAYER1_BOSS_ROOM: String = "res://scene/floor1/floor1_4.tscn"
const LAYER1_HOUND_ROOM: String = "res://scene/battle/floor1/floor1_rabid_hound.tscn"
const LAYER1_BOSS_KEY: String = "route:layer1_boss"
const LAYER1_BOSSES: Array[String] = ["pompeii", "rabid_hound_promax"]

## 战斗模式第二层Boss房：百夫长（2-8 魔剑所指）、萨卡兹哨兵（2-8 不灭旗帜）与“冠军”穿刺手（2-8 马拉松大赛）按局抽一位，重试不重抽。
## 魔剑所指与不灭旗帜共用2-8地图，马拉松大赛另有方形地图。
const LAYER2_BOSS_ROOM: String = "res://scene/chapter3/chapter3_heart.tscn" ## 第二层Boss房的身份路径（路线注册表与出口都指向它）。
const LAYER2_SENTINEL_ROOM: String = "res://scene/battle/chapter3/chapter3_sentinel.tscn" ## 不灭旗帜：战斗模式独有，身份还原为Boss房。
const LAYER2_PIERCER_ROOM: String = "res://scene/battle/chapter3/chapter3_piercer.tscn" ## 马拉松大赛：战斗模式独有，身份还原为Boss房。
const LAYER2_BOSSES: Array[String] = ["centurion", "sentinel", "piercer"] ## 第二层Boss池。
const LAYER2_BOSS_KEY: String = "route:layer2_boss" ## 抽签结果记在本局事件账本。

## 危机等级对应的模式：0级为剧情模式，其余为战斗模式。
static func for_crisis(level: int) -> String:
	return STORY if level <= 0 else BATTLE

## 本局模式；没有 GameState 或字段缺失时按剧情模式处理。
static func current() -> String:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var state: Node = tree.root.get_node_or_null("GameState") if tree != null else null
	if state == null or state.get("run_mode") == null:
		return STORY
	return BATTLE if str(state.get("run_mode")) == BATTLE else STORY

## 本局是否为战斗模式。
static func is_battle() -> bool:
	return current() == BATTLE

## 本局是否为剧情模式。
static func is_story() -> bool:
	return current() == STORY

## 战斗模式下某个内容章节所在的层；未登记的章节（含0）原样返回。
static func layer_of_chapter(chapter: int) -> int:
	for layer: Variant in LAYER_CHAPTERS.keys():
		if int(LAYER_CHAPTERS[layer]) == chapter:
			return int(layer)
	return chapter

## 规则层：剧情模式为内容章节本身，战斗模式换算为所在层。
static func rule_floor(chapter: int) -> int:
	return chapter if is_story() else layer_of_chapter(chapter)

## 战斗模式中第一个内容章节不低于 chapter 的层；用于把“第N章起”的门槛迁到层级。
static func first_layer_reaching(chapter: int) -> int:
	if chapter <= 0:
		return 0
	for layer: int in range(1, MAX_LAYER + 1):
		if int(LAYER_CHAPTERS.get(layer, 0)) >= chapter:
			return layer
	return MAX_LAYER + 1

## 一行配置的出现门槛（与规则层比较）：剧情模式取 min_chapter；战斗模式优先 min_layer，缺省由 min_chapter 换算。
static func min_floor_of(row: Dictionary) -> int:
	if is_story():
		return int(row.get("min_chapter", 0))
	if row.has("min_layer"):
		return int(row.get("min_layer", 0))
	return first_layer_reaching(int(row.get("min_chapter", 0)))

## 正式开局的第一间房：剧情模式为初始教学房，战斗模式直接进初次补给。
static func first_room(mode: String, story_room: String) -> String:
	return OPENING_ROOM if mode == BATTLE else story_room

## 换房目的地：战斗模式下 scene/battle/ 有同路径副本时改用副本，否则沿用原场景（如第四、五层）。
## 开发菜单点名Boss时跳过抽签，只映射到对应战斗副本。
static func scene_for(path: String, use_run_boss: bool = true) -> String:
	if not is_battle() or not path.begins_with("res://scene/") or path.begins_with(BATTLE_ROOT):
		return path
	if use_run_boss and path == LAYER1_BOSS_ROOM and _run_boss(LAYER1_BOSS_KEY, LAYER1_BOSSES) == "rabid_hound_promax":
		return LAYER1_HOUND_ROOM
	if use_run_boss and path == LAYER2_BOSS_ROOM:
		match layer2_boss():
			"sentinel":
				return LAYER2_SENTINEL_ROOM
			"piercer":
				return LAYER2_PIERCER_ROOM
	var variant: String = BATTLE_ROOT + path.trim_prefix("res://scene/")
	return variant if ResourceLoader.exists(variant) else path

## 场景身份路径：战斗副本还原为对应的原场景路径，供路线注册表、难度与出口判断比对。
static func canonical(path: String) -> String:
	if path == LAYER1_HOUND_ROOM:
		return LAYER1_BOSS_ROOM
	if path == LAYER2_SENTINEL_ROOM or path == LAYER2_PIERCER_ROOM:
		return LAYER2_BOSS_ROOM
	return "res://scene/" + path.trim_prefix(BATTLE_ROOT) if path.begins_with(BATTLE_ROOT) else path

## 战斗模式第二层本局Boss：首次需要时随机抽取并记入本局事件账本，同局重试沿用；没有 GameState 时取百夫长。
static func layer2_boss() -> String:
	return _run_boss(LAYER2_BOSS_KEY, LAYER2_BOSSES)

## 抽签结果存进本局账本，旧档缺少该键时在第一次进入关底前抽签。
static func _run_boss(key: String, choices: Array[String]) -> String:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var state: Node = tree.root.get_node_or_null("GameState") if tree != null else null
	if state == null or not (state.get("chapter4_events") is Dictionary):
		return choices[0]
	var events: Dictionary = state.get("chapter4_events") as Dictionary
	if not events.has(key):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.randomize()
		events[key] = {"boss": choices[rng.randi_range(0, choices.size() - 1)]}
	var record: Variant = events[key]
	var boss: String = str(record.get("boss", "")) if record is Dictionary else ""
	return boss if boss in choices else choices[0]
