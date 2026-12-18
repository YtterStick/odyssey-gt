extends Node

## Autoload singleton managing available cars and runtime car swapping.

signal car_switched(new_car: Node3D)

## Maps car identifiers to PackedScene resource paths.
@export var car_scenes: Dictionary[String, String] = {
	"2019 Nissan GT-R R35": "res://scenes/car_gtr.tscn",
}
@export var default_car_id: String = "2019 Nissan GT-R R35"

var active_car: Node3D


func register_active_car(car: Node3D) -> void:
	active_car = car


func get_default_car_scene() -> PackedScene:
	return get_car_scene(default_car_id)


func get_car_scene(car_id: String) -> PackedScene:
	if not car_scenes.has(car_id):
		push_warning("GameManager: Unknown car id '%s'." % car_id)
		return null

	var scene_path: String = car_scenes[car_id]
	var loaded: Resource = load(scene_path)
	if loaded is PackedScene:
		return loaded as PackedScene

	push_warning("GameManager: Resource at '%s' is not a PackedScene." % scene_path)
	return null


func switch_car_by_id(car_id: String) -> Node3D:
	var car_scene: PackedScene = get_car_scene(car_id)
	if car_scene == null:
		return null
	return switch_car(car_scene)


func switch_car(car_scene: PackedScene) -> Node3D:
	if car_scene == null:
		push_warning("GameManager: switch_car called with null PackedScene.")
		return null

	var new_instance: Node = car_scene.instantiate()
	var new_car: Node3D = new_instance as Node3D
	if new_car == null:
		push_warning("GameManager: Instantiated car scene root is not a Node3D.")
		new_instance.queue_free()
		return null

	var spawn_parent: Node = get_tree().current_scene
	var spawn_transform: Transform3D = Transform3D.IDENTITY

	if is_instance_valid(active_car):
		if active_car.get_parent() != null:
			spawn_parent = active_car.get_parent()
		spawn_transform = active_car.global_transform
		if active_car.get_parent() != null:
			active_car.get_parent().remove_child(active_car)
		active_car.queue_free()

	if spawn_parent == null:
		push_warning("GameManager: No valid parent node found to spawn car.")
		new_car.queue_free()
		return null

	spawn_parent.add_child(new_car)
	new_car.global_transform = spawn_transform
	active_car = new_car
	car_switched.emit(new_car)
	return new_car
