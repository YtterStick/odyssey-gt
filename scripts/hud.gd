class_name DrivingHUD
extends CanvasLayer

## Motorsport driving HUD with radial tachometer, compass tape, clock pill, and showroom garage.

@export var day_night_cycle: DayNightCycle
@export var max_bar_speed_kmh: float = 285.0

const GEAR_MAX_SPEEDS: Array = [0.0, 58.0, 98.0, 142.0, 188.0, 232.0, 285.0]

@onready var time_label: Label = $Root/TopLeftPill/HBox/Margin/Content/TimeLabel
@onready var phase_label: Label = $Root/TopLeftPill/HBox/Margin/Content/PhaseLabel
@onready var car_name_label: Label = $Root/TopLeftPill/HBox/Margin/Content/CarNameLabel
@onready var compass_bar: CompassBar = $Root/CompassBar
@onready var minimap: DrivingMinimap = $Root/Minimap
@onready var lights_button: Button = $Root/TopRightActions/LightsButton
@onready var garage_button: Button = $Root/TopRightActions/GarageButton
@onready var tachometer_gauge: TachometerGauge = $Root/TachometerGauge
@onready var garage_overlay: Control = $Root/GarageOverlay
@onready var car_list_container: VBoxContainer = $Root/GarageOverlay/Center/GarageCard/CardStack/Margin/Layout/CarScroll/CarListContainer
@onready var empty_garage_label: Label = $Root/GarageOverlay/Center/GarageCard/CardStack/Margin/Layout/EmptyGarageLabel
@onready var close_garage_button: Button = $Root/GarageOverlay/Center/GarageCard/CardStack/Margin/Layout/HeaderRow/CloseButton

var _game_manager: Node
var _last_displayed_minute: int = -1
var _last_lights_on: bool = false
var _smoothed_rpm: float = 0.11
var _smoothed_throttle: float = 0.0
var _smoothed_brake: float = 0.0
var _car_button_style_normal: StyleBoxFlat
var _car_button_style_hover: StyleBoxFlat
var _car_button_style_pressed: StyleBoxFlat
var _camera_button: Button


func _ready() -> void:
	_create_car_button_styles()

	_game_manager = get_node_or_null("/root/GameManager")
	if _game_manager != null and _game_manager.has_signal(&"car_switched"):
		_game_manager.connect(&"car_switched", _on_car_switched)

	if day_night_cycle == null and get_tree().current_scene != null:
		day_night_cycle = get_tree().current_scene.find_child("DayNightCycle", true, false) as DayNightCycle

	garage_button.pressed.connect(_on_garage_button_pressed)
	lights_button.pressed.connect(_on_lights_button_pressed)
	close_garage_button.pressed.connect(_close_garage)
	garage_overlay.gui_input.connect(_on_garage_overlay_gui_input)
	_setup_camera_button()

	garage_overlay.visible = false
	_refresh_active_car_label(_get_active_car())
	_update_time_display()


func _unhandled_input(event: InputEvent) -> void:
	if garage_overlay.visible and event.is_action_pressed(&"ui_cancel"):
		_close_garage()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_update_time_display()
	_update_telemetry(delta)
	_sync_lights_button_state()


func _update_time_display() -> void:
	if day_night_cycle == null:
		return

	var tod: float = wrapf(day_night_cycle.time_of_day, 0.0, 1.0)
	var total_minutes: int = int(floor(tod * 1440.0)) % 1440
	if total_minutes == _last_displayed_minute:
		return
	_last_displayed_minute = total_minutes

	var hours: int = total_minutes / 60
	var minutes: int = total_minutes % 60
	time_label.text = "%02d:%02d" % [hours, minutes]

	var sun_elev: float = sin((tod - 0.25) * TAU)
	if sun_elev < -0.05:
		phase_label.text = "NIGHT"
		phase_label.add_theme_color_override("font_color", Color(0.54, 0.68, 0.92))
	elif sun_elev < 0.22:
		phase_label.text = "DAWN" if tod < 0.5 else "DUSK"
		phase_label.add_theme_color_override("font_color", Color(0.96, 0.64, 0.36))
	else:
		phase_label.text = "DAY"
		phase_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.86))


