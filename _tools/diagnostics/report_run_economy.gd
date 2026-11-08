## ===== 整局资源获取报表：新档到全收集、危机0—5级沿真实路线统计搜刮收入 =====
## 运行：godot --headless --path . --script res://_tools/diagnostics/report_run_economy.gd -- --seeds=30
## 只读观察：隔离永久档案与银行，按真实路线脚本走完五层并领取全部搜刮（效果取首个合法候选）。
## 计入：房间搜刮源石锭／效果池／藏品、危机额外藏品、插曲源石锭（假定成功）、老手开局、C013入店币。
## 消费：每间商店贪心买入买得起的效果与藏品（先贵后便宜），商品买完后余钱够下一次递增刷新价再加一件效果就刷新；恢复类商品与事件花费不计。
## 不计：敌人关内掉落、Boss专属藏品掉落与事件房交易奖励。
## 输出：D:/myproject/_artifacts/economy/run_economy.json 与 run_economy.txt。
extends SceneTree

## ===== 常量 =====
const OUT_DIR: String = "D:/myproject/_artifacts/economy" ## 报表输出目录，项目树外。
const SAVE_DIR: String = "user://economy_report" ## 隔离永久档案目录，不碰玩家档案。
const BANK_PATH: String = "user://economy_report/bank.json" ## 隔离银行文件。
const FULL_BANK: int = 500 ## 全收集档的存钱罐累计，达到最高商店档位。
const VETERAN_INGOTS: int = 8 ## 老手开局补给按固定选项（惊喜I与源石锭）入账。
const MONEY_COLLECTIBLES: Array[String] = ["C004", "C013", "C014", "C015", "C018", "C020"] ## 直接增加源石锭收入的藏品。
const FLOOR1_EVENT_CHANCE: float = 0.35 ## 庞贝后安全槽换成整备所的概率（early_floor_rooms.json）。
const COMBAT_TIERS: Array[String] = ["normal", "hard", "extreme", "hidden", "boss"] ## 清场即生成搜刮的房间难度。
const SCENARIOS: Array[Dictionary] = [
	{"name": "新档n0", "full": false, "crisis": 0},
	{"name": "全收集n0", "full": true, "crisis": 0},
	{"name": "全收集n1", "full": true, "crisis": 1},
	{"name": "全收集n2", "full": true, "crisis": 2},
	{"name": "全收集n3", "full": true, "crisis": 3},
	{"name": "全收集n4", "full": true, "crisis": 4},
	{"name": "全收集n5", "full": true, "crisis": 5},
] ## 档案状态与危机等级组合；新档只能选0级。

## ===== 运行状态 =====
var gs: Node = null ## GameState自动加载。
var rewards: Script = null ## 搜刮后端，运行期加载避免提前编译依赖链。
var shop: Script = null ## 商店后端。
var unlocks_script: Script = null ## 永久解锁。
var bank: Script = null ## 存钱罐进度。
var early_script: Script = null ## 前三层路线。
var floor4_script: Script = null ## 第四层路线。
var floor5_script: Script = null ## 第五层路线。
var interlude: Script = null ## 战斗插曲计划。
var crisis: Script = null ## 危机等级。
var catalog: Script = null ## 效果目录。
var seeds: int = 30 ## 每个组合的路线种子数。
var route_rng: RandomNumberGenerator = RandomNumberGenerator.new() ## 选路与第一层随机分支。

## 自动加载就绪后再运行。
func _initialize() -> void:
	_run.call_deferred()

