class_name CarController
extends VehicleBody3D

## Smooth VehicleBody3D controller for desktop and mobile Compatibility rendering.

@export_group("Vehicle Stats")
@export var max_engine_force: float = 1800.0
@export var max_brake_force: float = 65.0
@export_range(0.05, 1.0, 0.01) var max_steer_angle: float = 0.45

@export_group("Handling")
@export var steer_speed: float = 3.5
@export_range(0.05, 0.4, 0.01) var high_speed_steer_angle: float = 0.12
@export var steer_fade_speed_kmh: float = 180.0

@export_group("Drift Physics")
@export var drift_min_speed_kmh: float = 20.0
@export var drift_rear_grip: float = 1.02
@export var drift_front_grip: float = 2.85
@export_range(0.05, 0.8, 0.01) var drift_brake_ratio: float = 0.24
@export var drift_yaw_torque: float = 3600.0
@export var drift_max_yaw_rate: float = 2.1
@export var grip_recovery_speed: float = 4.2

@export_group("Lights")
@export var headlights: Node3D
@export var brake_lights_mesh: MeshInstance3D
@export var brake_light_surface_index: int = 0
@export var brake_light_emission_energy: float = 2.5

@export_group("Chase Camera")
@export var camera_pivot: Node3D
@export var camera_position_smoothing: float = 8.0
@export var camera_rotation_smoothing: float = 6.0
@export var base_fov: float = 62.0
@export var max_fov: float = 74.0
@export var fov_speed_kmh: float = 240.0

const CAMERA_MODE_NAMES: Array = ["CHASE", "FAR", "HOOD", "BUMPER"]

const GLASS_MATERIAL_NAMES: Array = [
	"nNissan_GTRTNR6_2017Window_Material1",
	"red_glass",
]

const PAINT_MATERIAL_NAMES: Array = [
	"nNissan_GTRTNR6_2017PaintTNR_Material1",
	"nNissan_GTRTNR6_2017Coloured_Material1",
]

var is_drifting: bool = false
var drift_intensity: float = 0.0
var camera_mode: int = 0

var _brake_material: BaseMaterial3D
var _taillight_materials: Array[BaseMaterial3D] = []
var _brake_lights_active: bool = false
var _chase_camera: Camera3D
var _spring_arm: SpringArm3D
var _base_spring_length: float = 5.4
var _base_spring_transform: Transform3D = Transform3D.IDENTITY
var _rear_wheels: Array = []
var _front_wheels: Array = []
var _base_rear_grip: float = 3.2
var _base_front_grip: float = 3.0
var _current_rear_grip: float = 3.2
var _reverse_cam_active: bool = false


func _ready() -> void:
	_normalize_car_model()
	_setup_car_materials(self)
	_setup_brake_material()
	_cache_wheels()
	_setup_camera_pivot()
	call_deferred(&"_connect_day_night_headlights")
	_register_with_game_manager()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_lights") and not event.is_echo():
		_toggle_headlights()
	elif event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.keycode == KEY_C:
			cycle_camera_mode()


func cycle_camera_mode() -> String:
	camera_mode = (camera_mode + 1) % CAMERA_MODE_NAMES.size()
	_apply_camera_mode()
	return get_camera_mode_name()


func get_camera_mode_name() -> String:
	return str(CAMERA_MODE_NAMES[camera_mode])


