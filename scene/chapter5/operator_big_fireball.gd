## ===== 艾雅法拉大火球：慢速飞行，靠近受击方单位、撞上障碍或飞到射程尽头时爆炸 =====
## 爆炸对半径内（墙体遮挡）的每名受击方单位结算一次法术伤害并附加法抗降低，
## 并在原地留下与爆炸范围等大的燃烧领域（operator_burn_field.gd）。
## 不是普通弹体：不进实体弹的反射/拦截流程，飞行与爆炸都由本节点逐物理帧推进。
## 受击方默认是我方（艾雅法拉）；藏品火山灰（C069）由主控发射，target_team=enemy 只命中敌方，
## 伤害归属发射者但不算队伍攻击事件（不再触发命中类藏品）。
extends Node2D

const PROJECTILE: Script = preload("res://scene/chapter5/operator_boss_projectile.gd")
const AFFLICTIONS: Script = preload("res://scene/chapter5/operator_afflictions.gd")
const BURN_FIELD: Script = preload("res://scene/chapter5/operator_burn_field.gd")
const EXPLOSION_FRAMES: SpriteFrames = preload("res://resources/animation/fx/explosion_frames.tres")
const OBSTACLE_MASK: int = 1 | 16 ## 墙体与持久残骸。
const FIRE_CORE: Color = Color(1.0, 0.95, 0.65)
const FIRE_MID: Color = Color(1.0, 0.6, 0.16)
const FIRE_DEEP: Color = Color(0.82, 0.2, 0.08)

var target_team: StringName = &"player" ## 受击阵营：player=我方队员与支援，enemy=敌方单位。
var direction: Vector2 = Vector2.RIGHT
var speed: float = 80.0
var max_distance: float = 200.0
var radius: float = 7.0 ## 球体显示半径。
var fuse_radius: float = 12.0 ## 受击方单位进入此距离即引爆。
var blast_radius: float = 28.0
var damage: float = 2.5
var damage_kind: StringName = &"spell"
var burn_seconds: float = 3.0 ## 燃烧领域持续时间。
var burn_damage: float = 0.5 ## 燃烧领域每秒一跳的法术伤害。
var resist_amount: float = 0.5
var resist_seconds: float = 3.0
var source_ref: WeakRef = null ## 发射者：艾雅法拉（存活时伤害经其光环结算）或持有火山灰的主控。
var room_ref: WeakRef = null ## 状态随房间撤销。
var traveled: float = 0.0
var exploded: bool = false
var hits: int = 0 ## 爆炸实际命中单位数（测试读取）。
var _age: float = 0.0

## 逐帧前进：先查障碍，再查近炸，最后查射程。
func _physics_process(delta: float) -> void:
	if exploded:
		return
	_age += delta
	var step: float = minf(speed * delta, maxf(0.0, max_distance - traveled))
	var from: Vector2 = global_position
	var to: Vector2 = from + direction * step
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from, to, OBSTACLE_MASK)
	var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		global_position = (hit["position"] as Vector2) - direction
		explode()
		return
	global_position = to
	traveled += step
	for node: Node in _targets():
		if (node as Node2D).global_position.distance_to(global_position) <= fuse_radius:
			explode()
			return
	if traveled >= max_distance - 0.001:
		explode()
		return
	queue_redraw()

## 存活、未倒地的受击方单位：我方为队员与支援兵，敌方为敌人组内的敌对单位。
func _targets() -> Array[Node]:
	return targets_of(get_tree(), target_team)

## 受击方单位表（燃烧领域共用）。
static func targets_of(tree: SceneTree, team: StringName) -> Array[Node]:
	var result: Array[Node] = []
	var pool: Array[Node] = tree.get_nodes_in_group(&"enemy") if team == &"enemy" else tree.get_nodes_in_group(&"player") + tree.get_nodes_in_group(&"chapter4_support")
	for node: Node in pool:
		if not is_instance_valid(node) or not node is Node2D or not node.is_inside_tree() or node.is_queued_for_deletion():
			continue
		if team == &"enemy" and node.get("team") != null and str(node.get("team")) != "enemy":
			continue
		if node.get("is_dead") == true or node.get("is_downed") == true:
			continue
		if node.get("current_hp") != null and float(node.get("current_hp")) <= 0.0:
			continue
		result.append(node)
	return result

