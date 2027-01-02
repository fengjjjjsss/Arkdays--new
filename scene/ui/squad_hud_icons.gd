extends RefCounted
## ===== 队伍HUD共用像素图标：字体没有 ▶ ■ □ ∞ 等字形，全部用 Image 现画 =====
## 约定：每个贴图的尺寸都刻意等于它在控件里的显示框，保证 1:1 像素（贴图小于/大于框都会被缩放失真）。

const MARKER_SIZE: Vector2 = Vector2(10, 26) ## 主控三角：控件框同尺寸
const CELL_SIZE: int = 10 ## 储能格边长（菱形外框）
const INFINITY_SIZE: Vector2 = Vector2(19, 10) ## 无限符号：控件框同尺寸

## 主控标记：向右的青色折角，居中画在控件框里。
static func marker() -> Texture2D:
	var image: Image = Image.create_empty(int(MARKER_SIZE.x), int(MARKER_SIZE.y), false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var height: int = 9
	var top: int = (int(MARKER_SIZE.y) - height) / 2
	# 在亮色地面和墙沿上维持折角的完整外轮廓。
	for y: int in range(height):
		var width: int = 5 - absi(y - 4)
		image.fill_rect(Rect2i(1 + maxi(width - 2, 0), top + y - 1, mini(width, 2) + 2, 3), Color("#102330"))
	for y: int in range(height):
		var width: int = 5 - absi(y - 4)
		for x: int in range(maxi(width - 2, 0), width):
			image.set_pixel(2 + x, top + y, Color("#60dcff"))
	return ImageTexture.create_from_image(image)

## 储能格：1px描边；实心=可用、空心=已用。fill 决定颜色（常规亮绿、无限亮青）。
static func cell(filled: bool, fill: Color = Color(0.55, 1.0, 0.8, 1.0)) -> Texture2D:
	var size: int = CELL_SIZE
	var image: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	## 切角的菱形电量芯与波次、生命图形区分。
	for y: int in range(size):
		for x: int in range(size):
			var distance: float = absf(x - 4.5) + absf(y - 4.5)
			if distance <= 5.0:
				image.set_pixel(x, y, Color("#102330"))
			if distance <= 4.0 and (filled or distance == 4.0):
				image.set_pixel(x, y, fill if filled else Color("#8198a3"))
	return ImageTexture.create_from_image(image)

## 无限符号：两枚相接的圆环，画在代码里（不依赖输入法与字体是否有 ∞ 字形）。
static func infinity(fill: Color = Color(0.4, 0.95, 1.0, 1.0)) -> Texture2D:
	var width: int = int(INFINITY_SIZE.x)
	var height: int = int(INFINITY_SIZE.y)
	var image: Image = Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var radius: float = float(height - 1) * 0.5
	var center_y: float = float(height - 1) * 0.5
	var first_x: float = radius
	var second_x: float = float(width - 1) - radius
	for y: int in range(height):
		for x: int in range(width):
			var point: Vector2 = Vector2(float(x), float(y))
			var first_ring: float = absf(point.distance_to(Vector2(first_x, center_y)) - radius)
			var second_ring: float = absf(point.distance_to(Vector2(second_x, center_y)) - radius)
			if minf(first_ring, second_ring) <= 1.45:
				image.set_pixel(x, y, fill)
	return ImageTexture.create_from_image(image)