func _physics_process(delta: float) -> void:
	var steer_input: float = Input.get_axis(&"steer_right", &"steer_left")
	var speed_kmh: float = linear_velocity.length() * 3.6
	var local_vel: Vector3 = global_basis.inverse() * linear_velocity
	var lateral_speed: float = absf(local_vel.x)

	var is_braking: bool = Input.is_action_pressed(&"brake")
	var throttle_input: float = Input.get_axis(&"drive_back", &"drive_forward")

	# Brake-initiated racing drift when braking + steering while moving
	var initiate_drift: bool = (
		is_braking
		and speed_kmh >= drift_min_speed_kmh
		and absf(steer_input) > 0.12
	)
	var sustain_drift: bool = (
		is_drifting
		and lateral_speed > 2.2
		and speed_kmh >= 16.0
		and (is_braking or throttle_input > 0.15)
	)
	is_drifting = initiate_drift or sustain_drift

	var speed_t: float = clampf(speed_kmh / maxf(steer_fade_speed_kmh, 1.0), 0.0, 1.0)
	var effective_steer_angle: float = lerpf(max_steer_angle, high_speed_steer_angle, speed_t)
	if is_drifting:
		effective_steer_angle = maxf(effective_steer_angle, max_steer_angle * 0.82)
	var target_steer: float = steer_input * effective_steer_angle
	var active_steer_speed: float = steer_speed * (1.45 if is_drifting else 1.0)
	steering = move_toward(steering, target_steer, active_steer_speed * delta)

	# Adjust rear wheel friction slip & brake bias for real controllable power-slides
	var target_rear_grip: float = drift_rear_grip if initiate_drift else (
		lerpf(_base_rear_grip, drift_rear_grip, 0.72) if is_drifting else _base_rear_grip
	)
	var grip_rate: float = 9.0 if target_rear_grip < _current_rear_grip else grip_recovery_speed
	_current_rear_grip = move_toward(_current_rear_grip, target_rear_grip, grip_rate * delta)
	_apply_wheel_grip(_current_rear_grip, drift_front_grip if is_drifting else _base_front_grip)

	if initiate_drift:
		brake = max_brake_force * drift_brake_ratio
		engine_force = maxf(throttle_input, 0.22) * max_engine_force * 0.85
		if absf(angular_velocity.y) < drift_max_yaw_rate:
			var speed_scale: float = clampf(speed_kmh / 85.0, 0.45, 1.25)
			apply_torque(Vector3.UP * (steer_input * drift_yaw_torque * speed_scale))
	elif is_braking:
		brake = max_brake_force
		engine_force = 0.0
	else:
		brake = 0.0
		engine_force = throttle_input * max_engine_force

	# Soft yaw stabilization so drifts stay wide and controllable instead of spinning out
	if is_drifting and absf(angular_velocity.y) > drift_max_yaw_rate:
		angular_velocity.y = move_toward(angular_velocity.y, signf(angular_velocity.y) * drift_max_yaw_rate, 4.5 * delta)

	# Compute normalized drift intensity (0..1) for audio, smoke, and camera lead
	var target_drift_int: float = 0.0
	if is_drifting:
		target_drift_int = clampf(maxf(lateral_speed / 7.5, 0.45 if initiate_drift else 0.0), 0.0, 1.0)
	elif lateral_speed > 2.4 and speed_kmh > 25.0:
		target_drift_int = clampf((lateral_speed - 2.4) / 7.0, 0.0, 0.75)
	drift_intensity = lerpf(drift_intensity, target_drift_int, 1.0 - exp(-10.0 * delta))

	# Auto-reverse camera state hysteresis (swings around when reversing)
	if local_vel.z < -2.2:
		_reverse_cam_active = true
	elif local_vel.z > 1.2:
		_reverse_cam_active = false

	_set_brake_lights(is_braking)
	_update_camera_pivot(delta)


func _toggle_headlights() -> void:
	if headlights != null:
		headlights.visible = not headlights.visible


func _setup_brake_material() -> void:
	if brake_lights_mesh == null:
		return

	var active_mat: Material = brake_lights_mesh.get_active_material(brake_light_surface_index)
	if active_mat is BaseMaterial3D:
		var unique_mat: BaseMaterial3D = active_mat.duplicate() as BaseMaterial3D
		brake_lights_mesh.set_surface_override_material(brake_light_surface_index, unique_mat)
		_brake_material = unique_mat
		_brake_material.emission_enabled = false


func _set_brake_lights(active: bool) -> void:
	if active == _brake_lights_active:
		return
	_brake_lights_active = active

	var energy: float = brake_light_emission_energy if active else 0.0
	if _brake_material != null:
		_brake_material.emission_enabled = active
		_brake_material.emission_energy_multiplier = energy

	for mat: BaseMaterial3D in _taillight_materials:
		if mat != null:
			mat.emission_enabled = active
			mat.emission_energy_multiplier = energy


func _cache_wheels() -> void:
	_front_wheels.clear()
	_rear_wheels.clear()
	for child: Node in get_children():
		if child is VehicleWheel3D:
			var w := child as VehicleWheel3D
			if w.use_as_steering:
				_front_wheels.append(w)
				_base_front_grip = w.wheel_friction_slip
			else:
				_rear_wheels.append(w)
				_base_rear_grip = w.wheel_friction_slip
	_current_rear_grip = _base_rear_grip