## 解析参数、逐组合模拟并写出报表。
func _run() -> void:
	await process_frame
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			seeds = maxi(1, int(arg.trim_prefix("--seeds=")))
	gs = root.get_node("GameState")
	rewards = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	shop = load("res://scene/chapter4/chapter4_shop.gd") as Script
	unlocks_script = load("res://scene/systems/permanent_unlocks.gd") as Script
	bank = load("res://scene/economy/shop_progress.gd") as Script
	early_script = load("res://scene/world/early_floor_route.gd") as Script
	floor4_script = load("res://scene/chapter4/chapter4_route.gd") as Script
	floor5_script = load("res://scene/chapter5/chapter5_route.gd") as Script
	interlude = load("res://scene/systems/battle_interlude.gd") as Script
	crisis = load("res://scene/systems/crisis_level.gd") as Script
	catalog = load("res://scene/items/effect_catalog.gd") as Script
	var saves: Node = root.get_node("SaveManager")
	saves.set("save_dir", SAVE_DIR)
	saves.set("active_slot", -1)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var report: Array[Dictionary] = []
	for scenario: Dictionary in SCENARIOS:
		for capture: String in ["full", "none"]:
			_prepare_profile(bool(scenario["full"]))
			var runs: Array[Dictionary] = []
			for seed_index: int in range(seeds):
				runs.append(_simulate(scenario, capture, 9001 + seed_index * 7919))
			report.append({"scenario": scenario["name"], "capture": capture, "summary": _summarize(runs)})
			print("ECONOMY %s capture=%s done" % [scenario["name"], capture])
	_write(report)
	gs.call("reset_run")
	quit(0)

## 新档：强制计数且空档案、空银行；全收集：不强制解锁过滤、银行满档。
func _prepare_profile(full: bool) -> void:
	var unlocks: Node = unlocks_script.call("instance") as Node
	unlocks.call("reset_profile")
	unlocks.set("force_tracking", not full)
	bank.call("set_save_path", BANK_PATH)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BANK_PATH))
	bank.call("reload")
	if full:
		bank.call("add", FULL_BANK)

## 每层一份空计数。
func _blank_floor() -> Dictionary:
	return {"ingots_loot": 0, "ingots_interlude": 0, "ingots_other": 0, "effect_pools": 0, "effect_choices": 0, "rarity": {"1": 0, "2": 0, "3": 0, "4": 0}, "collectibles": 0, "combat_rooms": 0, "reward_rooms": 0, "shops": 0, "shop_effect_slots": 0, "events": 0, "spent": 0, "effects_bought": 0, "collectibles_bought": 0, "refreshes": 0}

## 跑一整局：五层按真实路线脚本推进，返回逐层计数。
func _simulate(scenario: Dictionary, capture: String, seed_value: int) -> Dictionary:
	gs.call("reset_run")
	## 本局盐随路线种子固定，报告可复现；同一种子下各存档共用同一份盐。
	(gs.get("chapter4_events") as Dictionary)["interlude:run_salt"] = {"salt": seed_value}
	gs.set("crisis_level", int(scenario["crisis"]))
	gs.set("kingslayer_unlocked", false)
	gs.set("skullshatterer_unlocked", false)
	route_rng.seed = seed_value
	var floors: Dictionary = {}
	for floor_index: int in range(1, 6):
		floors[floor_index] = _blank_floor()
	_floor1(floors[1], bool(scenario["full"]))
	gs.set("kingslayer_unlocked", true)
	var floor2_shop: bool = _early_floor(floors[2], 2, seed_value, false)
	gs.set("skullshatterer_unlocked", true)
	_early_floor(floors[3], 3, seed_value + 17, floor2_shop)
	floors["money_floor4"] = _money_held()
	_route_floor(floors[4], 4, seed_value + 31, capture)
	_route_floor(floors[5], 5, seed_value + 47, capture)
	floors["leftover"] = int(gs.get("originium_ingots"))
	floors["money_end"] = _money_held()
	floors["held_end"] = (gs.get("collectibles") as Dictionary).size()
	return floors

## 当前持有的收入类藏品（1持有／0未持有）。
func _money_held() -> Dictionary:
	var held: Dictionary = {}
	for id: String in MONEY_COLLECTIBLES:
		held[id] = 1 if int((gs.get("collectibles") as Dictionary).get(id, 0)) > 0 else 0
	return held

