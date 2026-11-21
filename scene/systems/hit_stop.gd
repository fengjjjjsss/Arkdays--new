## ===== 卡肉（顿帧）：命中瞬间让全场近似静止一小段真实时间 =====
## 只由主控弑君者的暴击与处决调用；AI队友出手不动全局，避免画面被连续按停。
## 时长用单调时钟计量，暂停时也能收尾并还原时间倍率。
extends Node

const FREEZE_SCALE: float = 0.04 ## 卡肉期间的全局时间倍率，近似静止但保留推进，避免倍率为零的副作用。

var _active: bool = false ## 当前是否处于卡肉。
var _base_scale: float = 1.0 ## 卡肉开始前的全局时间倍率，结束时原样还原。
var _deadline_usec: int = 0 ## 卡肉结束的单调时钟时刻（微秒）。
var request_count: int = 0 ## 累计生效的卡肉次数，供诊断与测试读取。


## 随场景树常驻；暂停菜单打开时也要能收尾。
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


## 请求一次卡肉：同时到来的请求取较长的一段，不叠加，也不互相缩短。
## 只认正常速度：诊断与回归会把全局时间倍率调快或调慢，那时不插停顿。
func request(seconds: float) -> void:
	if seconds <= 0.0:
		return
	## 速度闸门只挡新起的卡肉：已经停住时倍率本来就不是1，延长照常受理。
	if not _active and not is_equal_approx(Engine.time_scale, 1.0):
		return
	request_count += 1
	_deadline_usec = maxi(_deadline_usec, Time.get_ticks_usec() + int(seconds * 1000000.0))
	if _active:
		return
	_active = true
	_base_scale = Engine.time_scale
	Engine.time_scale = minf(_base_scale, FREEZE_SCALE)
	set_process(true)


## 每帧按真实时间判断是否到点；_process 不受时间倍率影响，冻结期间照常推进。
func _process(_delta: float) -> void:
	if _active and Time.get_ticks_usec() >= _deadline_usec:
		release()


## 立即结束卡肉并还原时间倍率；冻结期间被外部改过的倍率以外部为准，不回写旧值。
func release() -> void:
	if not _active:
		return
	_active = false
	_deadline_usec = 0
	set_process(false)
	if is_equal_approx(Engine.time_scale, minf(_base_scale, FREEZE_SCALE)):
		Engine.time_scale = _base_scale


## 剩余卡肉秒数（真实时间），0 表示没有卡肉。
func remaining() -> float:
	if not _active:
		return 0.0
	return maxf(0.0, float(_deadline_usec - Time.get_ticks_usec()) / 1000000.0)


## 当前是否正在卡肉。
func active() -> bool:
	return _active