func _apply_wheel_grip(rear_grip: float, front_grip: float) -> void:
	for w_var: Variant in _rear_wheels:
		var w: VehicleWheel3D = w_var as VehicleWheel3D
		if w != null:
			w.wheel_friction_slip = rear_grip
	for w_var: Variant in _front_wheels:
		var w: VehicleWheel3D = w_var as VehicleWheel3D
		if w != null:
			w.wheel_friction_slip = front_grip


func _setup_camera_pivot() -> void:
	if camera_pivot == null:
		return
	camera_pivot.top_level = true
	camera_pivot.global_transform = global_transform

	var body_rid: RID = get_rid()
	for child: Node in camera_pivot.get_children():
		if child is SpringArm3D:
			_spring_arm = child as SpringArm3D
			_spring_arm.add_excluded_object(body_rid)
			_base_spring_length = _spring_arm.spring_length
			_base_spring_transform = _spring_arm.transform

	_chase_camera = _find_camera(camera_pivot)
	if _chase_camera != null:
		_chase_camera.fov = base_fov
	_apply_camera_mode()


func _apply_camera_mode() -> void:
	if _spring_arm == null:
		return
	match camera_mode:
		0: # CHASE
			_spring_arm.transform = _base_spring_transform
			_spring_arm.spring_length = _base_spring_length
		1: # FAR
			_spring_arm.transform = _base_spring_transform
			_spring_arm.position.y = _base_spring_transform.origin.y + 0.55
			_spring_arm.spring_length = _base_spring_length + 2.1
		2: # HOOD
			_spring_arm.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 1.24, 0.72))
			_spring_arm.spring_length = 0.0
		3: # BUMPER
			_spring_arm.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.58, 2.25))
			_spring_arm.spring_length = 0.0


func _find_camera(root: Node) -> Camera3D:
	if root is Camera3D:
		return root as Camera3D
	for child: Node in root.get_children():
		var found: Camera3D = _find_camera(child)
		if found != null:
			return found
	return null


func _normalize_car_model() -> void:
	var car_model := get_node_or_null("CarModel") as Node3D
	if car_model == null:
		return

	car_model.visible = true
	var bounds: AABB = _compute_local_aabb(car_model)
	var max_dim: float = maxf(bounds.size.z, bounds.size.x)
	if max_dim > 0.0001 and (max_dim < 3.5 or max_dim > 5.5):
		var scale_factor: float = 4.55 / max_dim
		car_model.scale *= scale_factor
		bounds = _compute_local_aabb(car_model)

	if bounds.size.length_squared() > 0.0001:
		var center: Vector3 = bounds.get_center()
		car_model.position.x -= center.x
		car_model.position.z -= center.z
		car_model.position.y -= bounds.position.y


func _compute_local_aabb(root: Node3D) -> AABB:
	var to_car: Transform3D = global_transform.affine_inverse()
	var state := {"has_bounds": false, "aabb": AABB()}
	_accumulate_aabb(root, to_car, state)
	return state["aabb"] as AABB


func _accumulate_aabb(node: Node, to_car: Transform3D, state: Dictionary) -> void:
	if node is MeshInstance3D:
		var mesh_inst := node as MeshInstance3D
		if mesh_inst.mesh != null:
			var local_aabb: AABB = mesh_inst.get_aabb()
			var xform: Transform3D = to_car * mesh_inst.global_transform
			for corner_idx: int in range(8):
				var pt: Vector3 = xform * local_aabb.get_endpoint(corner_idx)
				if not state["has_bounds"]:
					state["aabb"] = AABB(pt, Vector3.ZERO)
					state["has_bounds"] = true
				else:
					state["aabb"] = (state["aabb"] as AABB).expand(pt)

	for child: Node in node.get_children():
		_accumulate_aabb(child, to_car, state)


