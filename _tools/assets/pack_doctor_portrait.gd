## ===== 博士五态素材打包：透明边裁切、最近邻采样与二值透明 =====
## 输入保留在art_source；共用104像素底线，运行时生命条绘于人物上方。
extends SceneTree

const POSES: Array[String] = ["economy", "defense", "counter", "hunt", "decisive"]

## 按稳定顺序构建五张独立姿势，任何输入缺失均报失败。
func _initialize() -> void:
	for pose: String in POSES:
		if not _pack(pose):
			quit(1)
			return
	print("DOCTOR_PORTRAIT_PACK_PASS poses=5")
	quit(0)

## 先去除不可见透明噪点再裁切，按104像素高最近邻打包。
func _pack(pose: String) -> bool:
	var source: Image = Image.load_from_file("res://art_source/generated/floor5/doctor/%s.png" % pose)
	if source == null or source.is_empty():
		push_error("DOCTOR_PORTRAIT_PACK_FAIL: missing " + pose)
		return false
	for y: int in range(source.get_height()):
		for x: int in range(source.get_width()):
			var color: Color = source.get_pixel(x, y)
			color.a = 1.0 if color.a >= 0.5 else 0.0
			source.set_pixel(x, y, color)
	var used: Rect2i = source.get_used_rect()
	if used.size == Vector2i.ZERO:
		push_error("DOCTOR_PORTRAIT_PACK_FAIL: empty " + pose)
		return false
	var packed: Image = source.get_region(used)
	var factor: float = minf(104.0 / float(used.size.y), 180.0 / float(used.size.x))
	var dimensions: Vector2i = Vector2i(maxi(1, roundi(float(used.size.x) * factor)), maxi(1, roundi(float(used.size.y) * factor)))
	packed.resize(dimensions.x, dimensions.y, Image.INTERPOLATE_NEAREST)
	var canvas: Image = Image.create(dimensions.x, 104, false, Image.FORMAT_RGBA8)
	canvas.fill(Color.TRANSPARENT)
	canvas.blit_rect(packed, Rect2i(Vector2i.ZERO, dimensions), Vector2i(0, 104 - dimensions.y))
	var result: Error = canvas.save_png("res://resources/texture/floor5/doctor_%s.png" % pose)
	if result != OK:
		push_error("DOCTOR_PORTRAIT_PACK_FAIL: write " + pose)
		return false
	print("DOCTOR_PORTRAIT_PACK ", pose, " ", dimensions.x, "x104")
	return true
