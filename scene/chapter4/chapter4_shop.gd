## ===== 第四章商店：商品快照、选择后支付与永久存款 =====
extends RefCounted
class_name Chapter4Shop

const CONFIG_PATH: String = "res://resources/config/chapter4_shop.json"
static var _config: Dictionary = {} ## 测试值唯一配置源。

## 读取可调商品、价格及解锁配置。
static func config() -> Dictionary:
	if _config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if parsed is Dictionary:
			_config = parsed as Dictionary
	return _config

## 本局房间库存放在GameState，reset由主线程清除。
static func _shops() -> Dictionary:
	return GameState.chapter4_shops

## 读取房间可写状态。
static func state(room_key: String) -> Dictionary:
	return _shops().get(room_key, {})

## 入店奖励只在首次建库存时发放，返场不会再次发币。
static func ensure_shop(room_key: String, seed: int) -> Dictionary:
	if _shops().has(room_key):
		return state(room_key)
	var shop: Dictionary = {"room_key": room_key, "seed": seed, "refresh_count": 0, "goods": []}
	_shops()[room_key] = shop
	if CollectibleCatalog.has_owned("C013"):
		GameState.add_ingots(int(CollectibleCatalog.parameter("C013", "ingots", 0)), "C013入店", "", room_key)
	_stock(shop)
	return shop

