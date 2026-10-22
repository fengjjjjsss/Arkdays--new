extends Pickup

## ===== 训练道具向最近存活成员滑行，避免总朝W偏转 =====
## 复用原道具寿命、碰撞、图标与墙体截停。
func _slide_toward_player() -> void:
	var target: Node2D = null
	var distance: float = INF
	for member: Node in get_tree().get_nodes_in_group(&"squad_member"):
		if member.get("is_downed"):
			continue
		var actor: Node2D = member as Node2D
		var value: float = global_position.distance_to(actor.global_position)
		if value < distance:
			distance = value
			target = actor
	if target == null or distance <= 8.0:
		return
	var direction: Vector2 = global_position.direction_to(target.global_position)
	var length_value: float = minf(24.0, distance - 6.0)
	var point: Vector2 = _clamp_slide_to_wall(global_position + direction * length_value, direction)
	var tween: Tween = create_tween()
	tween.tween_property(self, "global_position", point, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
