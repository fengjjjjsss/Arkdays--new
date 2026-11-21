## ===== 商店隔离经济与库存回归：不触碰真实永久进度 =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0

## 测试替身只暴露商店需要的主控治疗与护盾属性。
class ShopActor extends Node2D:
	var role_id: String = "w"
	var current_hp: float = 2.0
	var shield_cells: float = 1.0
	var is_downed: bool = false
	signal hp_changed(value: float)
	signal shield_changed(value: float)
	## 固定测试容量。
	func get_max_health() -> int:
		return 3
	## 安全补给治疗替身。
	func receive_healing(amount: float, _combat: bool = false) -> float:
		var old: float = current_hp
		current_hp = minf(3.0, current_hp + amount)
		return current_hp - old

## Autoload就绪后才加载业务脚本，避免独立--script全局解析误报。
func _initialize() -> void:
	call_deferred("_run")

## 记录单条断言。
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error(label)

## 隔离测试银行、库存缓存、支付和洗效果。
func _run() -> void:
	var shop: Script = load("res://scene/chapter4/chapter4_shop.gd")
	var bank: Script = load("res://scene/economy/shop_progress.gd")
	var catalog: Script = load("res://scene/items/collectible_catalog.gd")
	var state_node: Node = root.get_node("GameState")
	var original_path: String = bank.get_save_path()
	var temporary: String = "D:/myproject/_artifacts/chapter4_shop/bank_test_%d.cfg" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(temporary.get_base_dir())
	bank.set_save_path(temporary)
	bank.reload()
	_check(bank.get_save_path() == temporary, "isolation path readback")
	print("BANK_PATH ",bank.get_save_path())
	state_node.originium_ingots = 10000
	state_node.chapter4_shops.clear()
	state_node.collectibles.clear()
	_check(bank.total() == 0, "isolated bank starts empty")
	## 新档无存钱罐解锁：刷新按10×斐波那契递增，换店继续累计。
	shop.ensure_shop("new_save_refresh", 5)
	var new_save_paid: Array[int] = []
	for step: int in range(5):
		var wallet: int = state_node.originium_ingots
		var price: int = shop.refresh_price("new_save_refresh")
		_check(shop.refresh("new_save_refresh") and state_node.originium_ingots == wallet - price, "new save refresh debit")
		new_save_paid.append(price)
	_check(new_save_paid == [10, 10, 20, 30, 50], "new save fibonacci refresh prices")
	shop.ensure_shop("new_save_other", 6)
	_check(shop.refresh_price("new_save_other") == 80, "refresh price carries across shops")
	state_node.originium_ingots = 10000
	state_node.chapter4_shops.clear()
	_check(not shop.deposit(10001), "insufficient deposit rejected")
	_check(not FileAccess.file_exists(temporary), "failed deposit leaves no file")
	_bank_cases(shop, bank, state_node, temporary)
	var previous: int = 0
	for target: int in [0, 25, 50, 75, 100, 125, 150]:
		if target > previous:
			_check(bank.add(target - previous), "isolated unlock fixture")
			_check(bank.total() == target, "dynamic UI observes deposit without reload")
			previous = target
		bank.reload()
		_check(bank.total() == target, "bank survives reload")
		var features: Dictionary = bank.features()
		for seed: int in range(32):
			var key: String = "tier_%d_%d" % [target, seed]
			var inventory: Dictionary = shop.ensure_shop(key, seed)
			var generated: Array = shop.goods(key)
			## 随机商品数按解锁档位，另有两格固定效果栏，其中一格固定三选一。
			_check(generated.size() >= int(features["stock_min"]) + 2 and generated.size() <= int(features["stock_max"]) + 2, "stock matches unlock")
			var fixed_slots: int = 0
			var fixed_three: int = 0
			var ids: Array[String] = []
			for good: Dictionary in generated:
				fixed_slots += 1 if bool(good.get("fixed_effect", false)) and str(good["kind"]) == "effect" else 0
				fixed_three += 1 if bool(good.get("fixed_effect", false)) and int(good["size"]) == 3 else 0
				_check(not ids.has(str(good["id"])), "goods ids unique")
				ids.append(str(good["id"]))
			_check(fixed_slots == 2 and fixed_three >= 1, "fixed effect slots")
			_check(shop.ensure_shop(key, 999) == inventory, "entry seed cannot reroll")
			var collectibles: Array[String] = []
			for good: Dictionary in generated:
				_check(int(good["size"]) != 5 or bool(features["effect5"]), "five-choice unlock gate")
				if good["kind"] == "collectible" and good["collectible_id"] != "hot_water_kettle":
					_check(not collectibles.has(str(good["collectible_id"])), "unique inventory reserve")
					_check(str(catalog.row(str(good["collectible_id"])).get("acquisition_pool", "general")) in ["general", "shop"], "shop stock excludes boss-exclusive collectibles")
					collectibles.append(str(good["collectible_id"]))
	state_node.originium_ingots = 1000
	var inventory: Dictionary = shop.ensure_shop("transactions", 765)
	inventory["goods"] = [
		{"id": "health", "ordinal": 0, "kind": "health", "sold": false, "size": 0, "collectible_id": "", "base_price": 5},
		{"id": "shield", "ordinal": 1, "kind": "shield", "sold": false, "size": 0, "collectible_id": "", "base_price": 4},
		{"id": "effect", "ordinal": 2, "kind": "effect", "sold": false, "size": 4, "collectible_id": "", "base_price": 16},
		{"id": "collectible", "ordinal": 3, "kind": "collectible", "sold": false, "size": 0, "collectible_id": "C001", "base_price": 18}
	]
	var actor: ShopActor = ShopActor.new()
	root.add_child(actor)
	actor.add_to_group("player")
	state_node.squad_controlled_role = "w"
	var before: int = state_node.originium_ingots
	_check(shop.buy("transactions", "health"), "heal purchase")
	_check(actor.current_hp == 3.0 and state_node.originium_ingots == before - 5, "heal exact and debit")
	_check(not shop.buy("transactions", "health"), "sold cannot repeat")
	(inventory["goods"][0] as Dictionary)["sold"] = false
	before = state_node.originium_ingots
	_check(not shop.buy("transactions", "health") and state_node.originium_ingots == before, "full health no debit")
	actor.is_downed = true
	_check(not shop.buy("transactions", "shield"), "no shop revive")
	actor.is_downed = false
	actor.shield_cells = float(state_node.get_max_shield_cells("w"))
	_check(not shop.buy("transactions", "shield"), "full shield no debit")
	actor.shield_cells = 0.0
	_check(shop.buy("transactions", "shield") and actor.shield_cells == 1.0, "restore shield")
	before = state_node.originium_ingots
	var options: Array = shop.effect_options("transactions", "effect")
	_check(not options.is_empty(), "valid effect offers")
	_check(shop.effect_options("transactions", "effect") == options and state_node.originium_ingots == before, "options cached without charge")
	state_node.originium_ingots = 0
	if not options.is_empty():
		_check(not shop.claim_effect("transactions", "effect", str(options[0])), "insufficient effect claim no debit")
	state_node.originium_ingots = before
	_check(not shop.claim_effect("transactions", "effect", "invalid") and state_node.originium_ingots == before, "invalid claim no debit")
	if not options.is_empty():
		_check(shop.claim_effect("transactions", "effect", str(options[0])), "effect claim")
		_check(state_node.originium_ingots == before - 16, "effect paid on selection")
		_check(not shop.claim_effect("transactions", "effect", str(options[0])), "effect duplicate rejected")
	_check(shop.buy("transactions", "collectible"), "collectible purchased")
	_check(int(state_node.collectibles.get("C001", 0)) == 1, "collectible granted")
	state_node.role_effect_levels = {"w": {"w_surprise": 2, "w_attack": 2}}
	state_node.capture_room_checkpoint(2.0, 0.0)
	before = state_node.originium_ingots
	_check(shop.wash_price() == 16, "negative-removal service costs original price plus eight")
	_check(not shop.wash_effect("w", "w_attack") and state_node.originium_ingots == before, "positive-only series cannot be charged")
	state_node.originium_ingots = shop.wash_price() - 1
	_check(not shop.wash_effect("w", "w_surprise") and not state_node.effect_drawbacks_removed("w_surprise"), "unaffordable removal changes nothing")
	state_node.originium_ingots = before
	_check(shop.wash_effect("w", "w_surprise"), "remove owned series downside")
	_check(state_node.get_effect_level("w", "w_surprise") == 2, "negative removal keeps entire series")
	_check(is_zero_approx(state_node.get_role_series_stat("w", "surprise", "box_recharge_penalty")), "negative stat removed")
	_check(is_equal_approx(state_node.get_role_series_stat("w", "surprise", "blast_damage"), 1.0), "positive stat retained")
	_check(bool(state_node.room_checkpoint["effect_drawback_removals"].get("w_surprise", false)), "checkpoint stores negative removal")
	_check(state_node.originium_ingots == before - shop.wash_price(), "removal charged once")
	_check(not shop.wash_effect("w", "w_surprise"), "second removal rejected")
	state_node.restore_room_checkpoint()
	_check(state_node.get_effect_level("w", "w_surprise") == 2 and state_node.effect_drawbacks_removed("w_surprise"), "retry keeps level and negative removal")
	before = state_node.originium_ingots
	## 已达150档：首刷免费，之后按基数5×斐波那契递增，不限次数。
	_check(shop.refresh_price("transactions") == 0, "first refresh free after unlock")
	_check(shop.refresh("transactions") and state_node.originium_ingots == before, "free refresh no debit")
	_check(int(shop.state("transactions")["refresh_count"]) == 1, "refresh count saved")
	var paid: Array[int] = []
	for step: int in range(4):
		before = state_node.originium_ingots
		var price: int = shop.refresh_price("transactions")
		_check(shop.refresh("transactions") and state_node.originium_ingots == before - price, "refresh debit")
		paid.append(price)
	_check(paid == [5, 5, 10, 15], "free refresh is extra; fibonacci restarts on reduced base")
	state_node.originium_ingots = shop.refresh_price("transactions") - 1
	_check(not shop.refresh("transactions"), "unaffordable refresh rejected")
	state_node.originium_ingots = 1000
	shop.ensure_shop("transactions_next", 766)
	_check(shop.refresh_price("transactions_next") == 0, "each shop still gets one free refresh")
	_check(shop.refresh("transactions_next") and shop.refresh_price("transactions_next") == 25, "paid refresh price carries across shops")
	state_node.collectibles["C080"] = 1
	var receipt_wallet: int = state_node.originium_ingots
	_check(shop.award_empty_receipt("transactions") == 0, "buying and paid restocks disqualify the shop")
	_check(shop.award_empty_receipt("transactions_next") == 3 and state_node.originium_ingots == receipt_wallet + 3, "free refresh keeps the empty receipt eligible")
	state_node.capture_room_checkpoint(3.0, 0.0)
	state_node.restore_room_checkpoint()
	_check(shop.award_empty_receipt("transactions_next") == 0, "repeat exit after retry cannot duplicate the receipt")
	state_node.collectibles.erase("C080")
	state_node.originium_ingots = 1000
	for id: String in ["C013", "C016", "C017"]:
		catalog.row(id)["enabled"] = true
		state_node.collectibles[id] = 1
	before = state_node.originium_ingots
	shop.ensure_shop("entry_bonus", 1)
	shop.ensure_shop("entry_bonus", 2)
	_check(state_node.originium_ingots == before + 5, "C013 once per room")
	_check(shop.price({"kind": "effect", "base_price": 16}) == 14, "effect discount")
	_check(is_equal_approx(shop.cheap_bias("C003", 1), 2.0) and is_equal_approx(shop.cheap_bias("C058", 3), 0.5) and is_equal_approx(shop.cheap_bias("C058", 4), 1.0) and is_equal_approx(shop.cheap_bias("C058", 0), 1.0), "floors one to three favour cheap collectibles")
	_check(shop.price({"kind": "shield", "base_price": 40, "sale": 0.8}) == 32 and shop.price({"kind": "health", "base_price": 11, "sale": 0.6}) == 6 and shop.price({"kind": "collectible", "base_price": 40, "sale": 0.8}) == 28, "sale stacks with C017 and floors once")
	var sale_counts: Dictionary = {}
	var sale_total: int = 0
	for sale_seed: int in range(400):
		var sale_key: String = "sale_%d" % sale_seed
		shop.ensure_shop(sale_key, sale_seed * 31 + 7)
		for good: Dictionary in shop.goods(sale_key):
			var tag: String = str(snappedf(float(good.get("sale", 1.0)), 0.01))
			sale_counts[tag] = int(sale_counts.get(tag, 0)) + 1
			sale_total += 1
		_check(shop.goods(sale_key) == shop.goods(sale_key), "sale is fixed in the stock snapshot")
	var rate8: float = float(sale_counts.get("0.8", 0)) / float(sale_total)
	var rate6: float = float(sale_counts.get("0.6", 0)) / float(sale_total)
	_check(rate8 > 0.12 and rate8 < 0.18 and rate6 > 0.06 and rate6 < 0.10, "150 tier: about 15%% of goods at 80%% and 8%% at 60%% (got %.3f / %.3f)" % [rate8, rate6])
	_check(str(bank.features()["sales"]) != str(shop.config()["sales"]) and float(((shop.config()["sales"] as Array)[1] as Dictionary)["chance"]) == 0.1, "base sale odds stay 10%/5% below the 150 tier")
	var tier_prices: Array = []
	for floor_index: int in [1, 2, 3, 4, 5]:
		tier_prices.append([shop.base_price_for("health", floor_index), shop.base_price_for("shield", floor_index), shop.base_price_for("effect3", floor_index), shop.base_price_for("effect4", floor_index), shop.base_price_for("effect5", floor_index), shop.collectible_price("C058", floor_index), shop.collectible_price("C003", floor_index)])
	_check(tier_prices == [[5, 4, 10, 16, 24, 26, 16], [5, 4, 10, 16, 24, 26, 16], [8, 7, 16, 24, 32, 40, 30], [8, 7, 16, 24, 32, 40, 30], [11, 10, 24, 32, 44, 56, 46]], "shop prices rise on floors three and five")
	for row: Dictionary in catalog.reward_rows("shop"):
		var listed: int = shop.collectible_price(str(row["collectible_id"]), 1)
		_check(listed >= 16 and listed <= 26 and (shop.config()["collectible_prices"] as Dictionary).has(str(row["collectible_id"])), "every shop collectible has its own 16-26 price")
	_check(shop.price({"kind": "collectible", "base_price": 18}) == 16, "collectible discount")
	state_node.chapter4_bank_run.clear()
	bank.set_save_path(temporary + "/missing/bank.cfg")
	bank.reload()
	before = state_node.originium_ingots
	_check(not shop.deposit(1) and state_node.originium_ingots == before, "write failure leaves wallet untouched")
	bank.set_save_path(temporary)
	bank.reload()
	_check(bank.total() == 150, "failed alternate save leaves existing bank")
	var clone: Array = shop.goods("entry_bonus")
	clone[0]["sold"] = true
	_check(not bool(shop.goods("entry_bonus")[0]["sold"]), "UI copy cannot mutate")
	actor.queue_free()
	DirAccess.remove_absolute(temporary)
	DirAccess.remove_absolute(temporary + ".tmp")
	bank.set_save_path(original_path)
	bank.reload()
	print("SHOP_TEST checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


## 所有银行行为只在隔离文件验证，完成后删除夹具并恢复空银行。
func _bank_cases(shop: Script, bank: Script, state_node: Node, temporary: String) -> void:
	var rules: Dictionary = shop.config()["bank"]
	var original_chance: float = float(rules["jam_peak_chance"])
	_check(float(rules["jam_curve_power"]) == 2.0 and original_chance == 1.0 and int(rules["min_deposit"]) == 6 and int(rules["max_deposit"]) == 18, "production jam curve is quadratic, safe until the sixth deposit, 100 percent at eighteen")
	var previous: float = 0.0
	var last_step: float = 0.0
	for n: int in range(1, 19):
		var chance: float = float(shop.deposit_jam_chance(n))
		if n < 6:
			_check(chance == 0.0, "first five deposits never jam")
			continue
		_check(is_equal_approx(chance, pow(float(n - 5) / 13.0, 2.0)), "exact per-deposit quadratic probability")
		_check(chance > previous and chance - previous > last_step, "jam risk increases with accelerating increments")
		last_step = chance - previous
		previous = chance
	_check(shop.deposit_jam_chance(0) == 0.0 and shop.deposit_jam_chance(18) == 1.0 and shop.deposit_jam_chance(19) == 1.0, "jam curve endpoints clamped")
	rules["jam_peak_chance"] = 0.0
	state_node.chapter4_bank_run.clear()
	var before: int = state_node.originium_ingots
	_check(not shop.deposit(2) and state_node.originium_ingots == before, "bulk deposit forbidden")
	for index: int in range(18):
		_check(shop.deposit(1), "single deposit within limit")
		_check(int(shop.bank_status()["deposited"]) == index + 1, "whole run deposit count")
	shop.ensure_shop("second_bank", 11)
	_check(not shop.deposit(1), "eighteen cap shared between shops")
	_check(bank.balance() == 18 and bank.total() == 18, "balance and lifetime credit")
	_check(int(shop.bank_status()["remaining"]) == 0, "remaining allowance")
	_check(bank.add(20), "withdraw fixture funds")
	before = state_node.originium_ingots
	var stored: int = bank.balance()
	for cost: int in [1, 1, 1, 2, 4, 8]:
		_check(shop.withdrawal_cost() == cost, "withdraw escalation")
		_check(shop.withdraw(), "withdraw succeeds")
		stored -= cost
		before += 1
		_check(bank.balance() == stored and state_node.originium_ingots == before, "withdraw one coin at rising bank cost")
	_check(bank.total() == 38, "withdraw retains historical unlock progress")
	_check(bank.take(bank.balance()), "empty balance fixture")
	before = state_node.originium_ingots
	var attempts: int = int(shop.bank_status()["withdrawals"])
	_check(not shop.withdraw() and state_node.originium_ingots == before, "empty withdrawal no currency")
	_check(int(shop.bank_status()["withdrawals"]) == attempts, "failed withdraw preserves escalation count")
	state_node.chapter4_bank_run["withdrawals"] = 1000
	_check(not shop.withdraw() and shop.withdrawal_cost() > 0, "overflow cost cannot create negative withdrawal")
	state_node.reset_run()
	_check(int(shop.bank_status()["deposited"]) == 0 and not bool(shop.bank_status()["jammed"]) and int(shop.bank_status()["withdrawals"]) == 0, "new run resets bank counters only")
	_check(bank.total() == 38 and bank.balance() == 0, "new run keeps permanent bank")
	state_node.originium_ingots = 10000
	rules["min_deposit"] = 1
	rules["jam_peak_chance"] = 324.0
	before = state_node.originium_ingots
	_check(shop.deposit(1), "faulting coin succeeds")
	_check(bool(shop.bank_status()["jammed"]) and bank.balance() == 1 and state_node.originium_ingots == before - 1, "fault retains successful coin")
	_check(not shop.deposit(1), "jam prevents later deposits")
	_check(shop.withdraw(), "fault does not block withdrawal")
	state_node.reset_run()
	state_node.originium_ingots = 10000
	rules["min_deposit"] = 6
	rules["jam_peak_chance"] = 0.0
	_check(shop.deposit(1), "new run fixes fault")
	## 检查点重试保留本局计数，不能重复享受前三次低成本提款。
	state_node.capture_room_checkpoint(3.0, 0)
	_check(shop.deposit(1), "deposit after checkpoint")
	_check(shop.withdraw(), "withdraw after checkpoint")
	var run_snapshot: Dictionary = state_node.chapter4_bank_run.duplicate(true)
	state_node.restore_room_checkpoint()
	_check(state_node.chapter4_bank_run == run_snapshot, "retry does not rewind bank counters")
	## 旧单字段银行迁移，提款不减少total兼容字段。
	var legacy: ConfigFile = ConfigFile.new()
	legacy.set_value("bank", "total", 77)
	_check(legacy.save(temporary) == OK, "legacy fixture write")
	_check(bank.total() == 77 and bank.balance() == 77, "legacy total migrates both quantities")
	_check(bank.take(2), "legacy balance withdraw")
	var migrated: ConfigFile = ConfigFile.new()
	_check(migrated.load(temporary) == OK and int(migrated.get_value("bank", "lifetime", -1)) == 77 and int(migrated.get_value("bank", "balance", -1)) == 75 and int(migrated.get_value("bank", "total", -1)) == 77, "legacy mutation saves distinct fields")
	## 模拟提款能读取余额但临时文件无法写入的I/O失败。
	var block: String = temporary + ".tmp"
	DirAccess.make_dir_absolute(block)
	before = state_node.originium_ingots
	attempts = int(shop.bank_status()["withdrawals"])
	_check(not shop.withdraw() and state_node.originium_ingots == before, "withdraw write failure no wallet credit")
	_check(bank.balance() == 75 and int(shop.bank_status()["withdrawals"]) == attempts, "withdraw write failure no bank or count mutation")
	DirAccess.remove_absolute(block)
	DirAccess.remove_absolute(temporary)
	state_node.reset_run()
	state_node.originium_ingots = 10000
	rules["jam_peak_chance"] = original_chance
	state_node.chapter4_bank_run["deposited"] = 17
	_check(shop.deposit(1), "eighteenth coin is successfully saved before jam")
	_check(bool(shop.bank_status()["jammed"]) and int(shop.bank_status()["deposited"]) == 18, "production eighteenth deposit always jams")
	_check(not shop.deposit(1), "no nineteenth deposit after certain jam")
	state_node.reset_run()
	state_node.originium_ingots = 10000
	for index: int in range(5):
		_check(shop.deposit(1) and not bool(shop.bank_status()["jammed"]), "production first five deposits never jam")
	DirAccess.remove_absolute(temporary)
	state_node.reset_run()
	state_node.originium_ingots = 10000
