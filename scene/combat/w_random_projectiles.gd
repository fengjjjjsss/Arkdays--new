## ===== 妙妙枪：每次独立等概率抽取现有弹体，友方归因和碰撞统一安全配置 =====
extends RefCounted

const KINDS: Array[String] = ["bullet", "ranged", "reunion_spell", "sarkaz_arrow", "sarkaz_spell", "skull_round", "drone_round", "weilong_round", "boss_round", "grenade", "spell_grenade", "sky_grenade", "mortar", "drone_bomb", "vehicle_shell", "crossbow", "sniper", "car_bullet", "originium_spell", "c4_weilong", "operator_sniper", "fireball", "windball", "spell_windball", "dragon", "shield"]

## 基础值取投射物原型；出手方的成长与临时攻击力在构造时统一相加。
const BASE_DAMAGE: Dictionary = {
	"bullet": 1.0, "ranged": 0.5, "reunion_spell": 0.5, "sarkaz_arrow": 1.0,
	"sarkaz_spell": 1.0, "skull_round": 1.0, "drone_round": 1.0, "weilong_round": 1.0,
	"boss_round": 0.5, "grenade": 4.0, "spell_grenade": 4.0, "sky_grenade": 4.0,
	"mortar": 2.0, "drone_bomb": 2.0, "vehicle_shell": 2.5, "crossbow": 1.5,
	"sniper": 1.5, "car_bullet": 1.0, "originium_spell": 1.5, "c4_weilong": 1.0,
	"operator_sniper": 1.5, "fireball": 1.5, "windball": 1.0, "spell_windball": 1.5,
}

## 返回独立副本，避免外部修改正式抽样池。
static func kinds() -> Array[String]:
	return KINDS.duplicate()

## 每次独立掷骰，允许连续抽到同一种；不以轮转或有限洗牌伪装随机。
static func fire(source: Player, direction: Vector2, damage_bonus: float, muzzle_distance: float = 10.0) -> Node2D:
	if not is_instance_valid(source) or not source.is_inside_tree() or direction.is_zero_approx():
		return null
	var parent: Node = source.get_tree().current_scene
	if parent == null:
		return null
	var kind: String = KINDS[randi_range(0, KINDS.size() - 1)]
	var projectile: Node2D = create(kind, source, direction, damage_bonus)
	if projectile == null:
		return null
	var muzzle: Vector2 = source.global_position + direction.normalized() * muzzle_distance
	if projectile.has_meta(&"w_arc"):
		projectile.set("start", muzzle)
		projectile.set("landing", source.global_position + direction.normalized() * 140.0)
	parent.add_child(projectile)
	if projectile is Bullet:
		(projectile as Bullet).launch_from(source.global_position, muzzle)
	elif kind in ["dragon", "shield"]:
		pass ## 入树时由弹体初始化自己的方向和轨迹。
	elif projectile.has_meta(&"w_arc"):
		projectile.global_position = projectile.get("landing")
	elif kind == "sky_grenade":
		projectile.global_position = source.global_position + direction.normalized() * 140.0
	else:
		projectile.global_position = muzzle
	projectile.remove_from_group(&"enemy_bullet")
	projectile.remove_from_group(&"boss_bullet")
	projectile.add_to_group(&"w_random_projectile")
	return projectile

