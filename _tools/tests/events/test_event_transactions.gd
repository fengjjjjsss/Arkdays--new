## ===== 事件藏品交易：真实状态、来源隔离、冻结、稀有保证与许愿 =====
extends "res://_tools/tests/support/test_harness.gd"

var gs: Node = null ## 延迟读取真实autoload。
var backend: Script = null ## 避免新增全局class缓存干扰独立探针。
var rewards: Script = null ## 事件新物进入的搜刮清单。

## 真实容量变化通过同一玩家组钩子调用，替身不模拟交易逻辑。
class CapacityActor extends Node:
	var shield_cells: float = 5.0 ## 交换护盾容量藏品前的旧护盾。
	var calls: int = 0 ## 记录实际容量同步次数。
	## 使用真实GameState角色上限截断护盾。
	func clamp_shield_to_capacity() -> void:
		calls += 1
		var state_node: Node = get_tree().root.get_node("GameState")
		shield_cells = minf(shield_cells, float(state_node.call("get_max_shield_cells", "w")))

## 等待autoload完成初始化。
func _initialize() -> void:
	_run.call_deferred()

## 失败不终止其他独立验证。
## 事件获得的藏品先排进搜刮，列出该房尚未领取的藏品编号。
func queued_ids(key: String) -> Array[String]:
	var result: Array[String] = []
	for item: Dictionary in rewards.items(key):
		if str(item["kind"]) == "collectible" and not bool(item["claimed"]):
			result.append(str(item["collectible_id"]))
	return result

## 返回配置稀有度分组以验证每一个真实交换选项。
func group_of(id: String) -> String:
	var groups: Dictionary = backend.call("config")["exchange"]["rarity_groups"]
	for group: String in groups:
		if (groups[group] as Array).has(str(CollectibleCatalog.row(id)["rarity"])):
			return group
	return ""

## 通用新品来源与章节不可因事件奖励绕过。
func legal_new(id: String, chapter: int) -> bool:
	var row: Dictionary = CollectibleCatalog.row(id)
	return not row.is_empty() and bool(row.get("enabled", false)) and str(row.get("acquisition_pool", "general")) == "general" and int(row.get("min_chapter", 0)) <= chapter and not bool(row.get("fallback_only", false))

## 稀有旧物来自Boss或商店仍能送出，但每件新品必须是本层未拥有通用品。
func exchange_cases() -> void:
	gs.reset_run()
	gs.collectibles = {"C001": 1, "C034": 1, "C038": 1}
	gs.capture_room_checkpoint(3.0, 0.0)
	var first: Array = backend.call("offers", "exchange:rare", 3)
	check(first.size() == 3, "three genuine offers when candidates exist")
	check(first.any(func(pair: Dictionary) -> bool: return str(pair["give_id"]) in ["C034", "C038"]), "held rare Boss/shop relic guarantees a rare exchange")
	var seen: Array[String] = []
	for pair: Dictionary in first:
		var target: String = str(pair["receive_id"])
		check(gs.collectibles.has(str(pair["give_id"])) and not gs.collectibles.has(target), "offers give held and receive unowned items")
		check(legal_new(target, 3) and group_of(str(pair["give_id"])) == group_of(target), "same rarity group and no Boss/shop/future source leakage")
		check(not seen.has(target) and pair.size() == 2, "distinct new choices and uniform UI data")
		seen.append(target)
	var edited: Array = backend.call("offers", "exchange:rare", 3)
	edited[0]["receive_id"] = "C036"
	check(backend.call("offers", "exchange:rare", 3) == first, "UI cannot mutate frozen candidates")
	gs.restore_room_checkpoint()
	check(backend.call("offers", "exchange:rare", 3) == first, "retry keeps exact offers")
	var selected: Dictionary = first[0]
	var old_id: String = str(selected["give_id"])
	var new_id: String = str(selected["receive_id"])
	check(backend.call("exchange", "exchange:rare", 0, 3), "legal exchange commits")
	check(not gs.collectibles.has(old_id) and not gs.collectibles.has(new_id) and queued_ids("exchange:rare") == [new_id], "old item removed and unique new item queued in loot")
	var committed: Dictionary = gs.collectibles.duplicate(true)
	gs.restore_room_checkpoint()
	check(gs.collectibles == committed and gs.room_checkpoint["collectibles"] == committed, "retry cannot return exchanged item or remove prize")
	check(not backend.call("exchange", "exchange:rare", 1, 3) and gs.collectibles == committed, "one room cannot exchange twice")
	gs.reset_run()
	gs.collectibles = {"C001": 1}
	var repeated: Array = backend.call("offers", "exchange:one_old", 4)
	check(repeated.size() == 3 and repeated.all(func(pair: Dictionary) -> bool: return str(pair["give_id"]) == "C001"), "single old item may appear with three different new items")
	gs.collectibles.clear()
	check(not backend.call("exchange", "exchange:one_old", 0, 4) and gs.collectibles.is_empty(), "missing old item rejects atomically")
	gs.collectibles = {"C001": 1, str(repeated[0]["receive_id"]): 1}
	var before: Dictionary = gs.collectibles.duplicate(true)
	check(not backend.call("exchange", "exchange:one_old", 0, 4) and gs.collectibles == before, "newly owned frozen prize rejects without losing old item")
	check(backend.call("offers", "exchange:wrong_chapter", 2).is_empty(), "exchange absent before chapter three")
	gs.reset_run()
	gs.collectibles = {"C008": 1}
	var capacity: CapacityActor = CapacityActor.new()
	root.add_child(capacity)
	capacity.add_to_group("player")
	check(backend.call("exchange", "exchange:capacity", 0, 3), "capacity item can be exchanged")
	check(capacity.calls == 1 and capacity.shield_cells == float(gs.get_max_shield_cells("w")), "atomic exchange synchronizes real capacity hook")
	capacity.free()

