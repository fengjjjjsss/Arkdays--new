## ===== 房间衔接：渐黑 → 无音乐换场 → 新房间音乐 → 渐亮 =====
## autoload「RoomFade」。所有正式房间之间的切换都走 go()：画面在真实时间里渐渐变黑，
## 音乐同步淡出并在全黑期间保持静音；新场景一进入树就由 AudioManager 换成该房间的BGM，再渐亮。
## 暂停中也照常推进（PROCESS_MODE_ALWAYS）。渐黑到换场之间的重复请求被忽略；
## 新房间渐亮途中的新请求立即接手（从当前不透明度继续渐黑），不会被吞掉。
extends CanvasLayer

const FADE_OUT_SECONDS: float = 0.35 ## 渐黑时长。
const HOLD_SECONDS: float = 0.12 ## 全黑停留（无音乐）。
const FADE_IN_SECONDS: float = 0.35 ## 新房间渐亮时长。

var busy: bool = false ## 一次衔接（含渐亮）进行中。
var instant: bool = false ## 回归脚本（自定义 SceneTree 脚本）驱动时直接换场，保持旧有同步时序。
var force_fade: bool = false ## 测试渐黑本身时打开，即使在回归脚本里也走完整衔接。
var _changing: bool = false ## 渐黑到换场之间：此时的重复请求忽略。
var _generation: int = 0 ## 每次衔接递增；被新衔接接手的旧流程自行退出。
var _cover: ColorRect = null
var _tween: Tween = null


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
	if audio != null:
		audio.call("fade_out_bgm", FADE_OUT_SECONDS * (1.0 - _cover.color.a))
	## 渐黑期间冻结旧房间：不再受伤、不再触发第二个出口。
	get_tree().paused = true
	await _tween_cover(1.0, FADE_OUT_SECONDS * (1.0 - _cover.color.a))
	if audio != null:
		audio.call("stop_bgm")
	await get_tree().create_timer(HOLD_SECONDS, true, false, true).timeout
	var error: Error = get_tree().change_scene_to_file(path)
	get_tree().paused = false
	_changing = false
	if error == OK:
		await get_tree().scene_changed
	if generation != _generation:
		return
	await _tween_cover(0.0, FADE_IN_SECONDS)
	if generation == _generation:
		busy = false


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