func _setup_car_materials(node: Node) -> void:
	if node is MeshInstance3D and node != brake_lights_mesh:
		var mesh_inst := node as MeshInstance3D
		if mesh_inst.mesh != null:
			var surface_count: int = mesh_inst.mesh.get_surface_count()
			for i: int in range(surface_count):
				var active_mat: Material = mesh_inst.get_active_material(i)
				if not (active_mat is BaseMaterial3D):
					continue

				var mat_name: String = active_mat.resource_name
				if mat_name in GLASS_MATERIAL_NAMES:
					var glass_mat := active_mat.duplicate() as BaseMaterial3D
					glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					if mat_name == "red_glass":
						glass_mat.albedo_color = Color(0.85, 0.04, 0.04, 0.35)
						glass_mat.roughness = 0.12
						glass_mat.emission = Color(1.0, 0.06, 0.02)
						glass_mat.emission_enabled = false
						glass_mat.emission_energy_multiplier = 0.0
						_taillight_materials.append(glass_mat)
					else:
						var col: Color = glass_mat.albedo_color
						col.a = 0.35
						glass_mat.albedo_color = col
						glass_mat.roughness = 0.08
						glass_mat.metallic = 0.15
					mesh_inst.set_surface_override_material(i, glass_mat)
				elif mat_name in PAINT_MATERIAL_NAMES or mat_name.contains("Paint"):
					var paint_mat := active_mat.duplicate() as BaseMaterial3D
					paint_mat.clearcoat_enabled = true
					paint_mat.clearcoat = 1.0
					paint_mat.clearcoat_roughness = 0.08
					paint_mat.roughness = 0.15
					mesh_inst.set_surface_override_material(i, paint_mat)

	for child: Node in node.get_children():
		_setup_car_materials(child)


func _connect_day_night_headlights() -> void:
	var search_root: Node = get_tree().current_scene
	if search_root == null:
		search_root = get_parent()
	if search_root == null:
		return
	var dnc := search_root.find_child("DayNightCycle", true, false) as DayNightCycle
	if dnc != null:
		dnc.night_state_changed.connect(_on_night_state_changed)
		var is_night_now: bool = sin((dnc.time_of_day - 0.25) * TAU) < 0.0
		_on_night_state_changed(is_night_now)


func _on_night_state_changed(is_night: bool) -> void:
	if headlights != null:
		headlights.visible = is_night


func _register_with_game_manager() -> void:
	var gm: Node = get_node_or_null("/root/GameManager")
	if gm == null:
		return
	var current_active: Variant = gm.get(&"active_car")
	if not (current_active is Node3D) or not is_instance_valid(current_active):
		if gm.has_method(&"register_active_car"):
			gm.call(&"register_active_car", self)


func _update_camera_pivot(delta: float) -> void:
	if camera_pivot == null:
		return

	# Hood / Bumper cameras stay rigidly locked to the car chassis (with reverse look-back)
	if camera_mode >= 2:
		camera_pivot.global_position = global_position
		if _reverse_cam_active:
			camera_pivot.global_basis = global_basis.rotated(Vector3.UP, PI)
		else:
			camera_pivot.global_basis = global_basis
	else:
		var pos_weight: float = 1.0 - exp(-camera_position_smoothing * delta)
		var rot_smooth: float = camera_rotation_smoothing * (0.72 if is_drifting else 1.0)
		var rot_weight: float = 1.0 - exp(-rot_smooth * delta)

		camera_pivot.global_position = camera_pivot.global_position.lerp(global_position, pos_weight)

		var current_quat: Quaternion = camera_pivot.global_basis.get_rotation_quaternion()
		var flat_fwd := Vector3(global_basis.z.x, 0.0, global_basis.z.z)
		if flat_fwd.length_squared() > 0.0001:
			flat_fwd = flat_fwd.normalized()

			# Auto-swing 180 deg when reversing so you clearly see behind the car
			if _reverse_cam_active:
				flat_fwd = -flat_fwd
			elif drift_intensity > 0.08:
				# Blend toward velocity direction during drifts for cinematic sideways angle
				var flat_vel := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
				if flat_vel.length_squared() > 4.0:
					flat_fwd = flat_fwd.lerp(flat_vel.normalized(), drift_intensity * 0.48).normalized()

			var right_x: Vector3 = Vector3.UP.cross(flat_fwd).normalized()
			var level_basis := Basis(right_x, Vector3.UP, flat_fwd)
			var target_quat: Quaternion = level_basis.get_rotation_quaternion()
			camera_pivot.global_basis = Basis(current_quat.slerp(target_quat, rot_weight)).orthonormalized()

	if _chase_camera != null:
		var speed_kmh: float = linear_velocity.length() * 3.6
		var speed_t: float = clampf(speed_kmh / maxf(fov_speed_kmh, 1.0), 0.0, 1.0)
		var drift_fov_boost: float = drift_intensity * 4.5
		var target_fov: float = lerpf(base_fov, max_fov, speed_t) + drift_fov_boost
		_chase_camera.fov = lerpf(_chase_camera.fov, target_fov, 1.0 - exp(-6.0 * delta))
