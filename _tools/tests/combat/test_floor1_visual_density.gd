## ===== 第一层敌人图集、世界体型与跨层资源隔离回归 =====
extends "res://_tools/tests/support/test_harness.gd"

const FLOOR1_TEXTURES: String = "res://resources/texture/floor1/"
const LEGACY_BODY_ATLAS: String = "res://resources/texture/slug.png"

## 等待autoload初始化后再实例化正式演员。
func _initialize() -> void:
	_run.call_deferred()

## 核对整个动画的帧数、区域和图集来源。
func _check_frames(sprite: AnimatedSprite2D, label: String, animation: StringName, count: int, side: float, atlas_path: String) -> void:
	var frames: SpriteFrames = sprite.sprite_frames
	var exists: bool = frames != null and frames.has_animation(animation)
	var action: String = "%s/%s" % [label, animation]
	_check(exists, action + " 动画存在")
	if not exists:
		return
	var actual_count: int = frames.get_frame_count(animation)
	_check(actual_count == count, action + " 帧数=" + str(count))
	for index: int in range(actual_count):
		var frame: AtlasTexture = frames.get_frame_texture(animation, index) as AtlasTexture
		var valid_frame: bool = frame != null and frame.atlas != null
		_check(valid_frame and frame.get_size() == Vector2(side, side)
			and frame.atlas.resource_path.begins_with(atlas_path), "%s 第 %d 帧区域与图集" % [action, index + 1])

## 入树时执行正式配置，随后关闭演员物理更新。
func _attach(room: Node2D, enemy: Node) -> AnimatedSprite2D:
	room.add_child(enemy)
	enemy.set_physics_process(false)
	return enemy.get_node("AnimatedSprite2D") as AnimatedSprite2D

## 从正式场景获取实际运行中的精灵。
func _spawn(room: Node2D, key: String) -> AnimatedSprite2D:
	var packed: PackedScene = load(EnemyPaths.scene_path(key)) as PackedScene
	_check(packed != null, key + " 场景可加载")
	if packed == null:
		return null
	return _attach(room, packed.instantiate())

## 手动推进射击 Tween，验证压缩和恢复不受帧率影响。
func _check_head_dip(sprite: AnimatedSprite2D) -> void:
	var before: int = get_processed_tweens().size()
	sprite.get_parent().call("_play_head_dip")
	var tweens: Array[Tween] = get_processed_tweens()
	_check(tweens.size() == before + 1, "庞贝创建头部下缩 Tween")
	if tweens.size() != before + 1:
		return
	var dip: Tween = tweens.back()
	dip.pause()
	dip.custom_step(0.08)
	_check(sprite.scale.is_equal_approx(Vector2(0.375, 0.31875)), "庞贝开火时只压缩纵向")
	dip.custom_step(0.13)
	_check(sprite.scale.is_equal_approx(Vector2(0.375, 0.375)), "庞贝开火后恢复原体型")

## 检查第五层正式配置实例化后仍使用原图与精英比例。
func _check_floor5(room: Node2D) -> void:
	var catalog: Script = load("res://resources/config/chapter5_unit_catalog.gd") as Script
	var actor_script: Script = load("res://resources/enemies/common/chapter4_actor.gd") as Script
	for row: Array in [["c5_bomber_elite", 1.25], ["c5_shelled_elite", 1.1]]:
		var key: String = str(row[0])
		var data: Resource = catalog.call("actor_config", key) as Resource
		_check(data != null, key + " 正式配置可加载")
		if data == null:
			continue
		var enemy: Node = actor_script.new() as Node
		enemy.call("configure", data, "enemy", null, Vector2.ZERO)
		var sprite: AnimatedSprite2D = _attach(room, enemy)
		_check_frames(sprite, key, &"move", 3, 32.0, LEGACY_BODY_ATLAS)
		_check(sprite.scale.is_equal_approx(Vector2.ONE * float(row[1])), key + " 保留原精英比例")

## 首层八个场景全部入树，并复查继承首层场景的二层旧图。
func _run() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	for key: String in ["enemy_basic", "enemy_fast", "enemy_shelled", "enemy_bomber", "enemy_ranged", "enemy_boss", "enemy_reward", "enemy_bomber_elite"]:
		var sprite: AnimatedSprite2D = _spawn(room, key)
		if sprite == null:
			continue
		var side: float = 256.0 if key == "enemy_boss" else 128.0
		var elite: float = 1.25 if key == "enemy_bomber_elite" else 1.0
		var body_scale: float = 1.5 if key == "enemy_boss" else 1.4 if key.begins_with("enemy_bomber") else 1.0
		_check(sprite.scale.is_equal_approx(Vector2.ONE * (0.25 * elite * body_scale)), key + " 显示密度、本体比例和精英比例")
		_check_frames(sprite, key, &"move", 3, side, FLOOR1_TEXTURES)
		_check_frames(sprite, key, &"death", 3, side, FLOOR1_TEXTURES)
		if key == "enemy_boss":
			_check_head_dip(sprite)
		if key == "enemy_bomber_elite":
			var outline: AnimatedSprite2D = sprite.get_parent().get_node_or_null("EliteOutline") as AnimatedSprite2D
			_check(outline != null and outline.scale.is_equal_approx(Vector2.ONE * 0.5075), key + " 轮廓随本体缩放")
		if key.begins_with("enemy_bomber"):
			_check_frames(sprite, key, &"explode", 5, 192.0, FLOOR1_TEXTURES)
			var frames: SpriteFrames = sprite.sprite_frames
			if frames != null and frames.has_animation(&"explode") and frames.get_frame_count(&"explode") > 0:
				var enemy: Node = sprite.get_parent()
				var body: CircleShape2D = (enemy.get_node("CollisionShape2D") as CollisionShape2D).shape as CircleShape2D
				var blast_shape: CircleShape2D = (enemy.get_node("ExplosionArea/CollisionShape2D") as CollisionShape2D).shape as CircleShape2D
				_check(is_equal_approx(body.radius, 8.0), key + " 保持通行半径")
				_check(is_equal_approx(blast_shape.radius, 44.0 if elite > 1.0 else 30.0), key + " 保持爆炸判定")
				enemy.call("_start_explode")
				var blast: Texture2D = frames.get_frame_texture(&"explode", 0)
				_check(blast != null and (blast.get_size() * sprite.scale).is_equal_approx(Vector2.ONE * (48.0 * elite)), key + " 爆炸保留世界尺寸")
	for key: String in ["enemy_floor2_basic", "enemy_floor2_fast", "enemy_floor2_shelled", "enemy_floor2_bomber", "enemy_floor2_supply"]:
		var sprite: AnimatedSprite2D = _spawn(room, key)
		if sprite == null:
			continue
		_check_frames(sprite, key, &"move", 3, 32.0, LEGACY_BODY_ATLAS)
		_check(sprite.scale.is_equal_approx(Vector2.ONE), key + " 保留原缩放")
	_check_floor5(room)
	room.queue_free()
	await process_frame
	print("FLOOR1_VISUAL_DENSITY_%s: checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)