## 第一层线性路线：（新档）初次补给→虫虫／旋转木马→商店→皇后大道→备战补给→庞贝→安全槽。
func _floor1(tally: Dictionary, veteran: bool) -> void:
	if veteran:
		gs.call("grant_effect", "w_surprise_1")
		tally["ingots_other"] = int(tally["ingots_other"]) + VETERAN_INGOTS
		gs.set("originium_ingots", int(gs.get("originium_ingots")) + VETERAN_INGOTS)
	else:
		_loot_room(tally, 1, "floor1_tutorial_reward", "tutorial", 0, 0, 0)
	_loot_room(tally, 1, "floor1_1" if route_rng.randf() < 0.5 else "floor1_2", "normal", 0, 0, 0)
	_shop_room(tally, "early:1:chapter4_shop_floor1")
	_loot_room(tally, 1, "floor1_3", "normal", 0, 0, 0)
	_loot_room(tally, 1, "pompeii_reward", "reward", 0, 0, 0)
	_loot_room(tally, 1, "floor1_4", "boss", 0, 0, 0)
	if route_rng.randf() < FLOOR1_EVENT_CHANCE:
		tally["events"] = int(tally["events"]) + 1
	else:
		_loot_room(tally, 1, "floor1_reward", "reward", 0, 0, 0)

## 二三层随机路线，返回本层是否实际走过商店。
func _early_floor(tally: Dictionary, floor_index: int, seed_value: int, prior_shop: bool) -> bool:
	var route: Object = early_script.new()
	route.call("start", floor_index, seed_value, true, 6, prior_shop)
	var visits: Dictionary = {}
	while true:
		var room: Dictionary = route.call("current_room")
		var id: String = str(room.get("id", ""))
		visits[id] = int(visits.get(id, 0)) + 1
		var tier: String = str(room.get("tier", "normal"))
		if tier == "shop":
			_shop_room(tally, "early:%d:%s:%d" % [floor_index, id, int(visits[id])])
		elif tier == "event":
			tally["events"] = int(tally["events"]) + 1
		else:
			_loot_room(tally, floor_index, id, tier, 0, 0, 0)
		var options: Array[Dictionary] = route.call("choices")
		if options.is_empty():
			break
		route.call("choose", str(options[route_rng.randi_range(0, options.size() - 1)]["id"]))
	return bool(route.call("has_visited_shop"))

## 第四、五层路线：全占领时记录据点清场，有隐藏房候选时优先进入。
func _route_floor(tally: Dictionary, floor_index: int, seed_value: int, capture: String) -> void:
	var route: Object = floor4_script.new() if floor_index == 4 else floor5_script.new()
	route.call("start", seed_value)
	if floor_index == 5:
		route.call("open_collectible_gates")
	var visits: Dictionary = {}
	while true:
		var room: Dictionary = route.call("current_room")
		var id: String = str(room.get("id", ""))
		visits[id] = int(visits.get(id, 0)) + 1
		var tier: String = str(room.get("tier", "normal"))
		var gates: int = int(room.get("blue_gates", 0))
		var captured: int = gates if capture == "full" else 0
		if tier == "shop":
			_shop_room(tally, "c%d:%s:%d" % [floor_index, id, int(visits[id])])
		elif tier == "event":
			tally["events"] = int(tally["events"]) + 1
		elif tier in COMBAT_TIERS or tier == "reward":
			_loot_room(tally, floor_index, id, tier, captured, gates, int(route.get("depth")))
			if capture == "full" and tier in ["normal", "hard", "extreme"] and gates > 0:
				route.call("record_completion", id, "occupation")
		var options: Array[Dictionary] = route.call("choices")
		if options.is_empty():
			break
		var pick: Dictionary = options[route_rng.randi_range(0, options.size() - 1)]
		for option: Dictionary in options:
			if str(option.get("id", "")) == "hidden":
				pick = option
		route.call("choose", str(pick["id"]))

