@tool
class_name TachometerGauge
extends Control

## Real-life motorsport radial tachometer, digital speedometer, gear badge, and pedal telemetry.

const START_ANGLE: float = 2.3561945 # 135 deg
const END_ANGLE: float = 6.5449847   # 375 deg (240 deg sweep)
const REDLINE_FRACTION: float = 0.875 # 7000 / 8000 RPM

var speed_kmh: float = 0.0:
	set(value):
		if not is_equal_approx(speed_kmh, value):
			speed_kmh = value
			queue_redraw()

var rpm_norm: float = 0.11:
	set(value):
		var clamped: float = clampf(value, 0.0, 1.0)
		if not is_equal_approx(rpm_norm, clamped):
			rpm_norm = clamped
			queue_redraw()

var gear_text: String = "N":
	set(value):
		if gear_text != value:
			gear_text = value
			queue_redraw()

var throttle_value: float = 0.0:
	set(value):
		var clamped: float = clampf(value, 0.0, 1.0)
		if not is_equal_approx(throttle_value, clamped):
			throttle_value = clamped
			queue_redraw()

var brake_value: float = 0.0:
	set(value):
		var clamped: float = clampf(value, 0.0, 1.0)
		if not is_equal_approx(brake_value, clamped):
			brake_value = clamped
			queue_redraw()

var lights_on: bool = false:
	set(value):
		if lights_on != value:
			lights_on = value
			queue_redraw()

