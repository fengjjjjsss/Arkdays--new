## ===== W clown-box burst: expanding white impulse and pixel smoke =====
extends Node2D

const DURATION: float = 0.75 ## Smoke clears before the next combat decision.
const SMALL_SMOKE_DURATION: float = 0.32
const PIXEL: float = 2.0 ## Integer pixel blocks stay crisp with nearest filtering.
var radius: float = 96.0 ## Final impulse ring agrees with the damage radius.
var small_smoke: bool = false ## 冲击炮只显示缩小的白烟。
var _elapsed: float = 0.0 ## Visual-only elapsed gameplay time.

## Draw above ground details while leaving actor silhouettes readable.
func _ready() -> void:
	z_index = 3
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if not small_smoke:
		add_to_group(&"w_box_burst_fx")

## The effect owns its lifetime and never performs another damage tick.
func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= (SMALL_SMOKE_DURATION if small_smoke else DURATION):
		queue_free()
		return
	queue_redraw()

## Quantize every fragment to the same two-pixel grid.
func _pixel_point(point: Vector2) -> Vector2:
	return (point / PIXEL).round() * PIXEL

## Render a hollow stepped wave, avoiding antialiased circles or orange fire.
func _draw_wave(wave_radius: float, opacity: float, width: float) -> void:
	var segments: int = maxi(24, int(TAU * wave_radius / PIXEL))
	for index: int in range(segments):
		var direction: Vector2 = Vector2.from_angle(float(index) * TAU / float(segments))
		var point: Vector2 = _pixel_point(direction * wave_radius)
		draw_rect(Rect2(point - Vector2.ONE * width * 0.5, Vector2.ONE * width), Color(0.94, 0.97, 0.98, opacity))

## Twelve overlapping opaque smoke lobes erupt, rise and open into separate plumes.
func _draw_smoke(progress: float) -> void:
	var opacity: float = pow(1.0 - progress, 0.45) * 0.92
	var lobes: int = 4 if small_smoke else 12
	var plume_scale: float = 0.23 if small_smoke else 1.0
	for index: int in range(lobes):
		var direction: Vector2 = Vector2.from_angle(float(index) * TAU / float(lobes) + 0.18)
		var center: Vector2 = (direction * (4.0 + progress * 40.0) + Vector2(0, -progress * 18.0)) * plume_scale
		var size: int = int((10.0 + sin(progress * PI) * 13.0) * plume_scale)
		# Rasterize each smoke row once to avoid thousands of overlapping pixel draws.
		for row: int in range(-size, size + 1, 2):
			var extent: float = floorf(sqrt(maxf(float(size * size - row * row), 0.0)) / PIXEL) * PIXEL
			if extent <= 0.0:
				continue
			var point: Vector2 = _pixel_point(center + Vector2(-extent, row))
			var color: Color = Color(0.97, 0.98, 1.0, opacity) if row < size / 3.0 else Color(0.84, 0.87, 0.89, opacity)
			draw_rect(Rect2(point, Vector2(extent * 2.0, PIXEL)), color)


## A short white flash and outward fragments make the initial impulse violent.
func _draw_impulse(progress: float) -> void:
	if progress < 0.24:
		var intensity: float = 1.0 - progress / 0.24
		var extent: float = 10.0 + progress * 38.0
		draw_rect(Rect2(-extent, -6, extent * 2, 12), Color(1, 1, 1, intensity))
		draw_rect(Rect2(-6, -extent, 12, extent * 2), Color(1, 1, 1, intensity))
	for index: int in range(16):
		var angle: float = float(index) * TAU / 16.0 + 0.15
		var distance: float = 12.0 + progress * (54.0 + float(index % 3) * 14.0)
		var point: Vector2 = _pixel_point(Vector2.from_angle(angle) * distance)
		var side: float = 4.0 if index % 3 == 0 else 2.0
		draw_rect(Rect2(point, Vector2(side, side)), Color(0.96, 0.98, 1.0, pow(1.0 - progress, 1.6)))


## Fast wave crosses the whole blast radius while white smoke stays near the opened box.
func _draw() -> void:
	var duration: float = SMALL_SMOKE_DURATION if small_smoke else DURATION
	var progress: float = clampf(_elapsed / duration, 0.0, 1.0)
	_draw_smoke(progress)
	if small_smoke:
		return
	var expansion: float = 1.0 - pow(1.0 - minf(progress / 0.65, 1.0), 2.0)
	_draw_impulse(progress)
	_draw_wave(maxf(4.0, radius * expansion), (1.0 - progress) * 0.95, 3.0 if progress > 0.4 else 4.0)
	if progress > 0.18:
		_draw_wave(maxf(3.0, radius * expansion * 0.82), (1.0 - progress) * 0.3, 2.0)