## 构造真实弹体；仅原版敌方专属的红弹和曲射炮使用继承适配，保留原画面及飞行行为。
static func create(kind: String, source: Player, direction: Vector2, damage_bonus: float) -> Node2D:
	if not KINDS.has(kind) or direction.is_zero_approx():
		return null
	var projectile: Node2D = null
	var aim: Vector2 = direction.normalized()
	if kind in ["dragon", "shield"]:
		projectile = (load("res://scene/chapter4/chapter4_boss_effect.gd") as Script).new() as Node2D
		projectile.call("configure_friendly", source, kind, aim, damage_bonus)
		return _tag(projectile, kind)
	var damage: float = float(BASE_DAMAGE[kind]) + damage_bonus
	if kind == "bullet":
		var bullet: Bullet = (load("res://scene/bullet.tscn") as PackedScene).instantiate() as Bullet
		bullet.damage = damage
		bullet.set_damage_source(source)
		bullet.setup(aim)
		return _tag(bullet, kind)
	if kind in ["grenade", "spell_grenade", "sky_grenade"]:
		projectile = (load("res://scene/effects/skull_grenade.gd") as Script).new() as Node2D
		projectile.set("source", source)
		projectile.set("damage", damage)
		projectile.set("direction", aim)
		projectile.set("damage_kind", &"spell" if kind == "spell_grenade" else &"explosion")
		projectile.set("from_sky", kind == "sky_grenade")
		return _tag(projectile, kind)
	if kind in ["mortar", "drone_bomb", "vehicle_shell"]:
		projectile = (load("res://scene/combat/w_random_shell.gd") as Script).new() as Node2D
		projectile.set("w_source", weakref(source) if is_instance_valid(source) else null)
		projectile.set("damage", damage)
		projectile.set("attacker_team", "support")
		projectile.set("vehicle_shell", kind == "vehicle_shell")
		projectile.set("duration", 0.6 if kind == "drone_bomb" else 1.25)
		projectile.set_meta(&"w_arc", true)
		return _tag(projectile, kind)
	if kind == "boss_round":
		projectile = (load("res://scene/combat/w_random_boss_round.gd") as Script).new() as Node2D
		projectile.set("w_source", weakref(source) if is_instance_valid(source) else null)
		projectile.call("setup", aim, damage)
		return _tag(projectile, kind)
	var bullet: RangedBullet = null
	if kind.begins_with("operator_") or kind in ["fireball", "windball", "spell_windball"]:
		bullet = (load("res://scene/chapter5/operator_boss_projectile.gd") as Script).new() as RangedBullet
		bullet.speed = 140.0 if kind == "operator_sniper" else 110.0 if kind == "fireball" else 100.0
		bullet.call("configure", &"sniper" if kind == "operator_sniper" else &"fire" if kind == "fireball" else &"wind", 1.5 if kind == "operator_sniper" else 4.0, 200.0)
		bullet.damage_kind = &"spell" if kind in ["fireball", "spell_windball"] else &"projectile"
	elif kind in ["crossbow", "sniper", "car_bullet", "originium_spell", "c4_weilong"]:
		bullet = (load("res://scene/chapter4/chapter4_projectile.gd") as Script).new() as RangedBullet
		bullet.set("attacker_team", "support")
		bullet.set("size_multiplier", 0.5)
		bullet.speed = 115.0 if kind == "c4_weilong" else 160.0
		bullet.max_lifetime = 2.8
		if kind == "c4_weilong":
			bullet.configure_pixel_visual(Color(0.95, 0.69, 0.38), true)
		else:
			var art: String = "spell" if kind == "originium_spell" else kind
			bullet.set("artwork", load("res://resources/texture/floor4/projectiles/%s.png" % art))
			bullet.set("art_scale", 3.0 if kind == "crossbow" else 2.0)
		bullet.damage_kind = &"spell" if kind == "originium_spell" else &"projectile"
	else:
		bullet = (load("res://scene/ranged_bullet.tscn") as PackedScene).instantiate() as RangedBullet
		var visuals: Dictionary = {"reunion_spell":Color(0.7, 0.25, 1.0), "sarkaz_arrow":Color(0.78, 0.45, 0.08), "sarkaz_spell":Color(0.9, 0.83, 0.49), "skull_round":Color(1.0, 0.45, 0.2), "drone_round":Color(0.95, 0.69, 0.38), "weilong_round":Color(0.8, 0.27, 0.08)}
		if visuals.has(kind):
			bullet.configure_pixel_visual(visuals[kind], kind not in ["reunion_spell", "sarkaz_spell"])
		bullet.speed = 60.0 if kind == "ranged" else 115.0 if kind == "weilong_round" else 95.0 if kind == "drone_round" else 132.0
		bullet.max_lifetime = 1.25 if kind == "ranged" else 3.0
		bullet.damage_kind = &"spell" if kind in ["reunion_spell", "sarkaz_spell"] else &"projectile"
	bullet.setup(aim, damage)
	bullet.reflected = true
	bullet.reflect_source = source
	bullet.reflect_damage = damage
	bullet.collision_mask = 4
	return _tag(bullet, kind)

## 每发记录实际类型，供回归、清场与调试读取，不改变掉落或角色效果。
static func _tag(projectile: Node2D, kind: String) -> Node2D:
	projectile.set_meta(&"w_random_kind", kind)
	projectile.set_meta(&"w_basic_projectile", true)
	return projectile