## 生成并领取一间房的搜刮；战斗房另计插曲源石锭（假定插曲成功）。
func _loot_room(tally: Dictionary, floor_index: int, id: String, tier: String, captured: int, total: int, depth: int) -> void:
	var key: String = "eco:%d:%s:%d" % [floor_index, id, depth]
	if floor_index == 1 and id == "floor1_4":
		key = "early:1:floor1_4" ## 庞贝房按房间键解除第一层稀有度1上限。
	var loot: Dictionary = rewards.call("ensure_loot", key, tier, captured, total, int(rewards.call("room_seed", key)), floor_index, depth)
	if tier in COMBAT_TIERS:
		tally["combat_rooms"] = int(tally["combat_rooms"]) + 1
	else:
		tally["reward_rooms"] = int(tally["reward_rooms"]) + 1
	if floor_index == 1 and tier in COMBAT_TIERS:
		_keep_first_effect(loot)
	if tier in ["normal", "hard", "extreme"]:
		var plan: Dictionary = interlude.call("generate_plan", floor_index, id, tier, key.hash())
		if str(plan.get("type", "none")) != "none":
			var interlude_ingots: int = int(crisis.call("scale_interlude_ingots", int(plan.get("ingots", 0))))
			tally["ingots_interlude"] = int(tally["ingots_interlude"]) + interlude_ingots
			gs.set("originium_ingots", int(gs.get("originium_ingots")) + interlude_ingots)
	_claim_all(tally, key)

## 第一层战斗搜刮只保留第一池效果（与 EarlyFloorFlow 一致）。
func _keep_first_effect(loot: Dictionary) -> void:
	var kept: Array = []
	var seen: bool = false
	for item: Dictionary in loot.get("items", []):
		if str(item["kind"]) == "effect":
			if seen:
				continue
			seen = true
		kept.append(item)
	loot["items"] = kept

## 按清单顺序领取：效果取首个真实候选，源石锭与藏品全部领取。
func _claim_all(tally: Dictionary, key: String) -> void:
	for item: Dictionary in rewards.call("items", key):
		var item_id: String = str(item["id"])
		var kind: String = str(item["kind"])
		if kind == "effect":
			var options: Array[String] = rewards.call("effect_options", key, item_id)
			if options.is_empty():
				continue
			tally["effect_pools"] = int(tally["effect_pools"]) + 1
			tally["effect_choices"] = int(tally["effect_choices"]) + options.size()
			var chosen: String = options[0]
			var picked_real: bool = false
			for option: String in options:
				if option.begins_with("chapter4_fallback_"):
					continue
				var rarity: String = str(int((catalog.call("effect_row", option) as Dictionary).get("rarity", 1)))
				(tally["rarity"] as Dictionary)[rarity] = int((tally["rarity"] as Dictionary).get(rarity, 0)) + 1
				if not picked_real:
					chosen = option
					picked_real = true
			rewards.call("claim_effect", key, item_id, chosen)
		elif kind == "currency":
			tally["ingots_loot"] = int(tally["ingots_loot"]) + int(item.get("amount", 0))
			rewards.call("claim_item", key, item_id)
		elif kind == "collectible":
			tally["collectibles"] = int(tally["collectibles"]) + 1
			rewards.call("claim_item", key, item_id)

## 商店统计入店收入（C013）与效果商品栏，再贪心消费：买完后余钱足够就刷新再买。
func _shop_room(tally: Dictionary, key: String) -> void:
	var before: int = int(gs.get("originium_ingots"))
	shop.call("ensure_shop", key, int(rewards.call("room_seed", key)))
	tally["ingots_other"] = int(tally["ingots_other"]) + int(gs.get("originium_ingots")) - before
	tally["shops"] = int(tally["shops"]) + 1
	for good: Dictionary in shop.call("goods", key):
		if str(good.get("kind", "")) == "effect":
			tally["shop_effect_slots"] = int(tally["shop_effect_slots"]) + 1
	_buy_all(tally, key)
	## 刷新价格跨店累计递增：刷完仍留得下一件三选一效果的钱才刷。
	while int(gs.get("originium_ingots")) >= int(shop.call("refresh_price", key)) + 10:
		var wallet: int = int(gs.get("originium_ingots"))
		if not bool(shop.call("refresh", key)):
			break
		tally["spent"] = int(tally["spent"]) + wallet - int(gs.get("originium_ingots"))
		tally["refreshes"] = int(tally["refreshes"]) + 1
		_buy_all(tally, key)

