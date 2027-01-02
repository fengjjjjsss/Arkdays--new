## ===== 德克萨斯定向小剑雨：在锁定点落下少量光剑，落完自行释放 =====
## 落点在施放瞬间锁定（不随目标或德克萨斯移动）；第一把剑落在锁定点正中，其余在半径内随机。
## 落剑预警、下落、命中半径、法伤与眩晕都沿用大剑雨（operator_boss_field.gd 的同一结算），
## 显示复用 OperatorBossFx 的剑雨领域与地面底色，范围即判定范围。
extends Node2D

const FIELD_SCRIPT: Script = preload("res://scene/chapter5/operator_boss_field.gd")
const BOSS_AURAS: Script = preload("res://scene/chapter5/chapter5_boss_auras.gd")
const IMPACT_SECONDS: float = 0.15 ## 落点闪光保留时长（纯显示）。
const SWORD_GAP: float = 0.08 ## 相邻两把剑的生成间隔，错峰落下。

var radius: float = 24.0
var sword_count: int = 4
var warning: float = 0.45
var fall: float = 0.25
var hit_radius: float = 10.0
var sword_damage: float = 1.0
var sword_stun: float = 0.5
var hit_lockout: float = 0.6
var source_ref: WeakRef = null ## 德克萨斯；落地时仍存活才叠加法伤光环。
var swords: Array[Dictionary] = [] ## {offset, age, landed}，与大剑雨同结构，供特效读取。
var swords_spawned: int = 0
var swords_landed: int = 0
var sword_hits: int = 0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _clock: float = 0.0
var _lockouts: Dictionary = {} ## 单位实例ID → 剩余锁定秒数。
var _fx: OperatorBossFx = null
var _fill_fx: OperatorBossFx = null
var _closing: bool = false

## 入树后挂上剑雨显示（与大剑雨同一画法）。
func _ready() -> void:
	rng.randomize()
	_fx = OperatorBossFx.attach(self, &"sword_field", Vector2.ZERO, &"over", self)
	_fill_fx = OperatorBossFx.attach(self, &"sword_fill", Vector2.ZERO, &"ground", self)

## 错峰生成 → 预警 → 下落 → 落地结算；全部落完后收拢释放。
func _physics_process(delta: float) -> void:
	_clock += delta
	for key: Variant in _lockouts.keys():
		_lockouts[key] = float(_lockouts[key]) - delta
		if float(_lockouts[key]) <= 0.0:
			_lockouts.erase(key)
	var land_time: float = warning + fall
	var kept: Array[Dictionary] = []
	for sword: Dictionary in swords:
		sword["age"] = float(sword["age"]) + delta
		if not bool(sword["landed"]) and float(sword["age"]) >= land_time:
			sword["landed"] = true
			swords_landed += 1
			_resolve_sword(global_position + (sword["offset"] as Vector2))
		if float(sword["age"]) < land_time + IMPACT_SECONDS:
			kept.append(sword)
	swords = kept
	while swords_spawned < sword_count and _clock >= float(swords_spawned) * SWORD_GAP:
		var offset: Vector2 = Vector2.ZERO
		if swords_spawned > 0:
			offset = Vector2.from_angle(rng.randf() * TAU) * radius * sqrt(rng.randf())
		swords.append({"offset": offset, "age": 0.0, "landed": false})
		swords_spawned += 1
	if swords_spawned >= sword_count and swords.is_empty():
		_close()

## 单剑：落点半径内每名我方单位法伤+眩晕，同一单位受锁定间隔限制。
func _resolve_sword(point: Vector2) -> void:
	var source: Node = source_ref.get_ref() as Node if source_ref != null else null
	if is_instance_valid(source) and source.get("tactics") != null and source.get("is_dead") != true:
		source.get("tactics").call("leave_sword", point)
	var bonus: float = BOSS_AURAS.damage_bonus(source, &"spell") if is_instance_valid(source) and source.get("is_dead") != true else 0.0
	for node: Node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"chapter4_support"):
		if not FIELD_SCRIPT.can_strike(node) or (node as Node2D).global_position.distance_to(point) > hit_radius:
			continue
		var key: int = node.get_instance_id()
		if _lockouts.has(key):
			continue
		_lockouts[key] = hit_lockout
		sword_hits += 1
		FIELD_SCRIPT.strike(node, sword_damage + bonus, sword_stun, source if is_instance_valid(source) else null)

## 收拢显示后释放；收拢期间显示仍跟随本节点。
func _close() -> void:
	if _closing:
		return
	_closing = true
	set_physics_process(false)
	if _fx != null and is_instance_valid(_fx):
		_fx.finish()
	if _fill_fx != null and is_instance_valid(_fill_fx):
		_fill_fx.finish()
	var timer: SceneTreeTimer = get_tree().create_timer(OperatorBossFx.CLOSE_SECONDS, false)
	timer.timeout.connect(queue_free)
