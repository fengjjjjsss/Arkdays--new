## ===== 视野外指示：敌人与已开启出口在屏幕边缘显示扁三角箭头 =====
## 挂在小队HUD画布下；每帧把世界坐标换算到屏幕，只指示画面外的目标。
## 敌人按方向分桶、同方向优先Boss、精英，再比较距离，避免边缘堆成一排；出口单独绘制并带呼吸。
extends Control

## ===== 尺寸与配色 =====
const EDGE_MARGIN: float = 10.0 ## 箭头中心距屏幕边缘的内缩距离。
const ONSCREEN_MARGIN: float = 4.0 ## 目标进入画面内该距离即不再指示。
const ENEMY_SIZE: Vector2 = Vector2(11.0, 5.0) ## 敌人箭头：底边宽 × 高（扁三角）。
const EXIT_SIZE: Vector2 = Vector2(20.0, 8.0) ## 出口箭头略大，清场后便于找路。
const ENEMY_COLOR: Color = Color(1.0, 0.36, 0.3, 0.85) ## 敌人箭头填充色。
const EXIT_COLOR: Color = Color(0.72, 1.0, 0.9, 0.95) ## 出口箭头填充色，与出口荧光同色系。
const OUTLINE_COLOR: Color = Color(0.05, 0.04, 0.06, 0.85) ## 深色描边，保证亮地面上可读。
const ALERT_SIZE: Vector2 = Vector2(30.0, 13.0) ## 警报箭头：掳走米莎的队长，放大显示。
const ALERT_COLOR: Color = Color(1.0, 0.2, 0.16, 1.0) ## 警报箭头填充色。
const ALERT_FLASH_PERIOD: float = 0.4 ## 警报箭头闪烁周期（秒）。
const ENEMY_BUCKETS: int = 32 ## 敌人方向分桶数。
const EXIT_PULSE_PERIOD: float = 1.6 ## 出口箭头呼吸周期（秒），与出口荧光一致。

## ===== 状态 =====
var squad_manager: Node = null ## 所属小队；剧情演出期间隐藏箭头。
var marks: Array[Dictionary] = [] ## 本帧箭头：{"position": 屏幕点, "direction": 单位方向, "exit": 是否出口}。
var _time: float = 0.0 ## 出口呼吸计时。

## 铺满画面且不拦截鼠标。
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)

## 每帧重算画面外目标并重绘。
func _process(delta: float) -> void:
	_time = fmod(_time + delta, EXIT_PULSE_PERIOD * 100.0)
	refresh()
	queue_redraw()

## 收集画面外的敌人与已开启出口；测试可直接调用。
func refresh() -> void:
	marks.clear()
	if _suppressed():
		return
	var viewport_size: Vector2 = get_viewport_rect().size
	var to_screen: Transform2D = get_viewport().get_canvas_transform()
	var screen: Rect2 = Rect2(Vector2.ZERO, viewport_size).grow(-ONSCREEN_MARGIN)
	var center: Vector2 = viewport_size * 0.5
	## 方向桶 → {"distance": 距屏幕中心平方距离, "offset": 屏幕偏移}
	var nearest: Dictionary = {}
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Node2D = node as Node2D
		if enemy == null or not enemy.is_visible_in_tree() or enemy.get("is_dead") == true or enemy.is_in_group(&"offscreen_alert") or enemy.is_in_group(&"battle_warning"):
			continue
		if enemy.has_method("is_stealthed") and bool(enemy.call("is_stealthed")):
			continue
		var point: Vector2 = to_screen * enemy.global_position
		if screen.has_point(point):
			continue
		var offset: Vector2 = point - center
		var bucket: int = int(floorf(fposmod(offset.angle(), TAU) / TAU * float(ENEMY_BUCKETS))) % ENEMY_BUCKETS
		var distance: float = offset.length_squared()
		var config: EnemyConfig = enemy.get("config") as EnemyConfig
		var boss: bool = enemy.has_method("receive_boss_damage") or (config != null and config.enemy_type == EnemyConfig.EnemyType.BOSS)
		var rank: int = 2 if boss else (1 if enemy.get("is_elite") == true else 0)
		var prior: Dictionary = nearest.get(bucket, {})
		if prior.is_empty() or rank > int(prior.rank) or (rank == int(prior.rank) and distance < float(prior.distance)):
			nearest[bucket] = {"distance": distance, "offset": offset, "rank": rank}
	for target: Dictionary in nearest.values():
		var mark: Dictionary = _mark(center, viewport_size, target.offset, false)
		mark["rank"] = target.rank
		marks.append(mark)
	var warned: Dictionary = {}
	for node: Node in get_tree().get_nodes_in_group(&"offscreen_alert") + get_tree().get_nodes_in_group(&"battle_warning"):
		if warned.has(node):
			continue
		warned[node] = true
		var alert: Node2D = node as Node2D
		if alert == null or alert.is_queued_for_deletion() or alert.get("is_dead") == true:
			continue
		var alert_point: Vector2 = to_screen * alert.global_position
		if not screen.has_point(alert_point):
			var alert_mark: Dictionary = _mark(center, viewport_size, alert_point - center, false)
			alert_mark["alert"] = true
			marks.append(alert_mark)
	for node: Node in get_tree().get_nodes_in_group(&"level_gate"):
		var gate: Node2D = node as Node2D
		if gate == null or gate.get("gate_active") != true or not gate.is_visible_in_tree():
			continue
		var gate_point: Vector2 = to_screen * gate.global_position
		if screen.has_point(gate_point):
			continue
		marks.append(_mark(center, viewport_size, gate_point - center, true))