## 按价格从高到低买入买得起的效果（取首个真实候选）与藏品；恢复类需要实际角色，跳过。
func _buy_all(tally: Dictionary, key: String) -> void:
	var goods: Array[Dictionary] = shop.call("goods", key)
	goods.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["price"]) > int(b["price"]))
	for good: Dictionary in goods:
		var wallet: int = int(gs.get("originium_ingots"))
		if bool(good.get("sold", false)) or wallet < int(good["price"]):
			continue
		var good_id: String = str(good["id"])
		var bought: bool = false
		if str(good["kind"]) == "effect":
			var options: Array[String] = shop.call("effect_options", key, good_id)
			var chosen: String = ""
			for option: String in options:
				if not option.begins_with("chapter4_fallback_"):
					chosen = option
					break
			if not chosen.is_empty():
				bought = bool(shop.call("claim_effect", key, good_id, chosen))
			if bought:
				tally["effects_bought"] = int(tally["effects_bought"]) + 1
		elif str(good["kind"]) == "collectible":
			bought = bool(shop.call("buy", key, good_id))
			if bought:
				tally["collectibles_bought"] = int(tally["collectibles_bought"]) + 1
		if bought:
			tally["spent"] = int(tally["spent"]) + wallet - int(gs.get("originium_ingots"))

## 汇总多局：逐层与全局平均，以及全局源石锭最小／最大值。
func _summarize(runs: Array[Dictionary]) -> Dictionary:
	var floors: Dictionary = {}
	var totals: Array[int] = []
	var keys: Array[String] = ["ingots_loot", "ingots_interlude", "ingots_other", "effect_pools", "effect_choices", "collectibles", "combat_rooms", "reward_rooms", "shops", "shop_effect_slots", "events", "spent", "effects_bought", "collectibles_bought", "refreshes"]
	var leftover: float = 0.0
	var held_end: float = 0.0
	var money_floor4: Dictionary = {}
	var money_end: Dictionary = {}
	for id: String in MONEY_COLLECTIBLES:
		money_floor4[id] = 0.0
		money_end[id] = 0.0
	for floor_index: int in range(0, 6):
		var row: Dictionary = {"rarity": {"1": 0.0, "2": 0.0, "3": 0.0, "4": 0.0}}
		for key: String in keys:
			row[key] = 0.0
		floors[floor_index] = row
	for run: Dictionary in runs:
		var run_total: int = 0
		for floor_index: int in range(1, 6):
			var tally: Dictionary = run[floor_index]
			run_total += int(tally["ingots_loot"]) + int(tally["ingots_interlude"]) + int(tally["ingots_other"])
			for target: int in [floor_index, 0]:
				var row: Dictionary = floors[target]
				for key: String in keys:
					row[key] = float(row[key]) + float(tally[key]) / float(runs.size())
				for rarity: String in ["1", "2", "3", "4"]:
					(row["rarity"] as Dictionary)[rarity] = float((row["rarity"] as Dictionary)[rarity]) + float((tally["rarity"] as Dictionary)[rarity]) / float(runs.size())
		totals.append(run_total)
		leftover += float(run["leftover"]) / float(runs.size())
		held_end += float(run["held_end"]) / float(runs.size())
		for id: String in MONEY_COLLECTIBLES:
			money_floor4[id] = float(money_floor4[id]) + float((run["money_floor4"] as Dictionary)[id]) / float(runs.size())
			money_end[id] = float(money_end[id]) + float((run["money_end"] as Dictionary)[id]) / float(runs.size())
	totals.sort()
	return {"floors": floors, "ingots_min": totals[0], "ingots_max": totals[totals.size() - 1], "leftover": leftover, "held_end": held_end, "money_floor4": money_floor4, "money_end": money_end}

