## ===== 房间衔接：渐黑 → 无音乐换场 → 新房间音乐 → 渐亮 =====
## autoload「RoomFade」。所有正式房间之间的切换都走 go()：画面在真实时间里渐渐变黑，
## 音乐同步淡出并在全黑期间保持静音；新场景一进入树就由 AudioManager 换成该房间的BGM，再渐亮。
## 全黑停留后、换场之前预载目标房间所在层的演员资源（room_warmup.gd），有待载项时右下角显示预载进度。
## 暂停中也照常推进（PROCESS_MODE_ALWAYS）。渐黑到换场之间的重复请求被忽略；
## 新房间渐亮途中的新请求立即接手（从当前不透明度继续渐黑），不会被吞掉。
extends CanvasLayer

const FADE_OUT_SECONDS: float = 0.35 ## 渐黑时长。
const HOLD_SECONDS: float = 0.12 ## 全黑停留（无音乐）。
const FADE_IN_SECONDS: float = 0.35 ## 新房间渐亮时长。
const WARMUP_PATH: String = "res://scene/world/room_warmup.gd" ## 换房预载；运行时 load，避免自动加载脚本编译期依赖兵种目录。
const WARM_BUDGET_MSEC: int = 50 ## 预载每帧最多占用的时间，之后让出一帧刷新进度。

var busy: bool = false ## 一次衔接（含渐亮）进行中。
var instant: bool = false ## 回归脚本（自定义 SceneTree 脚本）驱动时直接换场，保持旧有同步时序。
var force_fade: bool = false ## 测试渐黑本身时打开，即使在回归脚本里也走完整衔接。
var white_once: bool = false ## 下一次衔接改用白色覆盖，渐亮结束后恢复黑色（终局白屏接结算）。
var _changing: bool = false ## 渐黑到换场之间：此时的重复请求忽略。
var _generation: int = 0 ## 每次衔接递增；被新衔接接手的旧流程自行退出。
var _cover: ColorRect = null
var _tween: Tween = null
var _loading: Control = null ## 仅预载期间显示。
var _progress: float = 0.0
var _warmup: Script = null ## 预载脚本（持有引用，常驻缓存随之保留整局）。


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	## 正式游戏的 SceneTree 没有脚本；_tools 回归都以 extends SceneTree 脚本运行。
	instant = get_tree().get_script() != null
	_cover = ColorRect.new()
	_cover.name = "FadeCover"
	_cover.color = Color(0, 0, 0, 0)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_cover)
	_loading = Control.new()
	_loading.name = "WarmupProgress"
	_loading.hide()
	_loading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading.draw.connect(_draw_loading)
	_loading.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_loading.offset_left = -90.0
	_loading.offset_top = -36.0
	_loading.offset_right = -18.0
	_loading.offset_bottom = -16.0
	add_child(_loading)


## 金色斜片按真实预载进度依次填亮，白屏转场使用深墨色。
func _draw_loading() -> void:
	var color: Color = Color("#192734") if _cover.color.r > 0.5 else Color("#f4cd73")
	for i: int in range(6):
		var origin: Vector2 = Vector2(i * 11, 4)
		var strength: float = 0.22 + 0.78 * clampf(_progress * 6.0 - i, 0.0, 1.0)
		_loading.draw_colored_polygon(PackedVector2Array([origin + Vector2(5, 0), origin + Vector2(12, 0),
			origin + Vector2(7, 12), origin + Vector2(0, 12)]), Color(color, strength))


## 渐黑后切换到 path。文件不存在时立即返回错误且不黑屏，与 change_scene_to_file 的返回口径一致。
func go(path: String) -> Error:
	if not ResourceLoader.exists(path):
		return ERR_FILE_NOT_FOUND
	if instant and not force_fade:
		return get_tree().change_scene_to_file(path)
	if _changing:
		return OK
	busy = true
	_changing = true
	_generation += 1
	_run.call_deferred(path, _generation)
	return OK


## 当前覆盖的不透明度（回归测试读取）。
func cover_alpha() -> float:
	return _cover.color.a


func _run(path: String, generation: int) -> void:
	var audio: Node = get_node_or_null("/root/AudioManager")
	if white_once:
		white_once = false
		_cover.color = Color(1, 1, 1, _cover.color.a)
	## 结算页回开始界面若是同一首曲子，音乐不淡出、不中断。
	var keep_music: bool = audio != null and bool(audio.call("continues_into", path))
	if audio != null and not keep_music:
		audio.call("fade_out_bgm", FADE_OUT_SECONDS * (1.0 - _cover.color.a))
	## 渐黑期间冻结旧房间：不再受伤、不再触发第二个出口。
	get_tree().paused = true
	await _tween_cover(1.0, FADE_OUT_SECONDS * (1.0 - _cover.color.a))
	if audio != null and not keep_music:
		audio.call("stop_bgm")
	await get_tree().create_timer(HOLD_SECONDS, true, false, true).timeout
	await _warm_up(path)
	var error: Error = get_tree().change_scene_to_file(path)
	get_tree().paused = false
	_changing = false
	if error == OK:
		await get_tree().scene_changed
	if generation != _generation:
		return
	await _tween_cover(0.0, FADE_IN_SECONDS)
	if generation == _generation:
		_cover.color = Color(0, 0, 0, _cover.color.a)
		busy = false


## 全黑期间预载目标房间所在层的演员；已全部常驻时立即返回，不显示提示。
## 每帧至多读 WARM_BUDGET_MSEC 毫秒，之后让出一帧刷新已完成的斜片。
func _warm_up(path: String) -> void:
	if _warmup == null:
		_warmup = load(WARMUP_PATH) as Script
	var left: int = int(_warmup.call("prepare", path))
	if left == 0:
		return
	var total: int = left
	_progress = 0.0
	_loading.queue_redraw()
	_loading.visible = true
	await get_tree().process_frame
	while left > 0:
		var began: int = Time.get_ticks_msec()
		while left > 0 and Time.get_ticks_msec() - began < WARM_BUDGET_MSEC:
			left = int(_warmup.call("warm_next"))
		_progress = 1.0 - float(left) / float(total)
		_loading.queue_redraw()
		await get_tree().process_frame
	_loading.visible = false


## 替换上一个补间；按帧等待结束（被替换时同样返回，由调用方检查代次）。
func _tween_cover(alpha: float, seconds: float) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.set_ignore_time_scale(true)
	_tween.tween_property(_cover, "color:a", alpha, maxf(seconds, 0.01))
	var tween: Tween = _tween
	while tween.is_valid() and tween.is_running():
		await get_tree().process_frame
