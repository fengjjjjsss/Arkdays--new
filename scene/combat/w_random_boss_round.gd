## ===== 妙妙枪红色Boss弹：继承原有像素弹绘制，扫掠只允许墙体和敌人 =====
extends "res://scene/combat/boss_bullet.gd"

var w_source: WeakRef = null

## 不登记敌方危险弹组，也不连接原版对玩家受伤回调。
func _ready() -> void:
	_life = max_lifetime
	collision_layer = 0
	collision_mask = 4
	body_entered.connect(_on_body_entered)

## 保留原版红弹速度和寿命，以连续射线防止高速越过敌人。
func _physics_process(delta: float) -> void:
	if _has_hit:
		return
	var next: Vector2 = global_position + direction * speed * delta
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, next, 1 | 4)
	query.hit_from_inside = true
	var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		global_position = hit["position"]
		var victim: Node2D = hit["collider"] as Node2D
		if victim is Enemy:
			_on_body_entered(victim)
		else:
			if victim != null and victim.has_method(&"receive_wreck_damage"):
				victim.call("receive_wreck_damage", damage, &"projectile", "support")
			queue_free()
		return
	global_position = next
	_life -= delta
	if _life <= 0.0:
		queue_free()

## 击杀归因真实发射者W，友军和队员均不触发伤害。
func _on_body_entered(body: Node2D) -> void:
	var enemy: Enemy = body as Enemy
	if _has_hit or enemy == null or enemy.is_dead:
		return
	_has_hit = true
	var shooter: Player = w_source.get_ref() as Player if w_source != null else null
	preload("res://scene/combat/w_box_effects.gd").hit_basic(self, enemy, shooter, damage, &"projectile")
	queue_free()
