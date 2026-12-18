@tool
class_name CompassBar
extends Control

## Minimalist top-center automotive navigation compass tape.

const CARDINALS: Dictionary = {
	0: "N",
	45: "NE",
	90: "E",
	135: "SE",
	180: "S",
	225: "SW",
	270: "W",
	315: "NW",
}

var heading_deg: float = 0.0:
	set(value):
		var wrapped: float = fposmod(value, 360.0)
		if not is_equal_approx(heading_deg, wrapped):
			heading_deg = wrapped
			queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var center_x: float = size.x * 0.5
	var px_per_deg: float = 2.6
	var half_span_deg: float = (size.x * 0.5) / px_per_deg

	# Subtle translucent dark pill backing
	draw_rect(Rect2(0.0, 0.0, size.x, 26.0), Color(0.04, 0.05, 0.07, 0.62), true)
	draw_line(Vector2(10.0, 26.0), Vector2(size.x - 10.0, 26.0), Color(1.0, 1.0, 1.0, 0.12), 1.0, true)

	# Draw ticks every 15 degrees visible in span
	var first_tick: int = int(floor((heading_deg - half_span_deg) / 15.0)) * 15
	var last_tick: int = int(ceil((heading_deg + half_span_deg) / 15.0)) * 15

	var deg_val: int = first_tick
	while deg_val <= last_tick:
		var delta_deg: float = float(deg_val) - heading_deg
		var x: float = center_x + delta_deg * px_per_deg
		if x >= 8.0 and x <= size.x - 8.0:
			var edge_fade: float = clampf(1.0 - absf(x - center_x) / (size.x * 0.48), 0.0, 1.0)
			var norm_deg: int = ((deg_val % 360) + 360) % 360
			if CARDINALS.has(norm_deg):
				var label: String = CARDINALS[norm_deg]
				var is_primary: bool = (norm_deg % 90) == 0
				var col: Color = Color(0.98, 0.99, 1.0, edge_fade) if is_primary else Color(0.68, 0.73, 0.81, edge_fade * 0.9)
				draw_string(font, Vector2(x - 14.0, 17.0), label, HORIZONTAL_ALIGNMENT_CENTER, 28.0, 12 if is_primary else 10, col)
			else:
				draw_line(Vector2(x, 18.0), Vector2(x, 24.0), Color(1.0, 1.0, 1.0, 0.25 * edge_fade), 1.0, true)
		deg_val += 15

	# Center crimson heading notch + numeric heading readout
	draw_line(Vector2(center_x, 0.0), Vector2(center_x, 6.0), Color(0.95, 0.16, 0.20, 0.95), 2.0, true)
	var heading_str: String = "%03d" % (int(round(heading_deg)) % 360)
	draw_string(font, Vector2(center_x - 20.0, 38.0), heading_str, HORIZONTAL_ALIGNMENT_CENTER, 40.0, 10, Color(0.75, 0.80, 0.88, 0.85))