var shift_flash: bool = false:
	set(value):
		if shift_flash != value:
			shift_flash = value
			queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var center := Vector2(size.x * 0.5, size.y * 0.46)
	var radius: float = minf(size.x, size.y) * 0.43

	# Translucent instrument housing disc + metallic hairline bezel
	draw_circle(center, radius + 6.0, Color(0.03, 0.04, 0.055, 0.74), true, -1.0, true)
	draw_arc(center, radius + 6.0, 0.0, TAU, 64, Color(1.0, 1.0, 1.0, 0.16), 1.2, true)
	draw_arc(center, radius - 14.0, START_ANGLE, END_ANGLE, 48, Color(1.0, 1.0, 1.0, 0.06), 1.0, true)

	var arc_radius: float = radius - 6.0
	var arc_width: float = 7.0
	var redline_angle: float = lerpf(START_ANGLE, END_ANGLE, REDLINE_FRACTION)

	# Base RPM track
	draw_arc(center, arc_radius, START_ANGLE, redline_angle, 44, Color(1.0, 1.0, 1.0, 0.11), arc_width, true)
	# Redline zone track
	draw_arc(center, arc_radius, redline_angle, END_ANGLE, 12, Color(0.92, 0.13, 0.18, 0.45), arc_width, true)

	# Active RPM sweep
	var active_angle: float = lerpf(START_ANGLE, END_ANGLE, rpm_norm)
	if rpm_norm > 0.005:
		var rpm_color: Color = _get_rpm_color(rpm_norm)
		var seg_count: int = maxi(4, int(ceil(rpm_norm * 48.0)))
		draw_arc(center, arc_radius, START_ANGLE, active_angle, seg_count, rpm_color, arc_width, true)

	# Major (0..8) and minor (0.5) tick marks + numerals
	for i: int in range(17):
		var frac: float = float(i) / 16.0
		var ang: float = lerpf(START_ANGLE, END_ANGLE, frac)
		var dir := Vector2(cos(ang), sin(ang))
		var is_major: bool = (i % 2) == 0
		var is_red: bool = frac >= REDLINE_FRACTION

		var outer_pt: Vector2 = center + dir * (arc_radius - 5.0)
		var inner_pt: Vector2 = center + dir * (arc_radius - (13.0 if is_major else 9.0))
		var tick_col: Color
		if is_red:
			tick_col = Color(0.96, 0.22, 0.24, 0.92)
		elif is_major:
			tick_col = Color(0.92, 0.95, 0.98, 0.78)
		else:
			tick_col = Color(0.7, 0.75, 0.82, 0.35)

		draw_line(inner_pt, outer_pt, tick_col, 1.6 if is_major else 1.0, true)

		if is_major:
			var label_pt: Vector2 = center + dir * (arc_radius - 23.0)
			var num_str: String = str(i / 2)
			var num_col: Color = Color(0.96, 0.26, 0.28, 0.95) if is_red else Color(0.84, 0.88, 0.94, 0.88)
			draw_string(
				font,
				Vector2(label_pt.x - 10.0, label_pt.y + 4.0),
				num_str,
				HORIZONTAL_ALIGNMENT_CENTER,
				20.0,
				11,
				num_col
			)

	# Crisp radial needle tip indicator
	var needle_dir := Vector2(cos(active_angle), sin(active_angle))
	var needle_inner: Vector2 = center + needle_dir * (arc_radius - 16.0)
	var needle_outer: Vector2 = center + needle_dir * (arc_radius + 3.5)
	draw_line(needle_inner, needle_outer, Color(1.0, 0.25, 0.22, 0.98), 2.5, true)

	# Digital speed readout
	var speed_str: String = str(int(round(speed_kmh)))
	draw_string(
		font,
		Vector2(center.x - 70.0, center.y + 8.0),
		speed_str,
		HORIZONTAL_ALIGNMENT_CENTER,
		140.0,
		42,
		Color(0.98, 0.99, 1.0, 1.0)
	)
	draw_string(
		font,
		Vector2(center.x - 40.0, center.y + 23.0),
		"KM/H",
		HORIZONTAL_ALIGNMENT_CENTER,
		80.0,
		10,
		Color(0.62, 0.68, 0.76, 0.9)
	)

	# Gear indicator pill below speed
	var gear_rect := Rect2(center.x - 18.0, center.y + 30.0, 36.0, 24.0)
	var gear_bg: Color = Color(0.88, 0.14, 0.18, 0.85) if shift_flash else Color(0.09, 0.11, 0.14, 0.9)
	var gear_border: Color = Color(1.0, 0.35, 0.35, 0.95) if shift_flash else Color(1.0, 1.0, 1.0, 0.22)
	draw_rect(gear_rect, gear_bg, true)
	draw_rect(gear_rect, gear_border, false, 1.2)
	var gear_col: Color = Color(1.0, 0.82, 0.35, 1.0) if gear_text == "R" else Color(0.97, 0.98, 1.0, 1.0)
	draw_string(
		font,
		Vector2(gear_rect.position.x, gear_rect.position.y + 18.0),
		gear_text,
		HORIZONTAL_ALIGNMENT_CENTER,
		gear_rect.size.x,
		15,
		gear_col
	)

	# Bottom dual pedal telemetry bars (THR & BRK) + LGT telltale
	var bar_y: float = center.y + radius + 16.0
	var bar_w: float = 78.0
	var bar_h: float = 4.5

	# Brake bar (left)
	var brk_x: float = center.x - bar_w - 14.0
	draw_string(font, Vector2(brk_x, bar_y - 3.0), "BRK", HORIZONTAL_ALIGNMENT_LEFT, 36.0, 9, Color(0.64, 0.69, 0.77, 0.85))
	draw_rect(Rect2(brk_x, bar_y, bar_w, bar_h), Color(1.0, 1.0, 1.0, 0.12), true)
	if brake_value > 0.01:
		draw_rect(Rect2(brk_x, bar_y, bar_w * brake_value, bar_h), Color(0.95, 0.18, 0.22, 0.95), true)

	# Headlight telltale dot (center)
	var lgt_center := Vector2(center.x, bar_y + 1.5)
	var lgt_col: Color = Color(0.98, 0.88, 0.45, 0.95) if lights_on else Color(1.0, 1.0, 1.0, 0.16)
	draw_circle(lgt_center, 3.5, lgt_col, true, -1.0, true)

	# Throttle bar (right)
	var thr_x: float = center.x + 14.0
	draw_string(font, Vector2(thr_x, bar_y - 3.0), "THR", HORIZONTAL_ALIGNMENT_RIGHT, bar_w, 9, Color(0.64, 0.69, 0.77, 0.85))
	draw_rect(Rect2(thr_x, bar_y, bar_w, bar_h), Color(1.0, 1.0, 1.0, 0.12), true)
	if throttle_value > 0.01:
		draw_rect(Rect2(thr_x, bar_y, bar_w * throttle_value, bar_h), Color(0.94, 0.97, 1.0, 0.95), true)


func _get_rpm_color(norm: float) -> Color:
	if norm >= 0.85:
		return Color(0.96, 0.16, 0.20, 0.95)
	if norm >= 0.68:
		var t: float = (norm - 0.68) / 0.17
		return Color(0.95, 0.96, 0.99, 0.92).lerp(Color(1.0, 0.62, 0.18, 0.95), t)
	return Color(0.93, 0.96, 1.0, 0.90)
