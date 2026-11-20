## ===== 妙妙枪曲射适配：复用现有炮弹绘制，只替换敌方来源约束和伤害归因 =====
extends "res://scene/chapter4/chapter4_shell.gd"

const W_BOX_EFFECTS: Script = preload("res://scene/combat/w_box_effects.gd")

var w_source: WeakRef = null

## W不是Enemy，不能写原炮弹强类型source；发射后亦不随W倒地取消。
func _ready() -> void:
	blast_radius *= CollectibleCatalog.explosion_radius_scale()
	global_position = landing
	z_index = 7
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

## 保留曲射飞行与落点锁定，不执行原版敌方来源存活检查。
func _physics_process(delta: float) -> void:
	_elapsed += delta
	queue_redraw()
	if _elapsed >= duration:
		_detonate()

## 只伤敌并归因W，墙体遮挡沿用炮弹规则，残骸按友方命中处理。
func _detonate() -> void:
	if is_queued_for_deletion():
		return
	var shooter: Player = w_source.get_ref() as Player if w_source != null else null
	var kills: int = 0
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or global_position.distance_to(enemy.global_position) > blast_radius:
			continue
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, enemy.global_position, 1)
		if get_world_2d().direct_space_state.intersect_ray(query).is_empty():
			W_BOX_EFFECTS.hit_basic(self, enemy, shooter, damage, &"explosion", W_BOX_EFFECTS.blast_defense_scale(shooter, enemy))
			W_BOX_EFFECTS.soul_hit(enemy, shooter)
			if enemy.is_dead and enemy.kill_credit() == shooter:
				kills += 1
	W_BOX_EFFECTS.reward_explosion(shooter, kills)
	for node: Node in get_tree().get_nodes_in_group(&"chapter5_wreck"):
		if node.has_method(&"surface_distance") and float(node.call("surface_distance", global_position)) <= blast_radius:
			node.call("receive_wreck_damage", damage, &"explosion", "support")
	var preset: PixelFxPreset = PixelFx.EXPLOSION_SMALL
	AudioManager.play_sfx(preset.sound, preset.sound_db)
	queue_free()
