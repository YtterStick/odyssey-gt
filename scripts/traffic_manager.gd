class_name TrafficManager
extends Node3D

## Spawns and drives lightweight AI traffic cars along the RoadGenerator circuit
## in both forward and oncoming lanes so the highway feels alive.

@export var car_count: int = 16
@export var min_speed_mps: float = 16.0
@export var max_speed_mps: float = 27.0
@export var lane_offsets: PackedFloat32Array = PackedFloat32Array([-6.2, -2.1, 2.1, 6.2])
@export var traffic_seed: int = 404

const CAR_COLORS: Array = [
	Color(0.92, 0.93, 0.95),
	Color(0.14, 0.15, 0.18),
	Color(0.66, 0.68, 0.72),
	Color(0.10, 0.22, 0.44),
	Color(0.68, 0.11, 0.12),
	Color(0.82, 0.80, 0.74),
	Color(0.24, 0.26, 0.30),
]

var _road_curve: Curve3D
var _curve_length: float = 0.0
var _cars: Array = []
var _car_dists: PackedFloat32Array = PackedFloat32Array()
var _car_speeds: PackedFloat32Array = PackedFloat32Array()
var _car_lanes: PackedFloat32Array = PackedFloat32Array()
var _car_dirs: PackedFloat32Array = PackedFloat32Array()


func _ready() -> void:
	call_deferred(&"_init_traffic")


func _init_traffic() -> void:
	_build_road_curve()
	if _road_curve == null or _curve_length < 40.0:
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = traffic_seed

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.06, 0.08, 0.11, 1.0)
	glass_mat.metallic = 0.25
	glass_mat.roughness = 0.08

	var wheel_mat := StandardMaterial3D.new()
	wheel_mat.albedo_color = Color(0.08, 0.08, 0.09, 1.0)
	wheel_mat.roughness = 0.85

	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(1.0, 0.98, 0.92, 1.0)
	head_mat.emission_enabled = true
	head_mat.emission = Color(1.0, 0.96, 0.88)
	head_mat.emission_energy_multiplier = 2.6

	var tail_mat := StandardMaterial3D.new()
	tail_mat.albedo_color = Color(0.85, 0.05, 0.05, 1.0)
	tail_mat.emission_enabled = true
	tail_mat.emission = Color(1.0, 0.08, 0.04)
	tail_mat.emission_energy_multiplier = 3.0

	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(1.88, 0.68, 4.45)

	var cabin_mesh := BoxMesh.new()
	cabin_mesh.size = Vector3(1.62, 0.56, 2.25)

	var wheel_mesh := CylinderMesh.new()
	wheel_mesh.top_radius = 0.34
	wheel_mesh.bottom_radius = 0.34
	wheel_mesh.height = 0.26
	wheel_mesh.radial_segments = 12

	var light_mesh := BoxMesh.new()
	light_mesh.size = Vector3(0.42, 0.14, 0.08)

	var col_shape := BoxShape3D.new()
	col_shape.size = Vector3(1.9, 1.3, 4.5)

	var count: int = maxi(car_count, 1)
	var spacing: float = _curve_length / float(count)

	for i: int in range(count):
		var start_dist: float = fposmod(float(i) * spacing + rng.randf_range(0.0, spacing * 0.35), _curve_length)
		# Keep a wide 65m clear zone around player SpawnPoint (0, 0, 0)
		var check_pt: Vector3 = _road_curve.sample_baked(start_dist)
		if Vector2(check_pt.x, check_pt.z).length() < 65.0:
			start_dist = fposmod(start_dist + 90.0, _curve_length)

		var lane_idx: int = i % lane_offsets.size()
		var lane_x: float = lane_offsets[lane_idx]
		var dir: float = 1.0 if lane_x > 0.0 else -1.0
		var speed: float = rng.randf_range(min_speed_mps, max_speed_mps)

		var car_body := AnimatableBody3D.new()
		car_body.name = "TrafficCar_%02d" % i
		car_body.sync_to_physics = false

		var paint_mat := StandardMaterial3D.new()
		paint_mat.albedo_color = CAR_COLORS[rng.randi_range(0, CAR_COLORS.size() - 1)] as Color
		paint_mat.metallic = 0.35
		paint_mat.roughness = 0.22
		paint_mat.clearcoat_enabled = true
		paint_mat.clearcoat = 0.9

		var chassis := MeshInstance3D.new()
		chassis.mesh = body_mesh
		chassis.material_override = paint_mat
		chassis.position = Vector3(0.0, 0.62, 0.0)
		car_body.add_child(chassis)

		var cabin := MeshInstance3D.new()
		cabin.mesh = cabin_mesh
		cabin.material_override = glass_mat
		cabin.position = Vector3(0.0, 1.16, -0.18)
		car_body.add_child(cabin)

		var w_positions: Array = [
			Vector3(0.88, 0.34, 1.36),
			Vector3(-0.88, 0.34, 1.36),
			Vector3(0.88, 0.34, -1.36),
			Vector3(-0.88, 0.34, -1.36),
		]
		for wp_var: Variant in w_positions:
			var wm := MeshInstance3D.new()
			wm.mesh = wheel_mesh
			wm.material_override = wheel_mat
			wm.position = wp_var as Vector3
			wm.rotation.z = PI * 0.5
			car_body.add_child(wm)

		for sx: float in [-0.62, 0.62]:
			var hl := MeshInstance3D.new()
			hl.mesh = light_mesh
			hl.material_override = head_mat
			hl.position = Vector3(sx, 0.68, 2.22)
			car_body.add_child(hl)

			var tl := MeshInstance3D.new()
			tl.mesh = light_mesh
			tl.material_override = tail_mat
			tl.position = Vector3(sx, 0.72, -2.22)
			car_body.add_child(tl)

		var col := CollisionShape3D.new()
		col.shape = col_shape
		col.position = Vector3(0.0, 0.78, 0.0)
		car_body.add_child(col)

		# Position BEFORE adding to scene tree so it never spawns at (0,0,0) inside the player car
		car_body.transform = _compute_car_transform(start_dist, lane_x, dir)
		add_child(car_body)
		_cars.append(car_body)
		_car_dists.append(start_dist)
		_car_speeds.append(speed)
		_car_lanes.append(lane_x)
		_car_dirs.append(dir)


