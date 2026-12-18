class_name MobileControls
extends CanvasLayer

## Shows touch controls on mobile devices with an optional desktop preview toggle.

@export var preview_on_desktop: bool = false:
	set(value):
		preview_on_desktop = value
		if is_inside_tree():
			_update_visibility()

@onready var left_pad: Control = $Root/LeftCluster/LeftPad
@onready var right_pad: Control = $Root/LeftCluster/RightPad
@onready var brake_pad: Control = $Root/RightCluster/BrakePad
@onready var reverse_pad: Control = $Root/RightCluster/ReversePad
@onready var gas_pad: Control = $Root/RightCluster/GasPad

var _pad_actions: Dictionary[Control, StringName] = {}
var _active_pointers: Dictionary = {}


func _ready() -> void:
	_register_pad(left_pad, &"steer_left")
	_register_pad(right_pad, &"steer_right")
	_register_pad(brake_pad, &"brake")
	_register_pad(reverse_pad, &"drive_back")
	_register_pad(gas_pad, &"drive_forward")
	_update_visibility()


func _exit_tree() -> void:
	_release_all_actions()


func _update_visibility() -> void:
	var should_show: bool = OS.has_feature("mobile") or preview_on_desktop
	visible = should_show
	if not should_show:
		_release_all_actions()


func _register_pad(pad: Control, action_name: StringName) -> void:
	if pad == null:
		return
	_pad_actions[pad] = action_name
	_active_pointers[pad] = []
	pad.gui_input.connect(_on_pad_gui_input.bind(pad))


func _on_pad_gui_input(event: InputEvent, pad: Control) -> void:
	if not visible:
		return

	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		_set_pointer_state(pad, touch.index, touch.pressed)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_set_pointer_state(pad, -1, mb.pressed)


func _set_pointer_state(pad: Control, pointer_id: int, pressed: bool) -> void:
	var pointers: Array = _active_pointers[pad]
	var was_active: bool = not pointers.is_empty()

	if pressed:
		if not pointers.has(pointer_id):
			pointers.append(pointer_id)
	else:
		pointers.erase(pointer_id)

	var is_active: bool = not pointers.is_empty()
	if is_active == was_active:
		return

	var action_name: StringName = _pad_actions[pad]
	if is_active:
		Input.action_press(action_name)
		pad.modulate = Color(1.25, 1.25, 1.25, 1.0)
	else:
		Input.action_release(action_name)
		pad.modulate = Color.WHITE


func _release_all_actions() -> void:
	for pad: Control in _pad_actions.keys():
		var pointers: Array = _active_pointers.get(pad, [])
		if not pointers.is_empty():
			pointers.clear()
			Input.action_release(_pad_actions[pad])
		pad.modulate = Color.WHITE