func _update_telemetry(delta: float) -> void:
	var car: Node3D = _get_active_car()
	var speed_kmh: float = 0.0
	var forward_speed_kmh: float = 0.0

	if car is RigidBody3D:
		var vel: Vector3 = (car as RigidBody3D).linear_velocity
		speed_kmh = vel.length() * 3.6
		forward_speed_kmh = vel.dot(car.global_basis.z) * 3.6

	if car != null:
		var fwd: Vector3 = car.global_basis.z
		var heading_rad: float = atan2(fwd.x, -fwd.z)
		if compass_bar != null:
			compass_bar.heading_deg = rad_to_deg(heading_rad)
		if minimap != null:
			minimap.player_pos = Vector2(car.global_position.x, car.global_position.z)
			minimap.player_heading = heading_rad

	var fwd_input: float = Input.get_action_strength(&"drive_forward")
	var rev_input: float = Input.get_action_strength(&"drive_back")
	var brake_input: float = 1.0 if Input.is_action_pressed(&"brake") else 0.0
	var throttle_raw: float = maxf(fwd_input, rev_input)

	var gear_str: String = "N"
	var target_rpm: float = 0.11

	if speed_kmh < 2.0 and fwd_input < 0.05 and rev_input < 0.05:
		gear_str = "N"
		target_rpm = 0.11
	elif forward_speed_kmh < -1.5 or (rev_input > 0.1 and forward_speed_kmh <= 2.0):
		gear_str = "R"
		target_rpm = clampf(0.16 + (speed_kmh / 65.0) * 0.78 + rev_input * 0.06, 0.12, 0.96)
	else:
		var gear_idx: int = 1
		while gear_idx < 6 and speed_kmh > float(GEAR_MAX_SPEEDS[gear_idx]) * 0.94:
			gear_idx += 1
		gear_str = str(gear_idx)
		var prev_speed: float = float(GEAR_MAX_SPEEDS[gear_idx - 1]) * 0.62 if gear_idx > 1 else 0.0
		var top_speed: float = float(GEAR_MAX_SPEEDS[gear_idx])
		var band: float = clampf((speed_kmh - prev_speed) / maxf(top_speed - prev_speed, 1.0), 0.0, 1.0)
		target_rpm = clampf(0.16 + band * 0.78 + fwd_input * 0.06, 0.12, 0.98)

	var smooth_w: float = 1.0 - exp(-12.0 * delta)
	_smoothed_rpm = lerpf(_smoothed_rpm, target_rpm, smooth_w)
	_smoothed_throttle = lerpf(_smoothed_throttle, throttle_raw, smooth_w)
	_smoothed_brake = lerpf(_smoothed_brake, brake_input, smooth_w)

	if tachometer_gauge != null:
		tachometer_gauge.speed_kmh = speed_kmh
		tachometer_gauge.rpm_norm = _smoothed_rpm
		tachometer_gauge.gear_text = gear_str
		tachometer_gauge.throttle_value = _smoothed_throttle
		tachometer_gauge.brake_value = _smoothed_brake
		tachometer_gauge.lights_on = _last_lights_on
		tachometer_gauge.shift_flash = _smoothed_rpm > 0.88 and gear_str != "N"


func _sync_lights_button_state() -> void:
	var car: Node3D = _get_active_car()
	if car == null:
		return

	var headlights_val: Variant = car.get(&"headlights")
	if headlights_val is Node3D:
		var is_on: bool = (headlights_val as Node3D).visible
		if is_on != _last_lights_on:
			_last_lights_on = is_on
			lights_button.text = "LIGHTS ON" if is_on else "LIGHTS"
			lights_button.modulate = Color(1.0, 0.92, 0.62) if is_on else Color.WHITE


func _get_active_car() -> Node3D:
	if _game_manager != null:
		var gm_car: Variant = _game_manager.get(&"active_car")
		if gm_car is Node3D and is_instance_valid(gm_car):
			return gm_car as Node3D

	var scene_root: Node = get_tree().current_scene
	if scene_root != null:
		return _find_first_vehicle(scene_root)
	return null


func _find_first_vehicle(root: Node) -> Node3D:
	for child: Node in root.get_children():
		if child is VehicleBody3D:
			return child as Node3D
		var nested: Node3D = _find_first_vehicle(child)
		if nested != null:
			return nested
	return null


func _on_car_switched(new_car: Node3D) -> void:
	_refresh_active_car_label(new_car)
	_last_lights_on = false
	lights_button.text = "LIGHTS"
	lights_button.modulate = Color.WHITE


func _refresh_active_car_label(car: Node3D) -> void:
	car_name_label.text = _format_car_name(car)


func _format_car_name(car: Node3D) -> String:
	if car == null or not is_instance_valid(car):
		return "NO VEHICLE"

	if _game_manager != null:
		var scenes_val: Variant = _game_manager.get(&"car_scenes")
		if scenes_val is Dictionary:
			var scenes_dict: Dictionary = scenes_val as Dictionary
			var scene_file: String = car.scene_file_path
			for key: Variant in scenes_dict.keys():
				if str(scenes_dict[key]) == scene_file and not scene_file.is_empty():
					return str(key).replace("_", " ").to_upper()

	return String(car.name).replace("_", " ").to_upper()


func _on_lights_button_pressed() -> void:
	var car: Node3D = _get_active_car()
	if car != null:
		if car.has_method(&"_toggle_headlights"):
			car.call(&"_toggle_headlights")
			_sync_lights_button_state()
			return
		var headlights_val: Variant = car.get(&"headlights")
		if headlights_val is Node3D:
			var hl := headlights_val as Node3D
			hl.visible = not hl.visible
			_sync_lights_button_state()
			return

	var ev := InputEventAction.new()
	ev.action = &"toggle_lights"
	ev.pressed = true
	Input.parse_input_event(ev)


