## ===== 战斗模式第三层路线：初始房→普通首战→四个混合节点→高难→Boss（共八房） =====
## 候选、保底、上限与快照重放沿用第五层路线（chapter5_route.gd），只换注册表、层号与Boss房：
## 第三层有两间Boss房（能天使／德克萨斯一间，艾雅法拉／安洁莉娜一间）；本局Boss按种子从四位干员中抽一位，
## 最后一房进入该干员所在的Boss房。抽签只由种子决定，重试与读档不变。
class_name Layer3Route
extends Chapter5Route

const LAYER3_REGISTRY: String = "res://resources/config/battle_layer3_rooms.json" ## 第三层房间与路线规则。
const LAYER3_START_ID: String = "l3_start" ## 第三层初始房。
const LAYER3_ROUTE_VERSION: int = 4 ## v4降低混合节点战斗房权重，旧路线照原权重重放。
const LAYER3_LEVEL_BASE: int = 24 ## 全局房间序号：接在第3章（第二层）之后。
## 本局Boss候选（干员ID -> Boss房ID）。
const BOSS_ROOMS: Dictionary = {"exusiai": "l3_boss_penguin", "texas": "l3_boss_penguin", "eyjafjalla": "l3_boss_volcano", "angelina": "l3_boss_volcano"}
const BOSS_ORDER: Array[String] = ["exusiai", "texas", "eyjafjalla", "angelina"] ## 抽签顺序，保持稳定。

## 第三层注册表。
func registry_path() -> String:
	return LAYER3_REGISTRY

## 第三层初始房。
func start_id() -> String:
	return LAYER3_START_ID

## 本局抽到的干员所在的Boss房。
func boss_id() -> String:
	return str(BOSS_ROOMS[boss_operator()])

## 快照层号。
func floor_number() -> int:
	return 3

## 新建第三层路线所用的规则版本。
func route_version() -> int:
	return LAYER3_ROUTE_VERSION

## 本局第三层Boss（干员ID），只由路线种子决定。
func boss_operator() -> String:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = ("layer3_boss|%d" % seed_value).hash()
	return BOSS_ORDER[rng.randi_range(0, BOSS_ORDER.size() - 1)]
