class_name DayNightCycle
extends Node3D

## Lightweight day/night cycle blending DirectionalLight3D and ProceduralSkyMaterial.

signal night_state_changed(is_night: bool)

@export_group("Scene References")
@export var sun: DirectionalLight3D
@export var world_environment: WorldEnvironment

@export_group("Cycle Timing")
@export var day_duration_seconds: float = 300.0
@export_range(0.0, 1.0, 0.001) var time_of_day: float = 0.35

@export_group("Sun & Moon Settings")
@export var day_sun_energy: float = 1.65
@export var day_sun_color: Color = Color(1.0, 0.91, 0.76)
@export var sunset_sun_color: Color = Color(1.0, 0.62, 0.28)
@export var sun_azimuth_rad: float = 2.46
@export var moon_light_energy: float = 0.36
@export var moon_light_color: Color = Color(0.54, 0.68, 0.96)

@export_group("Sky Colors")
@export var day_top_color: Color = Color(0.42, 0.62, 0.84)
@export var day_horizon_color: Color = Color(0.95, 0.88, 0.76)
@export var sunset_top_color: Color = Color(0.32, 0.36, 0.56)
@export var sunset_horizon_color: Color = Color(0.98, 0.56, 0.28)
@export var night_top_color: Color = Color(0.05, 0.08, 0.18)
@export var night_horizon_color: Color = Color(0.11, 0.17, 0.31)

var _sky_material: ProceduralSkyMaterial
var _is_night: bool = false


func _ready() -> void:
	if world_environment != null and world_environment.environment != null:
		var env_sky: Sky = world_environment.environment.sky
		if env_sky != null and env_sky.sky_material is ProceduralSkyMaterial:
			_sky_material = env_sky.sky_material as ProceduralSkyMaterial

	var sun_angle: float = (time_of_day - 0.25) * TAU
	var initial_elevation: float = sin(sun_angle)
	_is_night = initial_elevation < 0.0
	_apply_cycle(initial_elevation, sun_angle)


func _process(delta: float) -> void:
	if day_duration_seconds > 0.0:
		time_of_day = wrapf(time_of_day + delta / day_duration_seconds, 0.0, 1.0)

	var sun_angle: float = (time_of_day - 0.25) * TAU
	var sun_elevation: float = sin(sun_angle)
	_apply_cycle(sun_elevation, sun_angle)

	var currently_night: bool = sun_elevation < 0.0
	if currently_night != _is_night:
		_is_night = currently_night
		night_state_changed.emit(_is_night)


func _apply_cycle(sun_elevation: float, sun_angle: float) -> void:
	var day_factor: float = clampf((sun_elevation + 0.1) / 0.45, 0.0, 1.0)
	var horizon_factor: float = 1.0 - clampf(absf(sun_elevation) / 0.25, 0.0, 1.0)

	if sun != null:
		sun.visible = true
		sun.rotation.y = sun_azimuth_rad
		if sun_elevation >= 0.0:
			sun.rotation.x = -sun_angle
			sun.light_energy = day_sun_energy * clampf(sun_elevation * 4.0, 0.15, 1.0)
			sun.light_color = day_sun_color.lerp(sunset_sun_color, horizon_factor)
		else:
			var night_t: float = clampf((-sun_elevation) * 5.0, 0.0, 1.0)
			sun.rotation.x = -clampf(-sun_elevation * 1.1 + 0.35, 0.35, 1.15)
			sun.light_energy = lerpf(day_sun_energy * 0.15, moon_light_energy * clampf((-sun_elevation) * 4.0, 0.35, 1.0), night_t)
			sun.light_color = sunset_sun_color.lerp(moon_light_color, night_t)

	if _sky_material != null:
		var base_top: Color = night_top_color.lerp(day_top_color, day_factor)
		var base_horizon: Color = night_horizon_color.lerp(day_horizon_color, day_factor)
		var blended_horizon: Color = base_horizon.lerp(sunset_horizon_color, horizon_factor)
		_sky_material.sky_top_color = base_top.lerp(sunset_top_color, horizon_factor * 0.65)
		_sky_material.sky_horizon_color = blended_horizon
		_sky_material.ground_horizon_color = blended_horizon
		_sky_material.ground_bottom_color = night_top_color.lerp(Color(0.48, 0.31, 0.21), day_factor)
		if world_environment != null and world_environment.environment != null:
			world_environment.environment.fog_light_color = blended_horizon
			world_environment.environment.ambient_light_energy = lerpf(0.65, 0.92, day_factor)
