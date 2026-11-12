## ===== 艾雅法拉大火球留下的燃烧领域：与爆炸范围等大，持续3秒 =====
## 领域每秒结算一跳：此刻站在范围内的每名受击方单位受一次法术伤害（经各自法抗）。
## 受击方随大火球：艾雅法拉的烧我方，火山灰（C069）的烧敌方。
## 领域不随施法者存亡消失；所在房间释放时随之释放。地面底色复用干员Boss领域画法（火色）。
extends Node2D

const FIREBALL_PATH: String = "res://scene/chapter5/operator_big_fireball.gd" ## 受击方筛选与敌方结算（运行时加载，避免与大火球互相预载）。
const TICK_SECONDS: float = 1.0 ## 跳伤间隔。
const EPSILON: float = 0.0001
const FIRE_CORE: Color = Color(1.0, 0.95, 0.65)
const FIRE_MID: Color = Color(1.0, 0.6, 0.16)
const FIRE_DEEP: Color = Color(0.82, 0.2, 0.08)

var radius: float = 28.0 ## 范围即判定半径。
var duration: float = 3.0
var tick_damage: float = 0.5 ## 每跳法术伤害（结算前原值）。
var target_team: StringName = &"player" ## 受击阵营，同大火球。
var source_ref: WeakRef = null ## 我方发射时的伤害归属。
var ticks: int = 0 ## 已结算跳数（测试读取）。
var tick_hits: int = 0 ## 累计命中单位次数（测试读取）。
var _clock: float = 0.0
var _next_tick: float = TICK_SECONDS
var _fill_fx: OperatorBossFx = null
var _closing: bool = false

## 入树后铺火色地面底色。
func _ready() -> void:
	_fill_fx = OperatorBossFx.attach(self, &"fire_fill", Vector2.ZERO, &"ground", self)

## 每秒一跳；到时收拢释放。
func _physics_process(delta: float) -> void:
	if _closing:
		return
	_clock += delta
	while _clock >= _next_tick - EPSILON and _next_tick <= duration + EPSILON:
		_next_tick += TICK_SECONDS
		_tick()
	if _clock >= duration - EPSILON:
		_close()
		return
	queue_redraw()

## 一跳：范围内存活的受击方单位各受一次法术伤害。
func _tick() -> void:
	ticks += 1
	var source: Node = source_ref.get_ref() as Node if source_ref != null else null
	var fireball: Script = load(FIREBALL_PATH) as Script
	for node: Node in fireball.call("targets_of", get_tree(), target_team):
		if not _alive(node) or (node as Node2D).global_position.distance_to(global_position) > radius:
			continue
		tick_hits += 1
		if target_team == &"enemy":
			fireball.call("strike_enemy", node, tick_damage, source)
		elif node.has_method("take_unit_damage"):
			node.call("take_unit_damage", tick_damage, &"spell", "enemy")
		elif node.has_method("receive_attack"):
			node.call("receive_attack", tick_damage, &"spell", null)
		elif node.has_method("take_damage"):
			node.call("take_damage", tick_damage, &"spell")

## 存活、未倒地的二维单位。
func _alive(node: Variant) -> bool:
	if not is_instance_valid(node) or not node is Node2D:
		return false
	var unit: Node2D = node as Node2D
	if not unit.is_inside_tree() or unit.is_queued_for_deletion() or unit.get("is_dead") == true or unit.get("is_downed") == true:
		return false
	return unit.get("current_hp") == null or float(unit.get("current_hp")) > 0.0

## 收拢底色后释放。
func _close() -> void:
	if _closing:
		return
	_closing = true
	if _fill_fx != null and is_instance_valid(_fill_fx):
		_fill_fx.finish()
	queue_redraw()
	var timer: SceneTreeTimer = get_tree().create_timer(OperatorBossFx.CLOSE_SECONDS, false)
	timer.timeout.connect(queue_free)

## 范围内跳动的火苗（底色由特效层绘制）。
func _draw() -> void:
	if _closing:
		return
	for flame: int in range(10):
		var seed_value: float = float(flame) * 2.399
		var ring: float = radius * (0.2 + 0.75 * fmod(seed_value * 0.37, 1.0))
		var point: Vector2 = Vector2(cos(seed_value), sin(seed_value) * 0.8) * ring
		var phase: float = fmod(_clock * 2.5 + float(flame) * 0.31, 1.0)
		var color: Color = FIRE_CORE if phase < 0.3 else FIRE_MID if phase < 0.7 else FIRE_DEEP
		draw_rect(Rect2((point + Vector2(0.0, -phase * 5.0)).floor(), Vector2.ONE), color)
		draw_rect(Rect2((point + Vector2(0.0, 1.0 - phase * 5.0)).floor(), Vector2.ONE), FIRE_DEEP)
