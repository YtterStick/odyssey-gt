@tool
class_name DrivingMinimap
extends Control

## Heading-up automotive GPS minimap rendering RoadGenerator paths.

@export var view_radius_meters: float = 240.0
@export var curve_samples_per_segment: int = 16

var player_pos: Vector2 = Vector2.ZERO:
	set(value):
		if player_pos != value:
			player_pos = value
			queue_redraw()

var player_heading: float = 0.0:
	set(value):
		if not is_equal_approx(player_heading, value):
			player_heading = value
			queue_redraw()

var _road_polylines: Array = []
var _roads_cached: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	call_deferred(&"_cache_road_network")


func refresh_roads() -> void:
	_roads_cached = false
	_cache_road_network()
	queue_redraw()


func _cache_road_network() -> void:
	if Engine.is_editor_hint():
		return
	var scene_root: Node = get_tree().current_scene
	if scene_root == null:
		return

	_road_polylines.clear()
	_collect_road_generator_paths(scene_root)
	_roads_cached = not _road_polylines.is_empty()
	queue_redraw()


func _collect_road_generator_paths(root: Node) -> void:
	var road_points: Array = []
	_find_road_points_recursive(root, road_points)
	if road_points.is_empty():
		return

	var samples: int = maxi(curve_samples_per_segment, 4)
	for rp_var: Variant in road_points:
		var rp: Node3D = rp_var as Node3D
		if rp == null:
			continue
		var next_path: Variant = rp.get(&"next_pt_init")
		if not (next_path is NodePath) or (next_path as NodePath).is_empty():
			continue
		var next_rp: Node3D = rp.get_node_or_null(next_path as NodePath) as Node3D
		if next_rp == null:
			continue

		var p0: Vector3 = rp.global_position
		var p1: Vector3 = next_rp.global_position
		var next_mag: float = float(rp.get(&"next_mag"))
		var prior_mag: float = float(next_rp.get(&"prior_mag"))
		var c0: Vector3 = p0 + rp.global_transform.basis.z.normalized() * next_mag
		var c1: Vector3 = p1 - next_rp.global_transform.basis.z.normalized() * prior_mag

		var poly := PackedVector2Array()
		poly.resize(samples + 1)
		for i: int in range(samples + 1):
			var t: float = float(i) / float(samples)
			var pt3: Vector3 = _eval_cubic_bezier(p0, c0, c1, p1, t)
			poly[i] = Vector2(pt3.x, pt3.z)
		_road_polylines.append(poly)


func _find_road_points_recursive(node: Node, out_points: Array) -> void:
	if node is Node3D and node.get_script() != null:
		var script_res: Script = node.get_script() as Script
		if script_res != null and script_res.resource_path.ends_with("road_point.gd"):
			out_points.append(node)
	for child: Node in node.get_children():
		_find_road_points_recursive(child, out_points)


func _eval_cubic_bezier(p0: Vector3, c0: Vector3, c1: Vector3, p1: Vector3, t: float) -> Vector3:
	var u: float = 1.0 - t
	var tt: float = t * t
	var uu: float = u * u
	var uuu: float = uu * u
	var ttt: float = tt * t
	return (uuu * p0) + (3.0 * uu * t * c0) + (3.0 * u * tt * c1) + (ttt * p1)


func _draw() -> void:
	if not _roads_cached and not Engine.is_editor_hint():
		_cache_road_network()

	var center: Vector2 = size * 0.5
	var map_radius: float = minf(size.x, size.y) * 0.5 - 2.0
	var px_per_meter: float = map_radius / maxf(view_radius_meters, 50.0)

	# Translucent obsidian GPS backing + subtle radar rings
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.035, 0.045, 0.06, 0.78), true)
	draw_circle(center, map_radius * 0.52, Color(1.0, 1.0, 1.0, 0.05), false, 1.0, true)
	draw_circle(center, map_radius * 0.92, Color(1.0, 1.0, 1.0, 0.07), false, 1.0, true)

	# Road polylines transformed to heading-up GPS coordinates
	if not _road_polylines.is_empty():
		var road_col := Color(0.86, 0.89, 0.94, 0.85)
		var road_outline := Color(0.08, 0.10, 0.13, 0.92)
		for poly_var: Variant in _road_polylines:
			var poly := poly_var as PackedVector2Array
			if poly.size() < 2:
				continue
			var screen_pts := PackedVector2Array()
			screen_pts.resize(poly.size())
			for i: int in range(poly.size()):
				var rel: Vector2 = (poly[i] - player_pos).rotated(-player_heading)
				screen_pts[i] = center + rel * px_per_meter
			draw_polyline(screen_pts, road_outline, 5.5, true)
			draw_polyline(screen_pts, road_col, 2.8, true)

	# Rotating North marker on radar ring
	var north_dir: Vector2 = Vector2(0.0, -1.0).rotated(-player_heading)
	var north_pt: Vector2 = center + north_dir * (map_radius - 10.0)
	draw_circle(north_pt, 7.0, Color(0.06, 0.08, 0.11, 0.9), true, -1.0, true)
	draw_string(
		ThemeDB.fallback_font,
		Vector2(north_pt.x - 6.0, north_pt.y + 3.5),
		"N",
		HORIZONTAL_ALIGNMENT_CENTER,
		12.0,
		9,
		Color(0.95, 0.22, 0.24, 1.0)
	)

	# Player car chevron pointing straight up
	var chevron := PackedVector2Array([
		center + Vector2(0.0, -7.5),
		center + Vector2(5.5, 5.5),
		center + Vector2(0.0, 2.5),
		center + Vector2(-5.5, 5.5),
	])
	draw_colored_polygon(chevron, Color(0.98, 0.99, 1.0, 1.0))

	# Crisp hairline frame + top crimson accent
	draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 1.0, 1.0, 0.16), false, 1.2)
	draw_line(Vector2(0.0, 1.0), Vector2(size.x, 1.0), Color(0.92, 0.14, 0.18, 0.9), 2.0)