## 池过窄只呈现真实选项；未来章节遗物和专属池不能成为补位假奖励。
func exhausted_cases() -> void:
	gs.reset_run()
	for row: Dictionary in CollectibleCatalog.reward_rows("general", 4):
		gs.collectibles[str(row["collectible_id"])] = 1
	check(backend.call("offers", "exchange:empty", 4).is_empty(), "fully owned general pool produces zero exchange choices")
	check(backend.call("freeze_collectible", "duel:empty", 4, true) == "", "exhausted rare pool has no fake Boss/shop fallback")
	gs.collectibles.erase("C009")
	var one: Array = backend.call("offers", "exchange:short", 3)
	check(one.size() == 1 and str(one[0]["receive_id"]) == "C009", "one legal new item yields exactly one real option")
	gs.collectibles.erase("C044")
	gs.collectibles.erase("C045")
	check(backend.call("freeze_collectible", "duel:chapter3", 3, true) == "", "third chapter cannot receive fourth-layer-only relics")
	var future: String = str(backend.call("freeze_collectible", "duel:chapter4", 4, true))
	check(future in ["C044", "C045"], "chapter four can receive the new rare relics")
	check(backend.call("claim_collectible", "duel:chapter4", 4), "frozen high-tier reward claim succeeds")
	gs.restore_room_checkpoint()
	check(not backend.call("claim_collectible", "duel:chapter4", 4) and queued_ids("duel:chapter4") == [future], "duel prize cannot duplicate on retry")

## 两类别明确且普通；35%结果在生成时冻结，失败结案不授予，成功一次双得。
func wish_cases() -> void:
	gs.reset_run()
	var options: Array = backend.call("wish_options", "wish:classification", 2)
	check(options.size() == 3, "wish offers survival attack and both")
	var rules: Dictionary = backend.call("config")["wish"]
	check(is_equal_approx(float(rules["both_chance"]), 0.35), "both chance configured to thirty-five percent")
	for option: Dictionary in options:
		var kind: String = str(option["kind"])
		check(not option.has("success"), "UI is not given frozen hidden dice outcome")
		for value: Variant in option["collectible_ids"]:
			var id: String = str(value)
			check(legal_new(id, 2) and str(CollectibleCatalog.row(id)["rarity"]) == "普通", "wish candidate ordinary general current-chapter item")
			check((rules["survival_ids"] as Array).has(id) or (rules["attack_ids"] as Array).has(id), "wish item belongs to explicit configured category")
			if kind != "both":
				check((rules[kind + "_ids"] as Array).has(id), "single option matches its exact category")
	gs.capture_room_checkpoint(3.0, 0.0)
	var record_before: Dictionary = gs.chapter4_events["wish:classification"].duplicate(true)
	gs.restore_room_checkpoint()
	check(backend.call("wish_options", "wish:classification", 2) == options and gs.chapter4_events["wish:classification"] == record_before, "wish candidate and outcome frozen across retry")
	check(backend.call("choose_wish", "wish:classification", 0, 2), "single-category wish succeeds")
	check(gs.collectibles.is_empty() and queued_ids("wish:classification") == [str(options[0]["collectible_ids"][0])], "single wish queues exactly promised item")
	check(not backend.call("choose_wish", "wish:classification", 1, 2), "wish room only resolves once")
	check(backend.call("wish_options", "wish:wrong", 3).is_empty(), "wish only appears in second chapter")
	gs.reset_run()
	var successes: int = 0
	var success_key: String = ""
	var failure_key: String = ""
	for index: int in range(200):
		var key: String = "wish:sample:%d" % index
		backend.call("wish_options", key, 2)
		if bool(gs.chapter4_events[key]["wish_both_success"]):
			successes += 1
			success_key = key
		else:
			failure_key = key
	check(successes > 40 and successes < 100, "independent deterministic sample remains consistent with 35 percent")
	check(not success_key.is_empty() and not failure_key.is_empty(), "test fixture includes success and failure outcomes")
	gs.capture_room_checkpoint(3.0, 0.0)
	check(backend.call("choose_wish", failure_key, 2, 2), "failed risky wish still resolves event")
	check(queued_ids(failure_key).is_empty() and bool(gs.chapter4_events[failure_key]["resolved"]) and not bool(gs.chapter4_events[failure_key]["wish_success"]), "35 percent failure grants neither item")
	gs.restore_room_checkpoint()
	check(not backend.call("choose_wish", failure_key, 2, 2) and gs.collectibles.is_empty(), "retry cannot reroll a failed wish")
	check(backend.call("choose_wish", success_key, 2, 2) and queued_ids(success_key).size() == 2 and queued_ids(success_key)[0] != queued_ids(success_key)[1], "successful risky wish queues both distinct items atomically")
	gs.reset_run()
	check(gs.chapter4_events.is_empty() and gs.collectibles.is_empty(), "new run clears candidates outcomes and claimed ownership")

## 本脚本只操作当前进程GameState，不触碰永久银行或其他持久存档。
func _run() -> void:
	gs = root.get_node("GameState")
	backend = load("res://scene/events/event_transactions.gd") as Script
	rewards = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	exchange_cases()
	exhausted_cases()
	wish_cases()
	gs.reset_run()
	print("EVENT_TRANSACTIONS_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 and checks > 0 else 1)
