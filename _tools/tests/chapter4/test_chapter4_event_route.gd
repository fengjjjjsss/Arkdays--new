## ===== 第四章事件路线：概率、原位替换、旧快照与重试账本 =====
extends "res://_tools/tests/support/test_harness.gd"

const ROUTE: Script = preload("res://scene/chapter4/chapter4_route.gd")

## autoload初始化后再检查跨重试状态。
func _initialize() -> void:
	_run.call_deferred()

## 集中记录错误并继续其余独立种子。
## JSON往返必须恢复同一当前房、消费记录与后续候选。
func snapshot(route: RefCounted) -> void:
	var captured: Dictionary = route.call("capture")
	var restored: RefCounted = ROUTE.new() as RefCounted
	var data: Dictionary = JSON.parse_string(JSON.stringify(captured))
	check(bool(restored.call("restore", data)), "serialized event history restores")
	check(restored.call("capture") == captured, "event snapshot exact")
	check(restored.call("choices") == route.call("choices"), "event choices never reroll")

## 正式随机路线不保证事件；事件不占尾段、不覆盖商店、每房唯一。
func routes() -> void:
	var event_runs: int = 0
	var no_event_runs: int = 0
	var reward_runs: int = 0
	var replaced_runs: int = 0
	var kinds: Dictionary = {}
	for seed_value: int in range(512):
		for strategy: int in range(2):
			var route: RefCounted = ROUTE.new() as RefCounted
			route.call("start", seed_value)
			var event_count: int = 0
			var early_rewards: int = 0
			var shop_count: int = 0
			var replacement_id: String = ""
			var seen: Dictionary = {}
			for depth: int in range(9):
				var room: Dictionary = route.call("current_room")
				var id: String = str(room["id"])
				var tier: String = str(room["tier"])
				check(int(route.get("depth")) == depth and route.get("visited").size() == depth + 1, "route depth stays nine rooms")
				check(not seen.has(id) or tier == "shop", "room is unique")
				seen[id] = true
				if tier == "event":
					event_count += 1
					kinds[id] = true
					check(depth >= 1 and depth <= 5, "event only in early-middle section")
					check(RoomPresentation.area_label(tier) == "未知的区域", "event exit conceals event name")
					if strategy == 1 and id == "event_dispute":
						var before_depth: int = int(route.get("depth"))
						var previous_options: Array = route.call("choices")
						var replacement: Dictionary = route.call("replace_current_event_with_extreme")
						replacement_id = str(replacement.get("id", ""))
						replaced_runs += 1
						check(str(replacement.get("tier", "")) == "extreme", "dispute replaces itself with extreme")
						check(int(route.get("depth")) == before_depth and route.get("visited").size() == depth + 1, "replacement does not advance or insert depth")
						check(route.call("choices") == previous_options, "replacement preserves next room slot")
						check(route.get("consumed_events").has(id) and not route.get("visited").has(id), "replaced event remains recorded outside visited")
						check(route.call("replace_current_event_with_extreme").is_empty(), "replacement cannot repeat")
						var invalid: Dictionary = route.call("capture")
						invalid["consumed_events"] = {}
						var receiver: RefCounted = ROUTE.new() as RefCounted
						check(not bool(receiver.call("restore", invalid)), "replacement requires truthful event history")
						snapshot(route)
				if tier == "reward" and depth < 6:
					early_rewards += 1
				if tier == "shop":
					shop_count += 1
				if depth == 6:
					check(tier in ["extreme", "hidden"], "fixed seventh special slot")
					check(id != replacement_id, "normal terminal extreme differs from event replacement")
				elif depth == 7:
					check(tier == "reward", "fixed eighth reward slot")
				elif depth == 8:
					check(tier == "boss", "fixed ninth boss slot")
				snapshot(route)
				var options: Array = route.call("choices")
				if not options.is_empty():
					check(bool(route.call("choose", str(options[strategy % options.size()]["id"]))), "actual next choice accepted")
			check(event_count <= 1 and shop_count in [1, 2], "at most one event and original shop preserved")
			reward_runs += 1 if early_rewards > 0 else 0
			check(early_rewards <= 1 and route.get("visited").size() == 9 and route.call("choices").is_empty(), "nine-room terminal and optional reward limit")
			event_runs += 1 if event_count > 0 else 0
			no_event_runs += 1 if event_count == 0 else 0
	print("CH4_ROUTE_DISTRIBUTION runs=1024 events=%d extra_rewards=%d" % [event_runs, reward_runs])
	check(event_runs > 0 and no_event_runs > 0, "events possible but not guaranteed")
	_test_distribution()
	check(kinds.size() == 5 and replaced_runs > 0, "all events and dispute replacement reached")

