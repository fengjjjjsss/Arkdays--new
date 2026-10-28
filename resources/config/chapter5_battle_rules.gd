## ===== 第五层门战规则：独立预算、敌援表与支援编制（不改第四层默认值） =====
extends Chapter4BattleRules
class_name Chapter5BattleRules

const RESPONSE_PATH: String = "res://resources/config/chapter5_responses.json"
## 难度 -> 我方自然间隔、我方/敌方编队与演员上限（设计文档第2.2节初值）；第五层没有开场支援编队。
## boss：博士关底显式取高难档初值（固定波、博士部署与残兵共用敌方上限），不回落普通预算。
@export var tier_budgets: Dictionary = {
"normal": {"support_interval": 16.0, "support_formations": 12, "support_actors": 36, "hostile_formations": 12, "hostile_actors": 80},
"hard": {"support_interval": 14.0, "support_formations": 16, "support_actors": 48, "hostile_formations": 16, "hostile_actors": 112},
"extreme": {"support_interval": 12.0, "support_formations": 20, "support_actors": 60, "hostile_formations": 20, "hostile_actors": 144},
"boss": {"support_interval": 12.0, "support_formations": 20, "support_actors": 60, "hostile_formations": 20, "hostile_actors": 144}
}
var _responses: Dictionary = {} ## 实例缓存（静态变量会在 --script 退出时挂住脚本链，报资源泄漏）。

## 指定难度的预算表；未知难度按普通。
func budget(tier: String) -> Dictionary:
	return (tier_budgets.get(tier, tier_budgets["normal"]) as Dictionary).duplicate()

## 第五层敌援表：触发种类（front/flank/deep/steel/sandstone） x 难度 -> 有序模板。
func response_templates(trigger: String, tier: String) -> Array:
	if _responses.is_empty():
		_responses = JSON.parse_string(FileAccess.get_file_as_string(RESPONSE_PATH)) as Dictionary
	var table: Dictionary = _responses.get("responses", {}) as Dictionary
	return ((table.get(trigger, {}) as Dictionary).get(tier, []) as Array).duplicate()

## 只放大敌方双预算；基表不改写，光环退出即恢复，超限存量由调度自然消耗。
func scaled_hostile_budget(baseline: Dictionary, population_scale: float) -> Dictionary:
	return {"hostile_formations": ceili(float(baseline.get("hostile_formations", 12)) * maxf(0.0, population_scale)),
		"hostile_actors": ceili(float(baseline.get("hostile_actors", 80)) * maxf(0.0, population_scale))}
