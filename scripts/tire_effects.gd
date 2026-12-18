class_name TireEffects
extends Node3D

## Reactive tire drift smoke and desert canyon dust trails for VehicleBody3D.

@export_group("Trigger Thresholds")
@export_range(0.05, 0.9, 0.01) var skid_smoke_threshold: float = 0.22
@export var drift_lateral_speed: float = 3.2
@export var brake_smoke_speed_kmh: float = 22.0
@export var dust_start_speed_kmh: float = 55.0

@export_group("Appearance")
@export var smoke_color: Color = Color(0.90, 0.88, 0.85, 0.52)
@export var dust_color: Color = Color(0.76, 0.56, 0.40, 0.32)
@export var particles_per_wheel: int = 24
@export var particle_lifetime: float = 0.85

var _vehicle: VehicleBody3D
var _wheels: Array = []
var _emitters: Array = []
var _emitter_materials: Array = []
var _shared_mesh: QuadMesh
var _shared_alpha_tex: GradientTexture2D


func _ready() -> void:
	_vehicle = get_parent() as VehicleBody3D
	if _vehicle == null:
		return

	_build_shared_resources()
	_attach_wheel_emitters()


func _physics_process(_delta: float) -> void:
	if _vehicle == null or _wheels.is_empty():
		return

	var vel: Vector3 = _vehicle.linear_velocity
	var speed_kmh: float = vel.length() * 3.6
	var local_vel: Vector3 = _vehicle.global_basis.inverse() * vel
	var lateral_speed: float = absf(local_vel.x)
	var is_hard_braking: bool = _vehicle.brake > 10.0 and speed_kmh >= brake_smoke_speed_kmh
	var ctrl_drifting: bool = false
	var ctrl_drift_int: float = 0.0
	if _vehicle is CarController:
		var cc := _vehicle as CarController
		ctrl_drifting = cc.is_drifting
		ctrl_drift_int = cc.drift_intensity
	var is_drifting: bool = ctrl_drifting or (lateral_speed >= drift_lateral_speed and speed_kmh >= 18.0)

	for i: int in range(_wheels.size()):
		var wheel: VehicleWheel3D = _wheels[i] as VehicleWheel3D
		var emitter: GPUParticles3D = _emitters[i] as GPUParticles3D
		var proc_mat: ParticleProcessMaterial = _emitter_materials[i] as ParticleProcessMaterial
		if wheel == null or emitter == null or proc_mat == null:
			continue

		if not wheel.is_in_contact():
			emitter.emitting = false
			continue

		var contact_pt: Vector3 = wheel.get_contact_point()
		emitter.global_position = contact_pt + Vector3(0.0, 0.08, 0.0)

		var skid_amount: float = 1.0 - clampf(wheel.get_skidinfo(), 0.0, 1.0)
		var is_rear: bool = not wheel.use_as_steering

		var smoke_active: bool = (
			(skid_amount >= skid_smoke_threshold and speed_kmh >= 10.0)
			or (is_drifting and is_rear)
			or is_hard_braking
		)
		var dust_active: bool = is_rear and speed_kmh >= dust_start_speed_kmh

		if smoke_active:
			var intensity: float = clampf(
				maxf(maxf(skid_amount, lateral_speed / 9.0), ctrl_drift_int),
				0.42,
				1.0
			)
			proc_mat.color = Color(
				smoke_color.r,
				smoke_color.g,
				smoke_color.b,
				smoke_color.a * intensity
			)
			emitter.amount_ratio = clampf(0.45 + intensity * 0.55, 0.45, 1.0)
			emitter.emitting = true
		elif dust_active:
			var dust_t: float = clampf((speed_kmh - dust_start_speed_kmh) / 110.0, 0.15, 0.75)
			proc_mat.color = Color(
				dust_color.r,
				dust_color.g,
				dust_color.b,
				dust_color.a * dust_t
			)
			emitter.amount_ratio = clampf(0.25 + dust_t * 0.45, 0.25, 0.7)
			emitter.emitting = true
		else:
			emitter.emitting = false


func _build_shared_resources() -> void:
	var radial_grad := Gradient.new()
	radial_grad.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	radial_grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.9),
		Color(1.0, 1.0, 1.0, 0.42),
		Color(1.0, 1.0, 1.0, 0.0),
	])

	_shared_alpha_tex = GradientTexture2D.new()
	_shared_alpha_tex.gradient = radial_grad
	_shared_alpha_tex.width = 64
	_shared_alpha_tex.height = 64
	_shared_alpha_tex.fill = GradientTexture2D.FILL_RADIAL
	_shared_alpha_tex.fill_from = Vector2(0.5, 0.5)
	_shared_alpha_tex.fill_to = Vector2(0.5, 0.0)

	var quad_mat := StandardMaterial3D.new()
	quad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	quad_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	quad_mat.billboard_keep_scale = true
	quad_mat.vertex_color_use_as_albedo = true
	quad_mat.albedo_texture = _shared_alpha_tex
	quad_mat.roughness = 1.0
	quad_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	_shared_mesh = QuadMesh.new()
	_shared_mesh.size = Vector2(0.85, 0.85)
	_shared_mesh.material = quad_mat


func _attach_wheel_emitters() -> void:
	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 0.42))
	scale_curve.add_point(Vector2(0.35, 1.05))
	scale_curve.add_point(Vector2(1.0, 1.95))
	var scale_tex := CurveTexture.new()
	scale_tex.curve = scale_curve

	var alpha_grad := Gradient.new()
	alpha_grad.offsets = PackedFloat32Array([0.0, 0.18, 0.65, 1.0])
	alpha_grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.0),
		Color(1.0, 1.0, 1.0, 0.95),
		Color(1.0, 1.0, 1.0, 0.48),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	var color_ramp := GradientTexture1D.new()
	color_ramp.gradient = alpha_grad

	for child: Node in _vehicle.get_children():
		if not (child is VehicleWheel3D):
			continue
		var wheel: VehicleWheel3D = child as VehicleWheel3D

		var proc_mat := ParticleProcessMaterial.new()
		proc_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		proc_mat.emission_sphere_radius = 0.14
		proc_mat.direction = Vector3(0.0, 1.0, 0.0)
		proc_mat.spread = 55.0
		proc_mat.initial_velocity_min = 0.35
		proc_mat.initial_velocity_max = 1.25
		proc_mat.gravity = Vector3(0.0, 0.65, 0.0)
		proc_mat.damping_min = 1.1
		proc_mat.damping_max = 1.9
		proc_mat.angle_min = -180.0
		proc_mat.angle_max = 180.0
		proc_mat.scale_curve = scale_tex
		proc_mat.color_ramp = color_ramp
		proc_mat.color = smoke_color

		var emitter := GPUParticles3D.new()
		emitter.name = "%s_Particles" % wheel.name
		emitter.top_level = true
		emitter.local_coords = false
		emitter.emitting = false
		emitter.amount = maxi(particles_per_wheel, 8)
		emitter.lifetime = particle_lifetime
		emitter.randomness = 0.25
		emitter.process_material = proc_mat
		emitter.draw_pass_1 = _shared_mesh
		emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(emitter)

		_wheels.append(wheel)
		_emitters.append(emitter)
		_emitter_materials.append(proc_mat)