## 商品返回副本，UI不得自行修改售出或价格。
static func goods(room_key: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for good: Dictionary in state(room_key).get("goods", []):
		var copy: Dictionary = good.duplicate(true)
		copy["price"] = price(good)
		result.append(copy)
	return result

## 获取指定商品的可写记录。
static func _good(room_key: String, id: String) -> Dictionary:
	for good: Dictionary in state(room_key).get("goods", []):
		if str(good["id"]) == id:
			return good
	return {}

## 按层取价目：取不超过当前层的最高档（第一、二层用基础价，第三、四层用"3"档，第五层用"5"档）。
static func _floor_entry(table: Dictionary, floor_index: int) -> Variant:
	var best: int = 0
	var result: Variant = null
	for key: Variant in table:
		var tier: int = int(str(key))
		if tier <= floor_index and tier > best:
			best = tier
			result = table[key]
	return result

## 回血、护盾与效果商品的本层基础价；未配置的层沿用prices。
static func base_price_for(kind: String, floor_index: int) -> int:
	var fallback: int = int(config().get("prices", {}).get(kind, 1))
	var entry: Variant = _floor_entry(config().get("floor_prices", {}), floor_index)
	if entry is Dictionary:
		return int((entry as Dictionary).get(kind, fallback))
	return fallback

## 藏品本层基础价：逐件定价（缺省用prices.collectible），第三层起再加层加价。
static func collectible_price(collectible_id: String, floor_index: int) -> int:
	var value: int = int(config().get("collectible_prices", {}).get(collectible_id, config().get("prices", {}).get("collectible", 18)))
	var bonus: Variant = _floor_entry(config().get("collectible_floor_bonus", {}), floor_index)
	if bonus != null:
		value += int(bonus)
	return value

## 折扣按购买时持有藏品动态计算，单次向下取整。
static func price(good: Dictionary) -> int:
	var value: float = float(good.get("base_price", 0)) * clampf(float(good.get("sale", 1.0)), 0.0, 1.0)
	if str(good.get("kind", "")) == "effect" and CollectibleCatalog.has_owned("C016"):
		value *= 1.0 - float(CollectibleCatalog.parameter("C016", "discount", 0.0))
	elif str(good.get("kind", "")) == "collectible" and CollectibleCatalog.has_owned("C017"):
		value *= 1.0 - float(CollectibleCatalog.parameter("C017", "discount", 0.0))
	return maxi(1, int(floor(value)))

## 找到当前主控演员；商店补给不复活倒地角色。
static func _controlled() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var role: String = GameState.normalize_role(GameState.squad_controlled_role)
	for member: Node in tree.get_nodes_in_group("player"):
		if GameState.role_of(member) == role:
			return member
	return null

## 离店成功后结算空白收据；库存账本使奖励跨重试与存档只发一次。
static func award_empty_receipt(room_key: String) -> int:
	var amount: int = int(CollectibleCatalog.stat("shop_exit_ingots"))
	var shop: Dictionary = state(room_key)
	if amount <= 0 or shop.is_empty() or bool(shop.get("spent", false)) or bool(shop.get("empty_receipt_awarded", false)):
		return 0
	## 旧库存的已售记录也可识别已完成的购买。
	for good: Dictionary in shop.get("goods", []):
		if bool(good.get("sold", false)):
			return 0
	## 旧档刷新过的库存可能不再含已售商品，查回本店已记录的支出。
	for line: String in GameState.ingot_ledger:
		var fields: PackedStringArray = line.split("\t")
		if fields.size() >= 5 and fields[4] == room_key and int(fields[2]) < 0 and fields[0] in ["商店购买", "商店效果", "商店移除效果", "商店刷新"]:
			return 0
	shop["empty_receipt_awarded"] = true
	GameState.add_ingots(amount, "空白收据", "", room_key)
	return amount

## 只记录付费交易；存取款是资金转移，免费刷新仍保留离店资格。
static func _record_spend(room_key: String, cost: int) -> void:
	var shop: Dictionary = state(room_key)
	if cost > 0 and not shop.is_empty():
		shop["spent"] = true

## 即时购买心、盾或藏品；无空间或已持有唯一藏品不付款。
static func buy(room_key: String, id: String) -> bool:
	var good: Dictionary = _good(room_key, id)
	if good.is_empty() or bool(good["sold"]) or str(good["kind"]) == "effect":
		return false
	var cost: int = price(good)
	if GameState.originium_ingots < cost:
		return false
	var kind: String = str(good["kind"])
	if kind in ["health", "shield"]:
		var member: Node = _controlled()
		if member == null or member.get("is_downed") == true:
			return false
		if kind == "health":
			var current: float = float(member.get("current_hp"))
			var maximum: float = float(member.call("get_max_health"))
			if current >= maximum:
				return false
			if not member.has_method("receive_healing") or float(member.call("receive_healing", 1.0, false)) <= 0.0:
				return false
		else:
			var current: float = float(member.get("shield_cells"))
			var maximum: float = float(GameState.get_max_shield_cells(GameState.role_of(member)))
			if current >= maximum:
				return false
			member.set("shield_cells", minf(maximum, current + 1.0))
			if member.has_signal("shield_changed"):
				member.emit_signal("shield_changed", float(member.get("shield_cells")))
	elif kind == "collectible":
		var collectible_id: String = str(good["collectible_id"])
		if bool(CollectibleCatalog.row(collectible_id).get("unique", true)) and int(GameState.collectibles.get(collectible_id, 0)) > 0:
			return false
		CollectibleCatalog.grant(collectible_id)
	else:
		return false
	GameState.add_ingots(-cost, "商店购买", kind, room_key)
	_record_spend(room_key, cost)
	PermanentUnlocks.on_shop_spent(cost)
	good["sold"] = true
	return true

## 候选只生成一次，返回后再进入不会刷池；未选不付费。
static func effect_options(room_key: String, id: String) -> Array[String]:
	var good: Dictionary = _good(room_key, id)
	var result: Array[String] = []
	if good.is_empty() or str(good["kind"]) != "effect" or bool(good["sold"]):
		return result
	for cached: Variant in good.get("options",[]):
		if not Chapter4Rewards.effect_allowed_for_floor(str(cached),CollectibleCatalog.current_chapter()):
			good.erase("options")
			break
	if not good.has("options"):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = int(state(room_key)["seed"]) + int(good["ordinal"]) * 104729 + int(state(room_key)["refresh_count"]) * 1000003
		var size: int = int(good["size"])
		var counters: Dictionary = GameState.effect_pool_state
		var request: Dictionary = {"chapter": CollectibleCatalog.current_chapter(), "stage": "final", "pool_type": Chapter4Rewards.pool_type_for_size(size), "size": size, "role_effects": GameState.effect_table(), "unlocked": GameState.unlocked_roles(), "lv4_enabled": size == 5, "protection": counters.get("protection", {}), "lv4_protection": counters.get("lv4_protection", {}), "starvation": counters.get("starvation", {})}
		request["max_rarity"] = Chapter4Rewards.floor_max_rarity(int(request["chapter"])) ## 第一层商店同样只卖稀有度1。
		Chapter4Rewards.apply_floor_rates(request)
		var generated: Dictionary = EffectPoolEngine.generate(request, rng)
		var options: Array[String] = []
		for value: Variant in generated.get("effect_ids", []):
			options.append(str(value))
		if options.is_empty():
			var roles: Array[String] = []
			var unlocked: Dictionary = GameState.unlocked_roles()
			for role: String in ["w", "kingslayer", "skull"]:
				if bool(unlocked.get(role, false)):
					roles.append(role)
			if not roles.is_empty():
				options.append(Chapter4Rewards.FALLBACK_PREFIX + roles[rng.randi_range(0, roles.size() - 1)])
		good["options"] = options
		for key: String in ["protection", "lv4_protection", "starvation"]:
			GameState.effect_pool_state[key] = generated.get(key, {})
	for value: Variant in good["options"]:
		result.append(str(value))
	MishaState.append_offer(result)
	return result

## 选择合法效果后才支付，过期候选授予失败时不扣款。
static func claim_effect(room_key: String, id: String, effect_id: String) -> bool:
	var good: Dictionary = _good(room_key, id)
	if good.is_empty() or bool(good["sold"]) or not effect_options(room_key, id).has(effect_id):
		return false
	var cost: int = price(good)
	if GameState.originium_ingots < cost:
		return false
	if effect_id.begins_with(Chapter4Rewards.FALLBACK_PREFIX):
		var role: String = effect_id.trim_prefix(Chapter4Rewards.FALLBACK_PREFIX)
		GameState.chapter4_fallback_counts[role] = int(GameState.chapter4_fallback_counts.get(role, 0)) + 1
	elif MishaState.is_effect(effect_id):
		if not GameState.grant_effect(effect_id):
			return false
	else:
		var size: int = int(good["size"])
		var legal: bool = false
		## 资格请求与生成同尺寸同路径：普通三/四选一按普通池校验，抽到的机制才能正常购买（P5）。
		var request: Dictionary = {"chapter": CollectibleCatalog.current_chapter(), "stage": "final", "pool_type": Chapter4Rewards.pool_type_for_size(size), "size": size, "role_effects": GameState.effect_table(), "unlocked": GameState.unlocked_roles(), "lv4_enabled": size == 5}
		request["max_rarity"] = Chapter4Rewards.floor_max_rarity(int(request["chapter"]))
		for candidate: Dictionary in EffectPoolEngine.candidate_weights(request):
			if str(candidate["effect_id"]) == effect_id:
				legal = true
		if not legal or not GameState.grant_effect(effect_id):
			return false
	GameState.add_ingots(-cost, "商店效果", effect_id, room_key)
	_record_spend(room_key, cost)
	PermanentUnlocks.on_shop_spent(cost)
	good["sold"] = true
	good["selected_effect"] = effect_id
	return true

## 固定洗效果服务价格。
static func wash_price() -> int:
	return maxi(1, int(config().get("prices", {}).get("wash", 8)))

## 洗掉完整系列，同时删除检查点副本避免重试复活。
static func wash_effect(role: String, series: String, room_key: String = "") -> bool:
	var normalized: String = GameState.normalize_role(role)
	var levels: Dictionary = GameState.get_role_effects(normalized)
	if not levels.has(series) or GameState.originium_ingots < wash_price():
		return false
	levels.erase(series)
	GameState.role_effect_levels[normalized] = levels
	var saved: Dictionary = GameState.room_checkpoint.get("role_effects", {})
	if saved.has(normalized):
		(saved[normalized] as Dictionary).erase(series)
	GameState.add_ingots(-wash_price(), "商店移除效果", series, room_key)
	_record_spend(room_key, wash_price())
	PermanentUnlocks.on_shop_spent(wash_price())
	GameState.apply_collectible_capacity()
	return true

## 同一局所有商店共用存款上限与故障记录，重试不回滚。
static func _bank_run() -> Dictionary:
	return GameState.chapter4_bank_run

## 第n次存入后的故障概率按平方曲线提升：未满min_deposit次不会故障，第max_deposit次达到100%（当前为6～18枚）。
static func deposit_jam_chance(deposit_count: int) -> float:
	var rules: Dictionary = config().get("bank", {})
	var maximum: int = maxi(1, int(rules.get("max_deposit", 18)))
	## 保底存入次数：第minimum次起才可能故障；缺省为1，与旧曲线一致。
	var minimum: int = clampi(int(rules.get("min_deposit", 1)), 1, maximum)
	if deposit_count < minimum:
		return 0.0
	var progress: float = clampf(float(deposit_count - minimum + 1) / float(maximum - minimum + 1), 0.0, 1.0)
	var power: float = maxf(0.001, float(rules.get("jam_curve_power", 2.0)))
	return clampf(float(rules.get("jam_peak_chance", 1.0)) * pow(progress, power), 0.0, 1.0)

## 每次只存一枚；成功后独立抽故障，该枚仍保留成功。
static func deposit(amount: int) -> bool:
	var run: Dictionary = _bank_run()
	var rules: Dictionary = config().get("bank", {})
	if amount != 1 or GameState.originium_ingots < 1 or bool(run.get("jammed", false)) or int(run.get("deposited", 0)) >= int(rules.get("max_deposit", 18)):
		return false
	if not ShopProgress.add(1):
		return false
	GameState.add_ingots(-1, "存钱罐存入")
	run["deposited"] = int(run.get("deposited", 0)) + 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	if not run.has("seed_value"):
		run["seed_value"] = int(Time.get_unix_time_from_system() * 1000000.0)
	rng.seed = int(GameState.chapter4_route_state.get("seed_value", run["seed_value"])) + int(run["deposited"]) * 104729
	run["jammed"] = rng.randf() < deposit_jam_chance(int(run["deposited"]))
	return true

## 前三次扣一枚，之后逐次翻倍；不能表示的成本用最大整数饱和。
static func withdrawal_cost() -> int:
	var withdrawals: int = int(_bank_run().get("withdrawals", 0))
	var free: int = int(config().get("bank", {}).get("free_withdrawals", 3))
	var exponent: int = withdrawals - free + 1
	if exponent <= 0:
		return 1
	if exponent >= 63:
		return 9223372036854775807
	return 1 << exponent

## 每次实际只获得一枚，银行落盘成功才增加钱包及本局次数；故障不影响提款。
static func withdraw() -> bool:
	var run: Dictionary = _bank_run()
	var withdrawals: int = int(run.get("withdrawals", 0))
	var free: int = int(config().get("bank", {}).get("free_withdrawals", 3))
	if withdrawals - free + 1 >= 63 or GameState.originium_ingots >= 9223372036854775807:
		return false
	if not ShopProgress.take(withdrawal_cost()):
		return false
	GameState.add_ingots(1, "存钱罐提取", "罐内扣%d" % withdrawal_cost())
	run["withdrawals"] = withdrawals + 1
	return true

## UI只展示当前操作状态，不需要解锁阶梯信息。
static func bank_status() -> Dictionary:
	var run: Dictionary = _bank_run()
	var data: Dictionary = ShopProgress.snapshot()
	var deposited: int = int(run.get("deposited", 0))
	return {"deposited": deposited, "jammed": bool(run.get("jammed", false)), "withdrawals": int(run.get("withdrawals", 0)), "remaining": maxi(0, int(config().get("bank", {}).get("max_deposit", 18)) - deposited), "balance": int(data["balance"]), "lifetime": int(data["lifetime"]), "current_cost": withdrawal_cost()}

## 本局下一次刷新价格：基数×斐波那契(1、1、2、3、5……)，按本局所有商店已付费刷新次数累计，换店不重置；存钱罐可让每店额外送一次免费首刷、降基数。
static func refresh_price(room_key: String = "") -> int:
	var features: Dictionary = ShopProgress.features()
	var free_first: bool = bool(features.get("free_first_refresh", false))
	if free_first and int(state(room_key).get("refresh_count", 0)) == 0:
		return 0
	var count: int = paid_refreshes(free_first)
	var base: int = maxi(1, int(features.get("refresh_base", config().get("prices", {}).get("refresh", 10))))
	var previous: int = 0
	var current: int = 1
	for index: int in range(count):
		var next: int = previous + current
		previous = current
		current = next
	return base * current

## 本局所有商店已付费的刷新次数；每店的免费首刷是额外赠送，不占用递增序列。
static func paid_refreshes(free_first: bool) -> int:
	var total: int = 0
	for shop: Variant in _shops().values():
		if shop is Dictionary:
			var count: int = int((shop as Dictionary).get("refresh_count", 0))
			total += maxi(0, count - 1) if free_first else count
	return total

## 刷新不限次数，会替换未售出商品与候选，每次次数及seed保留在房间状态。
static func refresh(room_key: String) -> bool:
	var shop: Dictionary = state(room_key)
	var price: int = refresh_price(room_key)
	if shop.is_empty() or GameState.originium_ingots < price:
		return false
	GameState.add_ingots(-price, "商店刷新", "", room_key)
	if price > 0:
		_record_spend(room_key, price)
		PermanentUnlocks.on_shop_spent(price)
	shop["refresh_count"] = int(shop["refresh_count"]) + 1
	_stock(shop)
	return true

## 根据解锁权重生成库存，唯一藏品也排除同店预留项。
static func _stock(shop: Dictionary) -> void:
	var features: Dictionary = ShopProgress.features()
	var weights: Dictionary = config().get("better_weights" if bool(features["better"]) else "weights", {})
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(shop["seed"]) + int(shop["refresh_count"]) * 1000003
	var count: int = rng.randi_range(int(features["stock_min"]), int(features["stock_max"]))
	var base_count: int = count
	if CollectibleCatalog.has_owned("C038"):
		count += maxi(0, int(CollectibleCatalog.parameter("C038", "extra_slots", 0)))
	var membership: Dictionary = config().get("membership", {})
	var floor_index: int = CollectibleCatalog.current_chapter() ## 商品价按建库存时所在层定档。
	var list: Array[Dictionary] = []
	var reserved: Array[String] = []
	for index: int in range(count):
		var extra: bool = index >= base_count
		## 两格固定效果栏占据普通商品之后的序号，会员额外槽顺延两位。
		var ordinal: int = index + 2 if extra else index
		if index == base_count:
			list.append_array(_fixed_effect_goods(shop, weights, bool(features["effect5"]), base_count, floor_index))
		var slot_weights: Dictionary = membership.get("weights", weights) if extra else weights
		var keys: Array[String] = ["health", "shield", "collectible", "effect3", "effect4"]
		if extra:
			keys.assign(["collectible", "effect3", "effect4"])
		if bool(features["effect5"]):
			keys.append("effect5")
		var total: float = 0.0
		for key: String in keys:
			total += maxf(0.0, float(slot_weights.get(key, 0)))
		var roll: float = rng.randf() * total
		var selected: String = "health"
		for key: String in keys:
			roll -= maxf(0.0, float(slot_weights.get(key, 0)))
			if roll < 0:
				selected = key
				break
		var good: Dictionary = {"id": "shop_%d_%d" % [int(shop["refresh_count"]), ordinal], "ordinal": ordinal, "kind": selected, "sold": false, "size": 0, "collectible_id": "", "base_price": base_price_for(selected, floor_index)}
		if selected.begins_with("effect"):
			good["kind"] = "effect"
			good["size"] = int(selected.trim_prefix("effect"))
		elif selected == "collectible":
			good["collectible_id"] = _roll_collectible(rng, reserved, extra, floor_index)
			reserved.append(str(good["collectible_id"]))
			good["base_price"] = collectible_price(str(good["collectible_id"]), floor_index)
		list.append(good)
	if count == base_count:
		list.append_array(_fixed_effect_goods(shop, weights, bool(features["effect5"]), base_count, floor_index))
	_roll_sales(shop, list)
	shop["goods"] = list

## 打折：每件商品按sales配置依次判定（如5%六折、10%八折；存钱罐150档改用features里的更高概率），独立随机源，不扰动商品抽取；折扣写入库存快照，刷新才会重判。
static func _roll_sales(shop: Dictionary, list: Array[Dictionary]) -> void:
	var sales: Array = ShopProgress.features().get("sales", config().get("sales", []))
	for good: Dictionary in list:
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = hash("%d|%d|%d|sale" % [int(shop["seed"]), int(shop["refresh_count"]), int(good["ordinal"])])
		var roll: float = rng.randf()
		for entry: Variant in sales:
			var sale: Dictionary = entry as Dictionary
			roll -= float(sale.get("chance", 0.0))
			if roll < 0.0:
				good["sale"] = float(sale.get("multiplier", 1.0))
				break

## 两格固定效果栏：第一格候选数按权重抽取，第二格固定为效果三选一，序号依次占用ordinal与ordinal+1。
static func _fixed_effect_goods(shop: Dictionary, weights: Dictionary, effect5: bool, ordinal: int, floor_index: int) -> Array[Dictionary]:
	var weighted: Dictionary = _fixed_effect_good(shop, weights, effect5, ordinal, floor_index)
	var three: Dictionary = {"id": "shop_%d_%d" % [int(shop["refresh_count"]), ordinal + 1], "ordinal": ordinal + 1, "kind": "effect", "sold": false, "size": 3, "collectible_id": "", "base_price": base_price_for("effect3", floor_index), "fixed_effect": true}
	var result: Array[Dictionary] = [weighted, three]
	return result

## 权重效果栏：普通商品之外再给一格效果，候选数按本店现行权重在效果档中抽取；独立随机源，不扰动其余商品。
static func _fixed_effect_good(shop: Dictionary, weights: Dictionary, effect5: bool, ordinal: int, floor_index: int) -> Dictionary:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = (int(shop["seed"]) ^ 0x45464658) + int(shop["refresh_count"]) * 1000003
	var keys: Array[String] = ["effect3", "effect4"]
	if effect5:
		keys.append("effect5")
	var total: float = 0.0
	for key: String in keys:
		total += maxf(0.0, float(weights.get(key, 0)))
	var roll: float = rng.randf() * total
	var selected: String = keys[0]
	for key: String in keys:
		roll -= maxf(0.0, float(weights.get(key, 0)))
		if roll < 0:
			selected = key
			break
	return {"id": "shop_%d_%d" % [int(shop["refresh_count"]), ordinal], "ordinal": ordinal, "kind": "effect", "sold": false, "size": int(selected.trim_prefix("effect")), "collectible_id": "", "base_price": base_price_for(selected, floor_index), "fixed_effect": true}

## 从未拥有、未预留的正式藏品随机，耗尽才提供可重复热水壶。
static func _roll_collectible(rng: RandomNumberGenerator, reserved: Array[String], prefer_rare: bool = false, floor_index: int = 0) -> String:
	var rows: Array[Dictionary] = []
	var total: float = 0.0
	for row: Dictionary in CollectibleCatalog.reward_rows("shop"):
		if not reserved.has(str(row["collectible_id"])):
			rows.append(row)
			total += _collectible_weight(row, prefer_rare, floor_index)
	var roll: float = rng.randf() * total
	for row: Dictionary in rows:
		roll -= _collectible_weight(row, prefer_rare, floor_index)
		if roll < 0:
			return str(row["collectible_id"])
	return "hot_water_kettle"

## 会员额外槽只调整稀有权重；前几层再按藏品基础价偏向低价，其余保持原有分布。
static func _collectible_weight(row: Dictionary, prefer_rare: bool, floor_index: int = 0) -> float:
	var multiplier: float = 1.0
	if prefer_rare:
		var multipliers: Dictionary = config().get("membership", {}).get("rarity_multipliers", {})
		multiplier = maxf(0.0, float(multipliers.get(str(row.get("rarity", "普通")), 1.0)))
	return CollectibleCatalog.reward_weight(row) * multiplier * cheap_bias(str(row.get("collectible_id", "")), floor_index)

## 低价偏好倍率：在max_floor及以下的层，按基础价在cheap_price～dear_price间线性插值cheap_weight～dear_weight；其余层为1。
static func cheap_bias(collectible_id: String, floor_index: int) -> float:
	var bias: Dictionary = config().get("early_cheap_bias", {})
	if bias.is_empty() or floor_index < 1 or floor_index > int(bias.get("max_floor", 0)):
		return 1.0
	var cheap: float = float(bias.get("cheap_price", 16))
	var dear: float = float(bias.get("dear_price", 26))
	var t: float = clampf((float(collectible_price(collectible_id, 1)) - cheap) / maxf(1.0, dear - cheap), 0.0, 1.0)
	return maxf(0.0, lerpf(float(bias.get("cheap_weight", 1.0)), float(bias.get("dear_weight", 1.0)), t))