## 爆炸：半径内有视线的单位各结算一次伤害，未受保护者附加法抗降低；原地留下燃烧领域。
func explode() -> void:
	if exploded:
		return
	exploded = true
	var source: Node = source_ref.get_ref() as Node if source_ref != null else null
	var room: Node = room_ref.get_ref() as Node if room_ref != null else null
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var kills: int = 0
	for node: Node in _targets():
		var point: Vector2 = (node as Node2D).global_position
		if point.distance_to(global_position) > blast_radius:
			continue
		if not space.intersect_ray(PhysicsRayQueryParameters2D.create(global_position, point, 1)).is_empty():
			continue
		hits += 1
		var shielded: bool = AFFLICTIONS.shielded(node)
		if target_team == &"enemy":
			strike_enemy(node, damage, source)
			if node is Enemy:
				(load("res://scene/combat/w_box_effects.gd") as Script).soul_hit(node, source if source is Player else null)
			if node.get("is_dead") == true and node.has_method("kill_credit") and node.call("kill_credit") == source:
				kills += 1
		elif is_instance_valid(source) and source.has_method("_hit_unit") and source.get("is_dead") != true:
			source.call("_hit_unit", node, damage, damage_kind)
		elif node.has_method("take_unit_damage"):
			node.call("take_unit_damage", damage, damage_kind, "enemy")
		elif node.has_method("receive_attack"):
			node.call("receive_attack", damage, damage_kind, null)
		if shielded:
			continue
		AFFLICTIONS.apply_resist_down(node, resist_seconds, resist_amount, room)
	if kills > 0 and is_instance_valid(source):
		(load("res://scene/combat/w_box_effects.gd") as Script).reward_explosion(source, kills)
	_leave_burn_field()
	_play_blast()
	queue_free()

## 我方发射时对一名敌方单位结算法术伤害：归属发射者以计击杀，抑制命中类藏品联动。
static func strike_enemy(node: Node, amount: float, source: Node) -> void:
	if not node.has_method("take_spell_damage"):
		return
	CollectibleCombat.begin_suppressed()
	node.call("take_spell_damage", amount, source if source is Player else null)
	CollectibleCombat.end_suppressed()

## 原地留下与爆炸范围等大的燃烧领域。
func _leave_burn_field() -> void:
	var parent: Node = get_parent()
	if parent == null or burn_seconds <= 0.0 or burn_damage <= 0.0:
		return
	var burn: Node2D = BURN_FIELD.new() as Node2D
	burn.set("radius", blast_radius)
	burn.set("duration", burn_seconds)
	burn.set("tick_damage", burn_damage)
	burn.set("target_team", target_team)
	burn.set("source_ref", source_ref)
	burn.position = position
	parent.add_child(burn)

## 法术爆炸：爆炸帧动画放大到爆炸半径，叠一圈火焰星芒。
func _play_blast() -> void:
	var parent: Node = get_parent()
	if parent == null:
		return
	var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
	sprite.sprite_frames = EXPLOSION_FRAMES
	sprite.scale = Vector2.ONE * 1.8
	sprite.z_index = 5
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.modulate = Color(1.0, 0.82, 0.6)
	parent.add_child(sprite)
	sprite.global_position = global_position
	sprite.play(&"explode")
	sprite.animation_finished.connect(sprite.queue_free)
	for index: int in range(6):
		OperatorBossFx.burst(parent, &"hit_fire", global_position + Vector2.from_angle(TAU * float(index) / 6.0) * blast_radius * 0.5, Vector2.from_angle(TAU * float(index) / 6.0), 0.18)

## 大火球：放大的燃烧球体 + 身后闪烁火舌。
func _draw() -> void:
	var r: int = int(ceilf(radius))
	draw_texture(PROJECTILE._body_texture(&"fire", radius), Vector2(-r, -r))
	var back: Vector2 = -direction
	var side: Vector2 = direction.orthogonal()
	for tongue: int in range(7):
		var flicker: float = sin(_age * 26.0 + float(tongue) * 1.3) * 1.5
		var length: float = radius + 2.0 + float(tongue % 3) * 2.5 + flicker
		var point: Vector2 = back * length + side * (float(tongue) - 3.0) * 1.8
		draw_rect(Rect2(point.round(), Vector2(2, 2)), FIRE_MID if tongue % 2 == 0 else FIRE_DEEP)
	draw_rect(Rect2((back * (radius + 9.0) + side * sin(_age * 17.0) * 4.0).round(), Vector2.ONE), FIRE_CORE)