## 写出JSON原始数据与可读文本表。
func _write(report: Array[Dictionary]) -> void:
	var json_file: FileAccess = FileAccess.open(OUT_DIR + "/run_economy.json", FileAccess.WRITE)
	json_file.store_string(JSON.stringify(report, "  "))
	json_file.close()
	var lines: Array[String] = ["整局资源获取（每组%d个路线种子平均；插曲按成功计，不含关内掉落、Boss专属掉落与事件奖励）" % seeds, ""]
	lines.append("组合 | 占领 | 源石锭合计(最小-最大) | 搜刮锭 | 插曲锭 | 其他锭 | 效果池 | 候选数 | 稀有度1/2/3/4占比 | 藏品 | 商店 | 商店效果栏")
	for entry: Dictionary in report:
		lines.append(_line(str(entry["scenario"]), str(entry["capture"]), entry["summary"], 0))
	lines.append("")
	lines.append("商店消费（贪心买效果与藏品）")
	lines.append("组合 | 占领 | 收入合计 | 商店花费 | 买效果 | 买藏品 | 刷新 | 通关剩余")
	for entry: Dictionary in report:
		var all_row: Dictionary = (entry["summary"]["floors"] as Dictionary)[0]
		var income: float = float(all_row["ingots_loot"]) + float(all_row["ingots_interlude"]) + float(all_row["ingots_other"])
		lines.append("%s | %s | %.1f | %.1f | %.1f | %.1f | %.1f | %.1f" % [str(entry["scenario"]), str(entry["capture"]), income, float(all_row["spent"]), float(all_row["effects_bought"]), float(all_row["collectibles_bought"]), float(all_row["refreshes"]), float(entry["summary"]["leftover"])])
	lines.append("")
	lines.append("收入类藏品持有率（第四层开始时 → 通关）与通关藏品总数")
	lines.append("组合 | 占领 | " + " | ".join(MONEY_COLLECTIBLES) + " | 藏品总数")
	for entry: Dictionary in report:
		var cells: Array[String] = []
		for id: String in MONEY_COLLECTIBLES:
			cells.append("%.0f%%→%.0f%%" % [100.0 * float((entry["summary"]["money_floor4"] as Dictionary)[id]), 100.0 * float((entry["summary"]["money_end"] as Dictionary)[id])])
		lines.append("%s | %s | %s | %.1f" % [str(entry["scenario"]), str(entry["capture"]), " | ".join(cells), float(entry["summary"]["held_end"])])
	lines.append("")
	lines.append("逐层明细（全占领）")
	for entry: Dictionary in report:
		if str(entry["capture"]) != "full":
			continue
		for floor_index: int in range(1, 6):
			lines.append(_line(str(entry["scenario"]), "第%d层" % floor_index, entry["summary"], floor_index))
	var text_file: FileAccess = FileAccess.open(OUT_DIR + "/run_economy.txt", FileAccess.WRITE)
	text_file.store_string("\n".join(lines) + "\n")
	text_file.close()
	print("\n".join(lines))

## 一行表格：第0层代表全局。
func _line(name: String, label: String, summary: Dictionary, floor_index: int) -> String:
	var row: Dictionary = (summary["floors"] as Dictionary)[floor_index]
	var ingots: float = float(row["ingots_loot"]) + float(row["ingots_interlude"]) + float(row["ingots_other"])
	var rarity: Dictionary = row["rarity"]
	var offered: float = maxf(0.001, float(rarity["1"]) + float(rarity["2"]) + float(rarity["3"]) + float(rarity["4"]))
	var spread: String = "%.0f/%.0f/%.0f/%.1f%%" % [100.0 * float(rarity["1"]) / offered, 100.0 * float(rarity["2"]) / offered, 100.0 * float(rarity["3"]) / offered, 100.0 * float(rarity["4"]) / offered]
	var range_text: String = "(%d-%d)" % [int(summary["ingots_min"]), int(summary["ingots_max"])] if floor_index == 0 else ""
	return "%s | %s | %.1f%s | %.1f | %.1f | %.1f | %.1f | %.1f | %s | %.1f | %.1f | %.1f" % [name, label, ingots, range_text, float(row["ingots_loot"]), float(row["ingots_interlude"]), float(row["ingots_other"]), float(row["effect_pools"]), float(row["effect_choices"]), spread, float(row["collectibles"]), float(row["shops"]), float(row["shop_effect_slots"])]
