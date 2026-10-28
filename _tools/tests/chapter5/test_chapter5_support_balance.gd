## ===== 友军削弱、曲射无爆炸画面、爆炸预算与音量回归 =====
extends SceneTree

var checks: int = 0 ## 实际断言数。
var failures: int = 0 ## 失败断言数。
var room: Node2D = null ## 无墙的独立战场。

## 等待自动加载再开始，不预加载演员依赖链。
func _initialize() -> void:
	_run.call_deferred()

## 失败保留说明并让退出码反映结果。
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

## 真实演员配置与入树，关闭AI以隔离伤害与生命测试。
func actor(data: Resource, team: String, at: Vector2) -> Node2D:
	var member: Node2D = load("res://resources/enemies/common/chapter4_actor.gd").new() as Node2D
	member.call("configure", data, team, null, Vector2.ZERO)
	member.position = at
	room.add_child(member)
	member.set_physics_process(false)
	return member

## 顺序验证数值、阵营隔离、实际爆炸判定、视觉预算与音频池。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	room = Node2D.new()
	root.add_child(room)
	current_scene = room
	var data: Resource = load("res://resources/config/support_soldier.tres")
	var support: Node2D = actor(data, "support", Vector2(400, 400))
	var enemy: Node2D = actor(data, "enemy", Vector2(300, 300))
	check(is_equal_approx(float(support.get("current_hp")), 4.0), "support starts with reduced real health")
	check(is_equal_approx(float((support.get("actor_data") as Resource).get("attack_damage")), 0.88), "support damage reduced")
	check(is_equal_approx(float(data.get("attack_damage")), 1.1) and is_equal_approx(float(data.get("support_health_multiplier")), 0.5), "shared source resource unchanged")
	check(is_equal_approx(float(enemy.get("current_hp")), 10.0) and (enemy.get("actor_data") as Resource) == data, "hostile config and health unchanged")
	var centurion: Node2D = actor(load("res://resources/config/support_sarkaz_centurion.tres"), "support", Vector2(500, 400))
	check(is_equal_approx(float(centurion.get("current_hp")), 80.0), "Centurion effective health reduced to 80")
	check(is_equal_approx(float((centurion.get("actor_data") as Resource).get("attack_damage")), 2.4), "Centurion basic damage reduced to 2.4")
	var mortar: Node2D = actor(load("res://resources/config/support_reunion_mortar.tres"), "support", Vector2(550, 400))
	check(is_equal_approx(float((mortar.get("actor_data") as Resource).get("shell_damage")), 1.2), "support mortar damage reduced")
	var shell: Node2D = load("res://scene/chapter4/chapter4_shell.gd").new() as Node2D
	shell.set("attacker_team", "support")
	shell.set("landing", enemy.global_position)
	shell.set("damage", 1.2)
	room.add_child(shell)
	shell.call("_detonate")
	check(is_equal_approx(float(enemy.get("current_hp")), 8.8), "friendly shell still deals one blast")
	check(get_nodes_in_group(&"pixel_fx_explosion").is_empty(), "friendly blast spawns no explosion effect")
	var fx: Script = load("res://scene/effects/pixel_fx.gd") as Script
	for index: int in range(20):
		fx.call("explosion", room, Vector2(100, 100), 20.0)
	check(get_nodes_in_group(&"pixel_fx_explosion").size() == 8, "simultaneous explosion visuals bounded at eight")
	var audio: Node = root.get_node("AudioManager")
	for player: AudioStreamPlayer in audio.get("_sfx_pool") as Array:
		player.stop()
	(audio.get("_last_played") as Dictionary).clear()
	audio.call("play_sfx", audio.get("SFX_EXPLOSION"), -4.0)
	var matched: bool = false
	for player: AudioStreamPlayer in audio.get("_sfx_pool") as Array:
		if player.playing and player.stream == audio.get("SFX_EXPLOSION"):
			matched = is_equal_approx(player.volume_db, -4.0 + linear_to_db(0.5))
	check(matched, "explosion audio amplitude halved centrally")
	room.queue_free()
	await process_frame
	audio.call("stop_bgm")
	for player: AudioStreamPlayer in audio.get("_sfx_pool") as Array:
		player.stop()
		player.stream = null
	await create_timer(0.1, true, false, true).timeout
	print("SUPPORT_BALANCE checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
