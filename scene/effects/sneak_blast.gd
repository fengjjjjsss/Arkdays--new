## ===== 奇袭小爆炸（W 奇袭I/II）：隐匿射击命中时的一次性小范围爆炸 =====
## 规则来源：docs/effects.md 第三章「奇袭I / 奇袭II」。
##
## 与 W 的小丑盒子不同：
##   - **不**占技能储存、**不**走 `on_clown_box_detonated`（所以不会连带触发烟尘/支援/大奖）；
##   - 只结算一次、只打敌人（无友伤），视觉复用盒子爆炸的白色冲击波。
##
## 参数由生成方（Player._spawn_sneak_blast）按效果等级写入。
extends Node2D
class_name SneakBlast

const W_BOX_EFFECTS: Script = preload("res://scene/combat/w_box_effects.gd")
const BURST_SCRIPT: Script = preload("res://scene/effects/w_box_burst_fx.gd")

var source: Player = null ## 伤害归因（仍是 W）
var radius: float = 40.0
var damage: float = 1.0
var _applied: bool = false


func _ready() -> void:
	radius *= CollectibleCatalog.explosion_radius_scale() ## C026：判定与冲击波视觉共用
	add_to_group(&"sneak_blast")
	z_index = 6
	## 生成方是"先 add_child 再设坐标"，所以在 _ready 里立刻结算会在 (0,0) 炸空气——
	## 延迟一帧结算（与掉落道具的滑行同一个坑，见 README 编码问题排查）。
	_apply.call_deferred()


## 一次性结算：半径内每个敌人吃一次伤害（不施加破防/晕眩，那些是惊喜/震荡的职责）。
func _apply() -> void:
	if _applied:
		return
	_applied = true
	var kills: int = 0
	var owner: Player = source if is_instance_valid(source) else null
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead:
			continue
		if global_position.distance_to(enemy.global_position) > radius:
			continue
		enemy._take_damage(damage, owner, &"explosion", false, W_BOX_EFFECTS.blast_defense_scale(owner, enemy))
		W_BOX_EFFECTS.soul_hit(enemy, owner)
		## 赏金（W）：爆炸击杀留痕（奇袭小爆炸也是 W 的爆炸）
		if enemy.is_dead and enemy.kill_credit() == owner:
			kills += 1
			enemy.set_meta(&"kill_by_explosion", true)
	W_BOX_EFFECTS.reward_explosion(owner, kills)
	var burst: Node2D = BURST_SCRIPT.new() as Node2D
	burst.set("radius", radius)
	get_parent().add_child(burst)
	burst.global_position = global_position
	queue_free()


## 测试与探针读取（爆炸是否已经结算过）。
func applied() -> bool:
	return _applied