## 独立扩大种子样本验证配置概率，避免512种子的抽样波动误报。
func _test_distribution() -> void:
	var rewards: int = 0
	var events: int = 0
	for seed_value: int in range(10000):
		var route: Chapter4Route = Chapter4Route.new()
		route.start(seed_value)
		var schedule: Array = route.get("_schedule")
		rewards += 1 if schedule.count("reward") == 2 else 0
		events += 1 if schedule.has("event") else 0
	print("CH4_ROUTE_PROBABILITY seeds=10000 rewards=%d events=%d" % [rewards, events])
	check(rewards >= 3700 and rewards <= 4300, "extra rewards near forty percent across 10000 seeds")
	check(events >= 5700 and events <= 6300, "events near sixty percent across 10000 seeds")

## 旧版快照保持各自房数与排程，每个中途快照都能完整重放。
func legacy() -> void:
	for version: int in [1, 2, 3, 4, 5]:
		for seed_value: int in range(32):
			var route: RefCounted = ROUTE.new() as RefCounted
			route.call("start", seed_value, version == 1, version >= 3, version)
			var expected_count: int = 9 if version == 5 else 10
			for depth: int in range(expected_count):
				if version < 3:
					check(str(route.call("current_room").get("tier")) != "event", "v1/v2 route never adds events")
				if depth >= expected_count - 3:
					check(str(route.call("current_room").get("tier")) in [["extreme", "hidden"], ["reward"], ["boss"]][depth - (expected_count - 3)], "legacy fixed tail stays at original depths")
				var saved: Dictionary = route.call("capture")
				saved.erase("consumed_events")
				var restored: RefCounted = ROUTE.new() as RefCounted
				check(bool(restored.call("restore", saved)), "legacy snapshot without event field accepted")
				check(restored.call("choices") == route.call("choices"), "legacy candidates preserved")
				check(int(restored.call("capture")["version"]) == version, "old snapshot keeps original schedule version")
				var options: Array = route.call("choices")
				if not options.is_empty():
					route.call("choose", str(options[0]["id"]))
					check(bool(restored.call("choose", str(options[0]["id"]))) and restored.call("capture") == route.call("capture"), "restored old route advances identically")
			check(route.get("visited").size() == expected_count and route.call("choices").is_empty(), "old route completes its original room count")

## 不合法消费记录被原子拒绝，返回快照不与内部记录共享引用。
func invalid_history() -> void:
	var route: RefCounted = ROUTE.new() as RefCounted
	route.call("start", 0)
	var baseline: Dictionary = route.call("capture")
	for bad_record: Variant in [[], {"event_dispute": {"depth": 0, "replacement_id": "extreme_1"}}, {"event_unknown": {"depth": 1, "replacement_id": "extreme_1"}}, {"event_dispute": {"depth": 1.5, "replacement_id": "extreme_1"}}]:
		var malformed: Dictionary = baseline.duplicate(true)
		malformed["consumed_events"] = bad_record
		check(not bool(route.call("restore", malformed)) and route.call("capture") == baseline, "bad event history atomically rejected")

## 已花币、已得物品与事件账本不因战斗重试或开发跳房回滚。
func ledger() -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("originium_ingots", 20)
	state.call("capture_room_checkpoint", 5.0, 0.5)
	state.set("originium_ingots", 10)
	state.get("chapter4_events")["seed:event_lottery"] = {"spent": 10, "claimed": true}
	state.get("collectibles")["C033"] = 1
	state.call("restore_room_checkpoint")
	check(int(state.get("originium_ingots")) == 10 and int(state.get("collectibles").get("C033", 0)) == 1, "event currency and reward persist through retry")
	check(bool(state.get("chapter4_events")["seed:event_lottery"]["claimed"]), "event ledger persists through retry")
	state.call("jump_to_level", 29)
	check(state.get("chapter4_events").has("seed:event_lottery"), "developer jump preserves ledger")
	state.call("reset_run")
	check(state.get("chapter4_events").is_empty(), "new run clears ledger")

## 完成纯路线和状态专项，不触碰场景内交互。
func _run() -> void:
	routes()
	legacy()
	invalid_history()
	ledger()
	print("CHAPTER4_EVENT_ROUTE: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)