## 剧情演出或暂停时不显示。
func _suppressed() -> bool:
	if get_tree().paused:
		return true
	return is_instance_valid(squad_manager) and squad_manager.get("cinematic") == true

## 从屏幕中心沿目标方向投到内缩后的屏幕边框上，取整保持像素清晰。
func _mark(center: Vector2, viewport_size: Vector2, offset: Vector2, is_exit: bool) -> Dictionary:
	var direction: Vector2 = offset.normalized() if offset.length_squared() > 0.0001 else Vector2.RIGHT
	var half: Vector2 = viewport_size * 0.5 - Vector2(EDGE_MARGIN, EDGE_MARGIN)
	var reach: float = minf(half.x / maxf(absf(direction.x), 0.0001), half.y / maxf(absf(direction.y), 0.0001))
	return {"position": (center + direction * reach).round(), "direction": direction, "exit": is_exit}

## 扁三角：尖端指向目标，先画深色描边再填色。
func _draw() -> void:
	var pulse: float = 0.75 + 0.25 * sin(_time * TAU / EXIT_PULSE_PERIOD)
	for mark: Dictionary in marks:
		var is_exit: bool = bool(mark["exit"])
		var is_alert: bool = bool(mark.get("alert", false))
		var size: Vector2 = ALERT_SIZE if is_alert else EXIT_SIZE if is_exit else ENEMY_SIZE
		var rank: int = int(mark.get("rank", 0))
		if rank > 0:
			size = Vector2(16, 7) if rank == 1 else Vector2(20, 9)
		var direction: Vector2 = mark["direction"] as Vector2
		var side: Vector2 = direction.orthogonal()
		var center: Vector2 = mark["position"] as Vector2
		var tip: Vector2 = center + direction * size.y * 0.5
		var base: Vector2 = center - direction * size.y * 0.5
		var points: PackedVector2Array = PackedVector2Array([tip, base + side * size.x * 0.5, base - side * size.x * 0.5])
		var outline: PackedVector2Array = points.duplicate()
		outline.append(tip)
		draw_polyline(outline, OUTLINE_COLOR, 2.0)
		var fill: Color = ALERT_COLOR if is_alert else EXIT_COLOR if is_exit else ENEMY_COLOR
		## 精英双折角，Boss 在主箭头内侧再带一颗菱形。
		if rank > 0:
			fill = Color("#ffb44e") if rank == 1 else Color("#ff4765")
			var tail: Vector2 = base - direction * 4.0
			var chevron: PackedVector2Array = PackedVector2Array([tail + side * 6, base, tail - side * 6])
			draw_polyline(chevron, OUTLINE_COLOR, 4.0)
			draw_polyline(chevron, fill, 2.0)
			if rank == 2:
				var gem: Vector2 = tail - direction * 3
				draw_colored_polygon(PackedVector2Array([gem + direction * 4, gem + side * 4, gem - direction * 4, gem - side * 4]), OUTLINE_COLOR)
				draw_colored_polygon(PackedVector2Array([gem + direction * 3, gem + side * 3, gem - direction * 3, gem - side * 3]), Color("#fff0cc"))
		if is_exit:
			fill.a *= pulse
		if is_alert and fmod(_time, ALERT_FLASH_PERIOD) >= ALERT_FLASH_PERIOD * 0.5:
			fill = Color(1.0, 0.92, 0.7, 1.0)
		draw_colored_polygon(points, fill)
