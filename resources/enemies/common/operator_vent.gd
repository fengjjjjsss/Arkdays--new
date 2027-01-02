## ===== 地质勘探火山口：受击复用 Enemy，独立耐久，不阻路、不触发击杀或掉落 =====
extends Enemy

var shot_left: float = 4.0 ## 施法者统一驱动，晕眩和暂停时不会补发。
var glowing: bool = false ## 喷发蓄力标记。

## 保留普通攻击可选的受击层，去掉接触伤害与导航碰撞。
func _ready() -> void:
	config = EnemyConfig.new()
	config.max_hp = 12
	config.move_speed = 0.0
	super._ready()
	max_hp = 12
	current_hp = 12.0
	collision_layer = 0
	collision_mask = 0
	touch_damage_area.monitoring = false
	configure_damage_volume(Vector2(16, 12), Vector2(0, -5))
	set_meta(&"battle_priority", true)
	set_meta(&"stationary", true)
	animated_sprite.hide()

## 流血、闪白等通用状态照常结算；不进入寻路。
func _physics_process(delta: float) -> void:
	_advance_effect_status(delta)
	_update_hit_blink(delta)
	queue_redraw()

## 被摧毁或熄灭均只撤下装置，不计普通敌军击杀。
func _die() -> void:
	if is_dead:
		return
	is_dead = true
	OperatorBossFx.burst(self, &"hit_fire", global_position, Vector2.UP, 0.2)
	queue_free()

## 火山岩、熔浆、冷却火星和可破坏耐久条。
func _draw() -> void:
	var hot: Color = Color("ffed8a") if glowing or shot_left < 0.5 else Color("ff742b")
	for i: int in range(4):
		draw_rect(Rect2(-10 + i, -2 - 2 * i, 20 - 2 * i, 3), Color("442e37") if i % 2 == 0 else Color("75504a"))
	draw_rect(Rect2(-5, -9, 10, 3), Color("cd3820"))
	draw_rect(Rect2(-4, -9, 8, 1), hot)
	for i: int in range(4):
		var t: float = fposmod(shot_left * 1.5 + i * 0.25, 1.0)
		draw_rect(Rect2(-4 + 3 * i, -9 - floorf((1.0 - t) * (16 if glowing else 7)), 1, 2), hot)
	draw_rect(Rect2(-7, 2, 14, 3), Color("301e26"))
	draw_rect(Rect2(-6, 3, ceilf(current_hp), 1), hot)
