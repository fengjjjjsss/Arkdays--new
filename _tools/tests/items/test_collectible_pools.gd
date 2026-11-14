## ===== 藏品来源、经济联动与会员商品回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var state: Node = null ## 延迟读取真实本局状态。
var shop: Script = null ## Autoload就绪后动态加载商店。

## 等待Autoload完成初始化。
func _initialize() -> void:
	_run.call_deferred()

## 独立记录所有失败，避免首个失败掩盖后续覆盖。
## 目录必须保留明确来源、唯一身份和可加载的独立像素图标。
func _catalog() -> void:
	var enabled: int = 0
	for entry: Dictionary in CollectibleCatalog.config()["collectibles"]:
		var id: String = str(entry["collectible_id"])
		if not id.begins_with("C"):
			continue
		var number: int = int(id.trim_prefix("C"))
		_check(not entry.is_empty() and bool(entry.get("unique", false)), "formal identity is unique: C%03d" % number)
		enabled += 1 if bool(entry.get("enabled", false)) else 0
		if number >= 33 and number <= 43:
			var path: String = "res://resources/texture/collectibles/c%03d.tres" % number
			_check(str(entry.get("icon_path", "")) == path, "new item has its own calibrated icon")
			var icon: Texture2D = load(path) as Texture2D
			_check(icon is AtlasTexture and icon.get_size() == Vector2(64, 64), "independent atlas region loads at 64px")
			var pixels: Image = icon.get_image()
			_check(pixels != null and pixels.get_pixel(0, 0).a == 0.0, "icon corners are transparent instead of chart background")
	_check(enabled > 0, "current catalog contains enabled formal entries")
	_check(not bool(CollectibleCatalog.row("C019")["enabled"]) and bool(CollectibleCatalog.row("C037")["enabled"]), "C019 stays deferred; C037 is enabled as the sentinel drop")
	state.collectibles = {"C019": 1}
	_check(not CollectibleCatalog.has_owned("C019"), "force-owned deferred definition cannot activate")
	state.collectibles.clear()

## 商店与奖励池都不能泄漏对应Boss专属，拥有项从所有候选排除。
func _pools() -> void:
	## 来源隔离按最高危机等级校验，危机门槛另见 test_permanent_unlocks。
	state.crisis_level = CrisisLevel.max_level()
	var general: Array[Dictionary] = CollectibleCatalog.reward_rows()
	var store: Array[Dictionary] = CollectibleCatalog.reward_rows("shop")
	_check(not general.is_empty() and store.size() >= general.size(), "shop includes current general pool")
	var general_ids: Array[String] = []
	var shop_ids: Array[String] = []
	for entry: Dictionary in general:
		general_ids.append(str(entry["collectible_id"]))
		_check(str(entry.get("acquisition_pool", "general")) == "general", "reward source remains general")
	for entry: Dictionary in store:
		shop_ids.append(str(entry["collectible_id"]))
		_check(str(entry.get("acquisition_pool", "general")) in ["general", "shop"], "shop excludes boss source")
	_check(general_ids.has("C033") and shop_ids.has("C033"), "moneybag available in both generic reward and shop")
	for number: int in range(38, 44):
		var id: String = "C%03d" % number
		_check(not general_ids.has(id) and shop_ids.has(id), "shop-exclusive isolation: " + id)
	for number: int in range(34, 38):
		var id: String = "C%03d" % number
		_check(not general_ids.has(id) and not shop_ids.has(id), "boss/deferred absent from both pools: " + id)
	state.collectibles = {"C033": 1, "C038": 1}
	_check(CollectibleCatalog.reward_rows().size() == general.size() - 1 and CollectibleCatalog.reward_rows("shop").size() == store.size() - 2, "owned unique items excluded by source")
	state.collectibles.clear()
	state.crisis_level = CrisisLevel.default_level()

## 钱袋始终读取实时钱包；空弹匣攻速与攻击惩罚同时作用全队。
func _stats() -> void:
	state.collectibles = {"C033": 1}
	for amount: int in [0, 10, 40, 100]:
		state.originium_ingots = amount
		var expected: float = minf(float(amount) * 0.004, 0.16)
		for role: String in ["w", "kingslayer", "skull"]:
			_check(is_equal_approx(state.get_fire_bonus(role), expected), "wallet dynamic speed per role")
	state.originium_ingots = 5
	_check(is_equal_approx(state.get_fire_bonus("w"), 0.02), "spending immediately lowers wallet speed")
	state.collectibles = {"C039": 1}
	for role: String in ["w", "kingslayer", "skull"]:
		_check(is_equal_approx(state.get_fire_bonus(role), 0.15) and is_equal_approx(state.get_damage_bonus(role), -0.25), "empty magazine applies both effects per role")
	state.collectibles = {"C033": 1, "C039": 1, "C009": 1}
	state.originium_ingots = 10
	_check(is_equal_approx(state.get_fire_bonus("w"), 0.19) and is_equal_approx(state.get_damage_bonus("w"), 0.25), "moneybag and magazine compose with existing attack bonus")
	state.collectibles.clear()

## 同种子新增槽位保持已有商品并排除基础补给，稀有权重提升不影响普通槽。
func _membership() -> void:
	var parameters: Dictionary = CollectibleCatalog.row("C038")["effect_parameters"]
	var configured_slots: int = int(parameters["extra_slots"])
	for seed_value: int in range(32):
		state.collectibles = {"C038": 1}
		parameters["extra_slots"] = 0
		var baseline: Dictionary = {"seed": seed_value, "refresh_count": 0}
		shop.call("_stock", baseline)
		parameters["extra_slots"] = configured_slots
		var enhanced: Dictionary = {"seed": seed_value, "refresh_count": 0}
		shop.call("_stock", enhanced)
		var ordinary: Array = baseline["goods"]
		var member: Array = enhanced["goods"]
		_check(member.size() == ordinary.size() + 1, "membership adds exactly one slot")
		for index: int in range(ordinary.size()):
			_check(member[index] == ordinary[index], "membership preserves normal slot roll")
		_check(str(member[-1]["kind"]) in ["collectible", "effect"], "extra slot only effect or collectible")
		var reserved: Array[String] = []
		for good: Dictionary in member:
			if str(good["kind"]) != "collectible":
				continue
			var id: String = str(good["collectible_id"])
			_check(id != "C038", "owned membership card cannot appear again")
			if id != "hot_water_kettle":
				_check(not reserved.has(id), "no unique duplicate between normal and extra slots")
				reserved.append(id)
	for id: String in ["C001", "C038", "C027"]:
		var entry: Dictionary = CollectibleCatalog.row(id)
		var normal: float = float(shop.call("_collectible_weight", entry, false))
		var extra: float = float(shop.call("_collectible_weight", entry, true))
		var expected: float = 1.0 if id == "C001" else (2.0 if id == "C038" else 3.0)
		_check(is_equal_approx(normal, CollectibleCatalog.reward_weight(entry)), "ordinary slot weight unchanged")
		_check(is_equal_approx(extra, normal * expected), "extra slot configured rarity multiplier")
	state.collectibles.clear()

## 无需写永久银行进度即可验证真实商店库存与全队属性。
func _run() -> void:
	state = root.get_node("GameState")
	shop = load("res://scene/chapter4/chapter4_shop.gd") as Script
	state.reset_run()
	_catalog()
	_pools()
	_stats()
	_membership()
	state.reset_run()
	print("COLLECTIBLE_POOLS_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 and checks > 0 else 1)
