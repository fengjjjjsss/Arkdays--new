## ===== 米莎本局状态：骨肉等级、被夺账目与是否在场 =====
## 等级复用效果表的 misha_bone 系列（存于 role_effect_levels，随检查点与中断局保存、新局清空）；
## 被夺与夺取插曲是否已用过记在事件账本 run:misha（重试保留、新局清空）。
extends RefCounted
class_name MishaState

const ROLE: String = "misha" ## 效果表角色键。
const SERIES: String = "misha_bone" ## 骨肉系列：I救援、II拾取、III榴弹。
const LEDGER: String = "run:misha" ## chapter4_events 中的本局账目键。
const LEVEL_RESCUE: int = 1 ## 解锁救援的等级。
const LEVEL_PICKUP: int = 2 ## 解锁拾取的等级。
const LEVEL_GRENADE: int = 3 ## 解锁榴弹的等级。

## 本局账目（可写引用）：taken 已被夺走、seize_used 夺取插曲已排入某房。
static func ledger() -> Dictionary:
	if not GameState.chapter4_events.has(LEDGER):
		GameState.chapter4_events[LEDGER] = {"taken": false, "seize_used": false}
	return GameState.chapter4_events[LEDGER] as Dictionary

## 当前骨肉等级，0为只会跟随。
static func level() -> int:
	return GameState.owned_effect_level(ROLE, SERIES)

## 本局是否已被夺走。
static func taken() -> bool:
	return bool(ledger().get("taken", false))

## 夺取成功：米莎本局不再回归，下一张地图改为博士关底。
static func mark_taken() -> void:
	ledger()["taken"] = true

## 是否身处第五层正式路线；F6／F1直达的试玩房不算。
static func on_formal_floor5() -> bool:
	if CollectibleCatalog.current_chapter() != 5:
		return false
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	return tree != null and tree.current_scene != null and tree.current_scene.get("standalone_preview") != true

## 米莎此刻是否随队。
static func present() -> bool:
	return on_formal_floor5() and not taken()

## 下一级骨肉的效果ID；已满级返回空。
static func next_effect_id() -> String:
	var next: int = EffectCatalog.next_level(SERIES, level())
	return EffectCatalog.effect_id(ROLE, SERIES, next) if next > 0 else ""

## 是否为骨肉系列的效果ID。
static func is_effect(effect_id: String) -> bool:
	return effect_id.begins_with(SERIES + "_")

## 把骨肉额外加入一次效果选择：不占原候选名额，满级或米莎不在场时不加入。
static func append_offer(options: Array[String]) -> void:
	if options.is_empty() or not present():
		return
	var offer: String = next_effect_id()
	if not offer.is_empty() and not options.has(offer):
		options.append(offer)

## 成长一级；已满级返回false。
static func grow() -> bool:
	var offer: String = next_effect_id()
	return not offer.is_empty() and GameState.grant_effect(offer)
