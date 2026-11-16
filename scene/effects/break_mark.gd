## ===== 破防记号：深色描边的裂甲盾与脱落碎片 =====
extends RefCounted

const PLATE_ROWS: Array[String] = [
	"...#######...",
	"..#HHHaMM#...",
	".#HHLSaMMM#..",
	".#HLLxRMMM#..",
	".#MLSaRMMH#..",
	"..#MaSxRM#...",
	"..#SSSaMM#...",
	"...#SSaM#....",
	"....#xR#.....",
	".....##......",
]
const PALETTE: Dictionary = {
	"#": Color(0.12, 0.16, 0.22, 0.88),
	"H": Color(0.76, 0.86, 0.92, 0.92),
	"L": Color(0.59, 0.71, 0.80, 0.92),
	"M": Color(0.44, 0.55, 0.65, 0.92),
	"S": Color(0.32, 0.42, 0.52, 0.92),
	"a": Color(0.27, 0.16, 0.20, 0.95),
	"x": Color(0.89, 0.31, 0.27, 0.96),
	"R": Color(1.0, 0.58, 0.36, 0.96),
}

## 以单像素色阶细化原有钢盾和红裂纹，缩小头顶遮挡。
static func paint(canvas: Node2D, center: Vector2) -> void:
	var origin: Vector2 = center.round() - Vector2(6, 5)
	for row: int in range(PLATE_ROWS.size()):
		var line: String = PLATE_ROWS[row]
		for column: int in range(line.length()):
			var color: Color = PALETTE.get(line[column], Color.TRANSPARENT)
			if color.a > 0.0:
				canvas.draw_rect(Rect2(origin + Vector2(column, row), Vector2.ONE), color)
	canvas.draw_rect(Rect2(origin + Vector2(11, 5), Vector2(2, 1)), PALETTE["x"])
	canvas.draw_rect(Rect2(origin + Vector2(12, 7), Vector2.ONE), PALETTE["H"])
