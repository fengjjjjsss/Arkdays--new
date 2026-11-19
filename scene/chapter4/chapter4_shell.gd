## ===== Reuse chapter-three warned arc; vehicle shells use recolored Pierce artwork =====
extends "res://scene/chapter3/chapter3_mortar_shell.gd"

var boss_controller_ref: WeakRef = null ## 落地时读取陈光环，离场即失效。
var attacker_team: String = "enemy" ## Both factions use the same cover and blast rules.
var vehicle_shell: bool = true ## Weilong retains its chapter-three projectile appearance.
const SHELL_ART: Texture2D = preload("res://resources/texture/floor4/projectiles/shell.png")

## Keep existing ground warning and replace only the vehicle's airborne shell silhouette.
func _draw() -> void:
	if not vehicle_shell:
		super._draw()
		return
	var progress: float = clampf(_elapsed / duration, 0.0, 1.0)
	draw_circle(Vector2.ZERO, blast_radius, Color(1, 0.28, 0.1, 0.12))
	draw_arc(Vector2.ZERO, blast_radius, 0, TAU, 40, Color(1, 0.43, 0.18, 0.85), 1)
	var point: Vector2 = start.lerp(landing, progress) - landing - Vector2(0, sin(progress * PI) * 66)
	draw_set_transform(point.round(), PI, Vector2.ONE * 0.75)
	draw_texture(SHELL_ART, -SHELL_ART.get_size() * 0.5)
	draw_set_transform(Vector2.ZERO)

## Apply a single faction-aware blast; walls still block damage.
func _detonate() -> void:
	if is_queued_for_deletion():
		return
	var battle: Node = boss_controller_ref.get_ref() as Node if boss_controller_ref != null else null
	var blast_damage: float = damage + (float(battle.call("boss_damage_bonus", null)) if attacker_team == "enemy" and is_instance_valid(battle) else 0.0)
	if attacker_team == "enemy" and damage > 0.0:
		blast_damage += preload("res://scene/chapter5/chapter5_boss_auras.gd").damage_bonus(source if is_instance_valid(source) else self, &"explosion")
	## 友方炮弹保留曲射与落点判定，只播放爆炸声音，省去火球、烟与碎屑。
	if attacker_team == "enemy":
		PixelFx.explosion(get_parent(), global_position, blast_radius)
	else:
		var preset: PixelFxPreset = PixelFx.EXPLOSION_LARGE if blast_radius >= PixelFx.LARGE_EXPLOSION_RADIUS else PixelFx.EXPLOSION_SMALL
		AudioManager.play_sfx(preset.sound, preset.sound_db)
	var candidates: Array[Node] = get_tree().get_nodes_in_group(&"player")
	candidates.append_array(get_tree().get_nodes_in_group(&"chapter4_support" if attacker_team == "enemy" else &"enemy"))
	for candidate: Node in candidates:
		var actor: Node2D = candidate as Node2D
		if actor == null or global_position.distance_to(actor.global_position) > blast_radius:
			continue
		if actor.get("is_dead") == true or actor.get("is_downed") == true:
			continue
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, actor.global_position, 1)
		if not get_world_2d().direct_space_state.intersect_ray(query).is_empty():
			continue
		if actor is Player and attacker_team == "enemy":
			actor.receive_attack(blast_damage, &"explosion", source)
		elif actor.has_method("take_unit_damage"):
			actor.take_unit_damage(blast_damage, &"explosion", attacker_team)
		elif actor is Enemy and attacker_team != "enemy":
			actor._take_damage(blast_damage, null, &"explosion")
	## 第五层：高弧炮弹越过低掩体，落点爆炸双方同规则伤到半径内残骸（按残骸表面距离）。
	for node: Node in get_tree().get_nodes_in_group(&"chapter5_wreck"):
		if node.has_method(&"surface_distance") and float(node.call("surface_distance", global_position)) <= blast_radius:
			node.call(&"receive_wreck_damage", blast_damage, &"explosion", attacker_team)
	queue_free()

## 落点预警按发射阵营收窄：我方炮弹（attacker_team 非 enemy）恒返回 0，托管不该躲自己人的爆炸；
## 敌方炮弹沿用第三章的落点、剩余飞行时间与墙体遮挡判据。
func ai_danger_at(point: Vector2, motion: Vector2 = Vector2.ZERO, horizon: float = 0.8) -> float:
	if attacker_team != "enemy":
		return 0.0
	return super.ai_danger_at(point, motion, horizon)