func _physics_process(delta: float) -> void:
	if _road_curve == null or _cars.is_empty():
		return
	for i: int in range(_cars.size()):
		var next_d: float = fposmod(_car_dists[i] + _car_speeds[i] * _car_dirs[i] * delta, _curve_length)
		_car_dists[i] = next_d
		var car: Node3D = _cars[i] as Node3D
		if car != null:
			car.global_transform = _compute_car_transform(next_d, _car_lanes[i], _car_dirs[i])


func _compute_car_transform(d: float, lane_x: float, dir: float) -> Transform3D:
	var p_curr: Vector3 = _road_curve.sample_baked(d)
	var p_ahead: Vector3 = _road_curve.sample_baked(fposmod(d + 2.5 * dir, _curve_length))
	var fwd: Vector3 = p_ahead - p_curr
	if fwd.length_squared() < 0.0001:
		return Transform3D(Basis.IDENTITY, p_curr + Vector3(0.0, 0.06, 0.0))
	fwd = fwd.normalized()
	var right: Vector3 = Vector3.UP.cross(fwd).normalized()
	var up_vec: Vector3 = fwd.cross(right).normalized()
	var lane_offset_world: Vector3 = right * (lane_x * dir)
	return Transform3D(Basis(right, up_vec, fwd).orthonormalized(), p_curr + lane_offset_world + Vector3(0.0, 0.06, 0.0))


func _build_road_curve() -> void:
	var root: Node = get_parent()
	if root == null:
		return
	var road_points: Array = []
	_find_road_points(root, road_points)
	if road_points.size() < 2:
		return

	# Walk connected loop starting from first RoadPoint
	var ordered: Array = []
	var visited: Dictionary = {}
	var curr: Node3D = road_points[0] as Node3D
	while curr != null and not visited.has(curr):
		visited[curr] = true
		ordered.append(curr)
		var next_p: Variant = curr.get(&"next_pt_init")
		if next_p is NodePath and not (next_p as NodePath).is_empty():
			curr = curr.get_node_or_null(next_p as NodePath) as Node3D
		else:
			break

	if ordered.size() < 2:
		return

	var curve := Curve3D.new()
	curve.bake_interval = 2.0
	for rp_var: Variant in ordered:
		var rp: Node3D = rp_var as Node3D
		var fwd: Vector3 = rp.global_transform.basis.z.normalized()
		var p_in: Vector3 = -fwd * float(rp.get(&"prior_mag"))
		var p_out: Vector3 = fwd * float(rp.get(&"next_mag"))
		curve.add_point(rp.global_position, p_in, p_out)

	# Close the loop cleanly back to point 0
	var first_rp: Node3D = ordered[0] as Node3D
	var first_fwd: Vector3 = first_rp.global_transform.basis.z.normalized()
	curve.add_point(
		first_rp.global_position,
		-first_fwd * float(first_rp.get(&"prior_mag")),
		first_fwd * float(first_rp.get(&"next_mag"))
	)

	_road_curve = curve
	_curve_length = curve.get_baked_length()


func _find_road_points(node: Node, out_points: Array) -> void:
	if node is Node3D and node.get_script() != null:
		var scr: Script = node.get_script() as Script
		if scr != null and scr.resource_path.ends_with("road_point.gd"):
			out_points.append(node)
	for child: Node in node.get_children():
		_find_road_points(child, out_points)