func _on_garage_button_pressed() -> void:
	if garage_overlay.visible:
		_close_garage()
	else:
		_open_garage()


func _setup_camera_button() -> void:
	var actions_bar: Node = lights_button.get_parent()
	if actions_bar == null:
		return
	_camera_button = lights_button.duplicate() as Button
	if _camera_button == null:
		return
	_camera_button.name = "CameraButton"
	_camera_button.text = "CAM: CHASE"
	_camera_button.pressed.connect(_on_camera_button_pressed)
	actions_bar.add_child(_camera_button)
	actions_bar.move_child(_camera_button, 0)


func _on_camera_button_pressed() -> void:
	var car: Node3D = _get_active_car()
	if car != null and car.has_method(&"cycle_camera_mode"):
		var mode_name: String = str(car.call(&"cycle_camera_mode"))
		if _camera_button != null:
			_camera_button.text = "CAM: " + mode_name


func _open_garage() -> void:
	_populate_garage_list()
	garage_overlay.visible = true


func _close_garage() -> void:
	garage_overlay.visible = false


func _on_garage_overlay_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_close_garage()


func _populate_garage_list() -> void:
	for child: Node in car_list_container.get_children():
		child.queue_free()

	if _game_manager == null:
		empty_garage_label.text = "GameManager autoload not found."
		empty_garage_label.visible = true
		return

	var scenes_val: Variant = _game_manager.get(&"car_scenes")
	if not (scenes_val is Dictionary) or (scenes_val as Dictionary).is_empty():
		empty_garage_label.text = "No vehicles registered in GameManager."
		empty_garage_label.visible = true
		return

	empty_garage_label.visible = false
	var scenes_dict: Dictionary = scenes_val as Dictionary
	var active_car: Node3D = _get_active_car()
	var active_path: String = active_car.scene_file_path if active_car != null else ""

	for car_key: Variant in scenes_dict.keys():
		var car_id: String = str(car_key)
		var scene_path: String = str(scenes_dict[car_key])
		var is_current: bool = (not active_path.is_empty()) and (scene_path == active_path)

		var btn := Button.new()
		var display_title: String = car_id.replace("_", " ").to_upper()
		btn.text = "%s   [ACTIVE]" % display_title if is_current else display_title
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 48)
		btn.add_theme_font_size_override("font_size", 14)
		btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
		btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
		btn.add_theme_stylebox_override("normal", _car_button_style_normal)
		btn.add_theme_stylebox_override("hover", _car_button_style_hover)
		btn.add_theme_stylebox_override("pressed", _car_button_style_pressed)
		btn.pressed.connect(_on_garage_car_selected.bind(car_id))
		car_list_container.add_child(btn)


func _on_garage_car_selected(car_id: String) -> void:
	if _game_manager == null:
		return

	var car_scene: PackedScene = null
	if _game_manager.has_method(&"get_car_scene"):
		car_scene = _game_manager.call(&"get_car_scene", car_id) as PackedScene
	else:
		var scenes_val: Variant = _game_manager.get(&"car_scenes")
		if scenes_val is Dictionary and (scenes_val as Dictionary).has(car_id):
			car_scene = load(str((scenes_val as Dictionary)[car_id])) as PackedScene

	if car_scene != null and _game_manager.has_method(&"switch_car"):
		var new_car: Node3D = _game_manager.call(&"switch_car", car_scene) as Node3D
		if new_car != null:
			_refresh_active_car_label(new_car)

	_close_garage()


func _create_car_button_styles() -> void:
	_car_button_style_normal = StyleBoxFlat.new()
	_car_button_style_normal.bg_color = Color(0.08, 0.10, 0.13, 0.9)
	_car_button_style_normal.border_width_left = 2
	_car_button_style_normal.border_width_top = 1
	_car_button_style_normal.border_width_right = 1
	_car_button_style_normal.border_width_bottom = 1
	_car_button_style_normal.border_color = Color(0.92, 0.14, 0.18, 0.65)
	_car_button_style_normal.corner_radius_top_left = 8
	_car_button_style_normal.corner_radius_top_right = 8
	_car_button_style_normal.corner_radius_bottom_right = 8
	_car_button_style_normal.corner_radius_bottom_left = 8
	_car_button_style_normal.content_margin_left = 16.0
	_car_button_style_normal.content_margin_right = 16.0

	_car_button_style_hover = _car_button_style_normal.duplicate() as StyleBoxFlat
	_car_button_style_hover.bg_color = Color(0.14, 0.17, 0.22, 0.98)
	_car_button_style_hover.border_color = Color(1.0, 0.28, 0.30, 0.95)

	_car_button_style_pressed = _car_button_style_normal.duplicate() as StyleBoxFlat
	_car_button_style_pressed.bg_color = Color(0.20, 0.24, 0.30, 1.0)
	_car_button_style_pressed.border_color = Color(1.0, 1.0, 1.0, 0.65)
