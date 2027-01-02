## ===== 终局房的碎骨：演出驱动的现行模型，抱着越靠近博士越大越亮的炸弹 =====
## 身体沿用 skull_actor_visual.gd；不接受输入，没有武器、技能、生命，也不进 player 分组。
extends Node2D

const VISUAL: Script = preload("res://scene/actors/skull_actor_visual.gd")
const FRAMES: SpriteFrames = preload("res://resources/animation/reunion/reunion_skullshatterer_frames.tres")
const RUN_SPEED: float = 170.0 ## 冲向博士时的移速，明显快于平时。
const WALK_FPS: float = 8.0 ## 每秒两轮四帧跑步，与原七帧动作的步频一致。
const BOMB_CORE: Vector2 = Vector2(2.6, 5.8) ## 炸弹抱在胸腹前，尽量少挡脸。
const BOMB_MIN_RADIUS: float = 2.5 ## 离博士最远时的炸弹半径。
const BOMB_MAX_RADIUS: float = 20.0 ## 引爆前的炸弹半径，不盖住碎骨与博士。
const BLAST_RADIUS: float = 720.0 ## 引爆后白光扩到的半径，足以盖住全屏。
const FLASH_SECONDS: float = 0.14 ## 中弹闪白时长。
const FLINCH_PIXELS: float = 3.0 ## 中弹时身体抖动幅度。

## 炸弹：白色圆形，外层光晕随进度变亮，脉动随进度加快。
class BombGlow extends Node2D:
	var radius: float = BOMB_MIN_RADIUS ## 当前半径。
	var brightness: float = 0.0 ## 0暗灰到1纯白。
	var clock: float = 0.0 ## 脉动时钟。
	var pace: float = 1.0 ## 慢动作时放慢脉动。

	## 推进脉动。
	func _process(delta: float) -> void:
		clock += delta * pace * (4.0 + brightness * 18.0)
		queue_redraw()

	## 从外到内三层圆。
	func _draw() -> void:
		var pulse: float = 1.0 + 0.08 * sin(clock)
		var core: Color = Color(0.7, 0.72, 0.78).lerp(Color.WHITE, brightness)
		draw_circle(Vector2.ZERO, radius * 1.7 * pulse, Color(1, 1, 1, 0.12 + 0.2 * brightness))
		draw_circle(Vector2.ZERO, radius * 1.3 * pulse, Color(1, 1, 1, 0.2 + 0.35 * brightness))
		draw_circle(Vector2.ZERO, radius * pulse, core)

var running: bool = false ## 冲刺进行中。
var _sprite: AnimatedSprite2D = null ## 动作帧来源，由绘制节点接管显示。
var _visual: Node2D = null ## 碎骨动作绘制。
var _bomb: BombGlow = null ## 身前的炸弹。

## 建身体与炸弹，朝右站定。
func _ready() -> void:
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "Body"
	_sprite.sprite_frames = FRAMES
	_sprite.animation = &"move"
	_sprite.speed_scale = WALK_FPS / FRAMES.get_animation_speed(&"move")
	add_child(_sprite)
	_visual = VISUAL.new() as Node2D
	_visual.name = "Visual"
	_visual.set("weapon_visible", false)
	add_child(_visual)
	_visual.call("configure", _sprite)
	_visual.call("set_phase", 1)
	_visual.call("set_action", "idle", 0.0, Vector2.RIGHT)
	set_moving(false)
	_bomb = BombGlow.new()
	_bomb.name = "Bomb"
	_bomb.position = BOMB_CORE
	_bomb.z_index = 3
	_bomb.visible = false
	add_child(_bomb)

## 切换行走与站定。
func set_moving(moving: bool) -> void:
	_visual.call("set_locomotion", &"right", moving)
	if moving:
		_sprite.play(&"move")
	else:
		_sprite.stop()

## 开始冲刺，炸弹出现。
func start_run() -> void:
	running = true
	_bomb.visible = true
	set_moving(true)
	set_bomb(0.0)

## 停在原地。
func stop_run() -> void:
	running = false
	set_moving(false)

## 向前推进一段时间。
func advance(delta: float) -> void:
	if running:
		global_position.x += RUN_SPEED * delta

## 慢动作时同步放慢步频与脉动。
func set_time_scale(value: float) -> void:
	_sprite.speed_scale = WALK_FPS / FRAMES.get_animation_speed(&"move") * value
	_bomb.pace = value

## 按靠近程度设置炸弹大小与亮度。
func set_bomb(progress: float) -> void:
	_bomb.radius = lerpf(BOMB_MIN_RADIUS, BOMB_MAX_RADIUS, pow(clampf(progress, 0.0, 1.0), 1.7))
	_bomb.brightness = clampf(progress, 0.0, 1.0)

## 引爆后白光向外铺开。
func set_blast(progress: float) -> void:
	_bomb.radius = lerpf(BOMB_MAX_RADIUS, BLAST_RADIUS, progress * progress)
	_bomb.brightness = 1.0

## 中弹：闪白一抖，脚步不停。
func flash() -> void:
	_visual.modulate = Color(4.0, 4.0, 4.0)
	_visual.position = Vector2(-FLINCH_PIXELS, 0.0)
	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(_visual, "modulate", Color.WHITE, FLASH_SECONDS)
	tween.tween_property(_visual, "position", Vector2.ZERO, FLASH_SECONDS)
