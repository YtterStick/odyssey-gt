@tool
class_name CityAssetBuilder
extends Node3D

## Builds a realistic Tokyo Shutoko Expressway & Shinjuku/Shibuya skyline
## around the RoadGenerator circuit: realistic office & residential towers,
## concrete viaduct support pillars, highway guardrails with overpass collision,
## emerald-green Japanese expressway overhead signs, streetlamps, and trees.

@export_group("Tokyo Skyline Layout")
@export var front_row_offset: float = 24.0
@export var back_row_offset: float = 56.0
@export var building_spacing: float = 26.0
@export var min_tower_clearance: float = 19.0
@export var city_seed: int = 8600

@export_group("Expressway Infrastructure")
@export var guardrail_offset: float = 11.4
@export var lamp_spacing: float = 36.0
@export var lamp_side_offset: float = 12.2
@export var gantry_spacing: float = 145.0
@export var road_width_span: float = 24.4

@export_tool_button("Build Tokyo Expressway") var build_btn = build_tokyo_expressway
@export_tool_button("Clear Generated City") var clear_btn = clear_generated_city

var _lamp_bulb_mat: StandardMaterial3D
var _tower_mats: Array = []


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	call_deferred(&"_runtime_init")


func _runtime_init() -> void:
	var existing := get_node_or_null("GeneratedCity") as Node3D
	if existing == null:
		build_tokyo_expressway()
	_connect_day_night()


func clear_generated_city() -> void:
	var existing := get_node_or_null("GeneratedCity")
	if existing != null:
		existing.free()


func build_tokyo_expressway() -> void:
	clear_generated_city()

	var root_holder := Node3D.new()
	root_holder.name = "GeneratedCity"
	add_child(root_holder)
	if Engine.is_editor_hint() and get_tree().edited_scene_root != null:
		root_holder.owner = get_tree().edited_scene_root

	_create_materials()

	var road_segments: Array = _sample_road_segments()
	var road_pts: PackedVector3Array = _flatten_road_points(road_segments)

	_build_tokyo_skyline(root_holder, road_segments, road_pts)
	_build_expressway_furniture(root_holder, road_segments)


func _create_materials() -> void:
	_tower_mats.clear()
	_tower_mats.append(_make_pbr_facade(
		"res://textures/buildings/Facade005_2K-JPG_Color.jpg",
		"res://textures/buildings/Facade005_2K-JPG_NormalGL.jpg",
		"res://textures/buildings/Facade005_2K-JPG_Roughness.jpg",
		"res://textures/buildings/Facade005_2K-JPG_Metalness.jpg",
		Color(0.92, 0.95, 1.0),
		0.075
	))
	_tower_mats.append(_make_pbr_facade(
		"res://textures/buildings/Facade006_2K-JPG_Color.jpg",
		"res://textures/buildings/Facade006_2K-JPG_NormalGL.jpg",
		"res://textures/buildings/Facade006_2K-JPG_Roughness.jpg",
		"res://textures/buildings/Facade006_2K-JPG_Metalness.jpg",
		Color(0.98, 0.96, 0.92),
		0.08
	))
	_tower_mats.append(_make_pbr_facade(
		"res://textures/buildings/Facade011_2K-JPG_Color.jpg",
		"res://textures/buildings/Facade011_2K-JPG_NormalGL.jpg",
		"res://textures/buildings/Facade011_2K-JPG_Roughness.jpg",
		"res://textures/buildings/Facade011_2K-JPG_Metalness.jpg",
		Color(0.90, 0.92, 0.96),
		0.07
	))

	_lamp_bulb_mat = StandardMaterial3D.new()
	_lamp_bulb_mat.albedo_color = Color(1.0, 0.94, 0.82, 1.0)
	_lamp_bulb_mat.emission_enabled = true
	_lamp_bulb_mat.emission = Color(1.0, 0.88, 0.66)
	_lamp_bulb_mat.emission_energy_multiplier = 0.6


func _make_pbr_facade(
	col_path: String,
	nrm_path: String,
	rgh_path: String,
	met_path: String,
	tint: Color,
	tri_scale: float
) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(tri_scale, tri_scale, tri_scale)

	var col_tex: Texture2D = _load_tex(col_path)
	if col_tex != null:
		mat.albedo_texture = col_tex
	var nrm_tex: Texture2D = _load_tex(nrm_path)
	if nrm_tex != null:
		mat.normal_enabled = true
		mat.normal_texture = nrm_tex
		mat.normal_scale = 1.15
	var rgh_tex: Texture2D = _load_tex(rgh_path)
	if rgh_tex != null:
		mat.roughness_texture = rgh_tex
		mat.roughness = 0.95
	else:
		mat.roughness = 0.35
	var met_tex: Texture2D = _load_tex(met_path)
	if met_tex != null:
		mat.metallic_texture = met_tex
		mat.metallic = 0.85
	else:
		mat.metallic = 0.25
	return mat


func _load_tex(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var loaded: Texture2D = ResourceLoader.load(res_path) as Texture2D
		if loaded != null:
			return loaded
	var abs_p: String = ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_p):
		var img := Image.new()
		if img.load(abs_p) == OK:
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return null


func _build_tokyo_skyline(
	parent_node: Node3D,
	road_segments: Array,
	road_pts: PackedVector3Array
) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = city_seed

	var tower_buckets: Array = [[], [], []]
	var podium_xforms: Array = []
	var rooftop_xforms: Array = []
	var spire_xforms: Array = []
	var trunk_xforms: Array = []
	var canopy_xforms: Array = []

	var col_body: StaticBody3D = null
	if not Engine.is_editor_hint():
		col_body = StaticBody3D.new()
		col_body.name = "TokyoBuildingColliders"
		parent_node.add_child(col_body)

	var placed_centers := PackedVector2Array()
	var offsets: Array = [front_row_offset, back_row_offset]

	for row_idx: int in range(offsets.size()):
		var side_dist: float = float(offsets[row_idx])
		var row_spacing: float = building_spacing if row_idx == 0 else building_spacing * 1.45

		for seg_var: Variant in road_segments:
			var seg: PackedVector3Array = seg_var as PackedVector3Array
			if seg.size() < 2:
				continue

			var accum: float = row_spacing * 0.35
			for i: int in range(seg.size() - 1):
				var a: Vector3 = seg[i]
				var b: Vector3 = seg[i + 1]
				var diff: Vector3 = b - a
				var seg_len: float = diff.length()
				if seg_len < 0.01:
					continue
				var flat_fwd := Vector3(diff.x, 0.0, diff.z)
				if flat_fwd.length_squared() < 0.0001:
					continue
				flat_fwd = flat_fwd.normalized()
				var right: Vector3 = Vector3.UP.cross(flat_fwd).normalized()
				var yaw: float = atan2(flat_fwd.x, flat_fwd.z)

				accum += seg_len
				if accum < row_spacing:
					continue
				accum -= row_spacing

				for side: int in [-1, 1]:
					var side_f: float = float(side)
					var pos3: Vector3 = b + right * (side_dist * side_f)
					var pos2 := Vector2(pos3.x, pos3.z)

					var nearest: Vector2 = _nearest_road_dist_and_angle(pos2, road_pts)
					if nearest.x < min_tower_clearance:
						continue

					var too_close: bool = false
					var min_sep: float = 19.0 if row_idx == 0 else 28.0
					for prev: Vector2 in placed_centers:
						if pos2.distance_to(prev) < min_sep:
							too_close = true
							break
					if too_close:
						continue

					placed_centers.append(pos2)

					var b_w: float = rng.randf_range(13.0, 21.0) if row_idx == 0 else rng.randf_range(20.0, 32.0)
					var b_d: float = rng.randf_range(13.0, 21.0) if row_idx == 0 else rng.randf_range(20.0, 32.0)
					var b_h: float = rng.randf_range(22.0, 68.0) if row_idx == 0 else rng.randf_range(48.0, 122.0)

					var rot_basis := Basis(Vector3.UP, yaw)
					var tower_xf := Transform3D(rot_basis.scaled_local(Vector3(b_w, b_h, b_d)), Vector3(pos2.x, b_h * 0.5, pos2.y))
					var style_idx: int = rng.randi_range(0, _tower_mats.size() - 1)
					(tower_buckets[style_idx] as Array).append(tower_xf)

					# Ground-floor architectural podium
					var pod_h: float = rng.randf_range(4.5, 8.0)
					podium_xforms.append(Transform3D(
						rot_basis.scaled_local(Vector3(b_w + 1.8, pod_h, b_d + 1.8)),
						Vector3(pos2.x, pod_h * 0.5, pos2.y)
					))

					# Rooftop mechanical penthouse + antenna
					var top_y: float = b_h
					if b_h > 32.0:
						var roof_h: float = rng.randf_range(3.5, 8.5)
						rooftop_xforms.append(Transform3D(
							rot_basis.scaled_local(Vector3(b_w * 0.58, roof_h, b_d * 0.58)),
							Vector3(pos2.x, b_h + roof_h * 0.5, pos2.y)
						))
						top_y += roof_h
					if b_h > 64.0 and rng.randf() < 0.55:
						var spire_h: float = rng.randf_range(10.0, 20.0)
						spire_xforms.append(Transform3D(
							Basis().scaled(Vector3(0.45, spire_h, 0.45)),
							Vector3(pos2.x, top_y + spire_h * 0.5, pos2.y)
						))

					# Roadside Japanese trees along street-level sections
					if row_idx == 0 and b.y < 1.5 and rng.randf() < 0.7:
						var tree_pos: Vector3 = b + right * ((guardrail_offset + 3.2) * side_f)
						trunk_xforms.append(Transform3D(
							Basis().scaled(Vector3(0.42, 3.2, 0.42)),
							Vector3(tree_pos.x, 1.6, tree_pos.z)
						))
						var crown_s: float = rng.randf_range(3.2, 4.8)
						canopy_xforms.append(Transform3D(
							Basis().scaled(Vector3(crown_s, crown_s * 0.85, crown_s)),
							Vector3(tree_pos.x, 4.4, tree_pos.z)
						))

					if col_body != null and row_idx == 0:
						var box := BoxShape3D.new()
						box.size = Vector3(b_w + 1.5, b_h, b_d + 1.5)
						var col := CollisionShape3D.new()
						col.shape = box
						col.transform = Transform3D(rot_basis, Vector3(pos2.x, b_h * 0.5, pos2.y))
						col_body.add_child(col)

	var unit_box := BoxMesh.new()
	unit_box.size = Vector3.ONE

	var concrete_mat := StandardMaterial3D.new()
	concrete_mat.albedo_color = Color(0.44, 0.45, 0.47, 1.0)
	concrete_mat.roughness = 0.82

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.58, 0.60, 0.63, 1.0)
	steel_mat.metallic = 0.65
	steel_mat.roughness = 0.35

	var bark_mat := StandardMaterial3D.new()
	bark_mat.albedo_color = Color(0.28, 0.22, 0.17, 1.0)
	bark_mat.roughness = 0.92

	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(0.24, 0.38, 0.22, 1.0)
	leaf_mat.roughness = 0.85

	var canopy_mesh := SphereMesh.new()
	canopy_mesh.radius = 0.5
	canopy_mesh.height = 1.0
	canopy_mesh.radial_segments = 10
	canopy_mesh.rings = 6

	for idx: int in range(_tower_mats.size()):
		_add_multimesh(parent_node, "TokyoTowers_%d" % idx, unit_box, _tower_mats[idx] as Material, tower_buckets[idx] as Array, true)

	_add_multimesh(parent_node, "TowerPodiums", unit_box, concrete_mat, podium_xforms, true)
	_add_multimesh(parent_node, "TowerPenthouses", unit_box, concrete_mat, rooftop_xforms, false)
	_add_multimesh(parent_node, "TowerAntennas", unit_box, steel_mat, spire_xforms, false)
	_add_multimesh(parent_node, "StreetTreeTrunks", unit_box, bark_mat, trunk_xforms, false)
	_add_multimesh(parent_node, "StreetTreeCanopies", canopy_mesh, leaf_mat, canopy_xforms, true)


func _build_expressway_furniture(parent_node: Node3D, road_segments: Array) -> void:
	var rail_xforms: Array = []
	var deck_xforms: Array = []
	var pillar_xforms: Array = []
	var pole_xforms: Array = []
	var arm_xforms: Array = []
	var bulb_xforms: Array = []
	var gantry_pillar_xforms: Array = []
	var gantry_beam_xforms: Array = []
	var sign_green_xforms: Array = []
	var sign_stripe_xforms: Array = []
	var curb_red_xforms: Array = []
	var curb_white_xforms: Array = []

	var rail_col_body: StaticBody3D = null
	if not Engine.is_editor_hint():
		rail_col_body = StaticBody3D.new()
		rail_col_body.name = "ExpresswayGuardrailColliders"
		parent_node.add_child(rail_col_body)

	var curb_toggle: int = 0

	for seg_var: Variant in road_segments:
		var seg: PackedVector3Array = seg_var as PackedVector3Array
		if seg.size() < 2:
			continue

		var accum_lamp: float = 0.0
		var accum_pillar: float = 0.0
		var accum_gantry: float = gantry_spacing * 0.45

		for i: int in range(seg.size() - 1):
			var a: Vector3 = seg[i]
			var b: Vector3 = seg[i + 1]
			var diff: Vector3 = b - a
			var seg_len: float = diff.length()
			if seg_len < 0.01:
				continue

			var fwd: Vector3 = diff / seg_len
			var right: Vector3 = Vector3.UP.cross(fwd).normalized()
			var up_vec: Vector3 = fwd.cross(right).normalized()
			var road_basis := Basis(right, up_vec, fwd).orthonormalized()
			var flat_yaw: float = atan2(fwd.x, fwd.z)
			var flat_basis := Basis(Vector3.UP, flat_yaw)
			var mid: Vector3 = (a + b) * 0.5

			# Continuous Shutoko concrete jersey barriers cleanly outside the shoulder
			for side: int in [-1, 1]:
				var side_f: float = float(side)
				var rail_pos: Vector3 = mid + right * (guardrail_offset * side_f) + Vector3(0.0, 0.48, 0.0)
				rail_xforms.append(Transform3D(
					road_basis.scaled_local(Vector3(0.45, 0.96, seg_len + 0.55)),
					rail_pos
				))

				if rail_col_body != null:
					var box := BoxShape3D.new()
					box.size = Vector3(0.55, 1.4, seg_len + 0.55)
					var col := CollisionShape3D.new()
					col.shape = box
					col.transform = Transform3D(road_basis, rail_pos + Vector3(0.0, 0.15, 0.0))
					rail_col_body.add_child(col)
			curb_toggle += 1

			# Elevated overpass concrete underside slab & support piers (well below road top)
			if mid.y > 1.8:
				deck_xforms.append(Transform3D(
					road_basis.scaled_local(Vector3(guardrail_offset * 1.92, 1.2, seg_len + 0.7)),
					mid - Vector3(0.0, 1.35, 0.0)
				))
				accum_pillar += seg_len
				if accum_pillar >= 26.0:
					accum_pillar -= 26.0
					var h: float = maxf(mid.y - 1.4, 1.0)
					pillar_xforms.append(Transform3D(
						flat_basis.scaled_local(Vector3(2.8, h, 2.2)),
						Vector3(mid.x, h * 0.5, mid.z)
					))

			# Expressway streetlamps following the exact road height
			accum_lamp += seg_len
			if accum_lamp >= lamp_spacing:
				accum_lamp -= lamp_spacing
				for side: int in [-1, 1]:
					var side_f: float = float(side)
					var base_pos: Vector3 = b + right * (lamp_side_offset * side_f)
					pole_xforms.append(Transform3D(flat_basis, Vector3(base_pos.x, b.y + 4.4, base_pos.z)))
					var arm_pos: Vector3 = base_pos - right * (1.7 * side_f)
					arm_xforms.append(Transform3D(flat_basis, Vector3(arm_pos.x, b.y + 8.6, arm_pos.z)))
					var bulb_pos: Vector3 = base_pos - right * (2.5 * side_f)
					bulb_xforms.append(Transform3D(flat_basis, Vector3(bulb_pos.x, b.y + 8.38, bulb_pos.z)))

			# Authentic Japanese Emerald-Green Highway Sign Gantries
			accum_gantry += seg_len
			if accum_gantry >= gantry_spacing:
				accum_gantry -= gantry_spacing
				var half_span: float = road_width_span * 0.5
				gantry_pillar_xforms.append(Transform3D(flat_basis, Vector3(b.x + right.x * half_span, b.y + 4.8, b.z + right.z * half_span)))
				gantry_pillar_xforms.append(Transform3D(flat_basis, Vector3(b.x - right.x * half_span, b.y + 4.8, b.z - right.z * half_span)))
				gantry_beam_xforms.append(Transform3D(flat_basis, Vector3(b.x, b.y + 9.4, b.z)))
				sign_green_xforms.append(Transform3D(flat_basis, Vector3(b.x, b.y + 9.2, b.z)))
				sign_stripe_xforms.append(Transform3D(flat_basis, Vector3(b.x, b.y + 8.5, b.z)))

	var barrier_mat := StandardMaterial3D.new()
	barrier_mat.albedo_color = Color(0.62, 0.63, 0.64, 1.0)
	barrier_mat.roughness = 0.85

	var pier_mat := StandardMaterial3D.new()
	pier_mat.albedo_color = Color(0.46, 0.47, 0.49, 1.0)
	pier_mat.roughness = 0.9

	var galv_steel := StandardMaterial3D.new()
	galv_steel.albedo_color = Color(0.55, 0.58, 0.62, 1.0)
	galv_steel.metallic = 0.68
	galv_steel.roughness = 0.38

	var jp_green_sign := StandardMaterial3D.new()
	jp_green_sign.albedo_color = Color(0.05, 0.42, 0.22, 1.0)
	jp_green_sign.roughness = 0.35
	jp_green_sign.emission_enabled = true
	jp_green_sign.emission = Color(0.04, 0.34, 0.18)
	jp_green_sign.emission_energy_multiplier = 0.45

	var white_sign_bar := StandardMaterial3D.new()
	white_sign_bar.albedo_color = Color(0.95, 0.96, 0.98, 1.0)
	white_sign_bar.emission_enabled = true
	white_sign_bar.emission = Color(0.92, 0.94, 0.98)
	white_sign_bar.emission_energy_multiplier = 0.85

	var curb_red := StandardMaterial3D.new()
	curb_red.albedo_color = Color(0.76, 0.14, 0.12, 1.0)
	curb_red.roughness = 0.72

	var curb_white := StandardMaterial3D.new()
	curb_white.albedo_color = Color(0.88, 0.89, 0.90, 1.0)
	curb_white.roughness = 0.72

	var unit_box := BoxMesh.new()
	unit_box.size = Vector3.ONE

	_add_multimesh(parent_node, "ExpresswayBarriers", unit_box, barrier_mat, rail_xforms, true)
	_add_multimesh(parent_node, "OverpassDeckUnderside", unit_box, pier_mat, deck_xforms, true)
	_add_multimesh(parent_node, "ViaductPillars", unit_box, pier_mat, pillar_xforms, true)
	_add_multimesh(parent_node, "ApexCurbsRed", unit_box, curb_red, curb_red_xforms, false)
	_add_multimesh(parent_node, "ApexCurbsWhite", unit_box, curb_white, curb_white_xforms, false)

	var pole_mesh := BoxMesh.new()
	pole_mesh.size = Vector3(0.22, 8.8, 0.22)
	_add_multimesh(parent_node, "StreetLampPoles", pole_mesh, galv_steel, pole_xforms, false)

	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(3.4, 0.16, 0.2)
	_add_multimesh(parent_node, "StreetLampArms", arm_mesh, galv_steel, arm_xforms, false)

	var bulb_mesh := BoxMesh.new()
	bulb_mesh.size = Vector3(1.4, 0.12, 0.34)
	_add_multimesh(parent_node, "StreetLampBulbs", bulb_mesh, _lamp_bulb_mat, bulb_xforms, false)

	var g_pillar := BoxMesh.new()
	g_pillar.size = Vector3(0.55, 9.6, 0.55)
	_add_multimesh(parent_node, "GantryPillars", g_pillar, galv_steel, gantry_pillar_xforms, false)

	var g_beam := BoxMesh.new()
	g_beam.size = Vector3(road_width_span + 0.6, 0.65, 0.65)
	_add_multimesh(parent_node, "GantryBeams", g_beam, galv_steel, gantry_beam_xforms, false)

	var sign_mesh := BoxMesh.new()
	sign_mesh.size = Vector3(11.5, 2.6, 0.85)
	_add_multimesh(parent_node, "HighwaySignsGreen", sign_mesh, jp_green_sign, sign_green_xforms, false)

	var stripe_mesh := BoxMesh.new()
	stripe_mesh.size = Vector3(9.8, 0.28, 0.92)
	_add_multimesh(parent_node, "HighwaySignStripes", stripe_mesh, white_sign_bar, sign_stripe_xforms, false)


func _add_multimesh(
	parent_node: Node3D,
	mm_name: String,
	mesh_res: Mesh,
	mat: Material,
	xforms: Array,
	cast_shadows: bool
) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh_res
	mm.instance_count = xforms.size()
	for i: int in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i] as Transform3D)

	var mmi := MultiMeshInstance3D.new()
	mmi.name = mm_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if cast_shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	parent_node.add_child(mmi)
	if Engine.is_editor_hint() and get_tree().edited_scene_root != null:
		mmi.owner = get_tree().edited_scene_root


func _connect_day_night() -> void:
	var dnc := get_node_or_null("DayNightCycle") as DayNightCycle
	if dnc != null and not dnc.night_state_changed.is_connected(_on_night_changed):
		dnc.night_state_changed.connect(_on_night_changed)
		var is_night_now: bool = sin((dnc.time_of_day - 0.25) * TAU) < 0.0
		_on_night_changed(is_night_now)


func _on_night_changed(is_night: bool) -> void:
	var lamp_e: float = 4.6 if is_night else 0.4
	var win_e: float = 2.1 if is_night else 0.22
	if _lamp_bulb_mat != null:
		_lamp_bulb_mat.emission_energy_multiplier = lamp_e
	for mat_var: Variant in _tower_mats:
		var m: StandardMaterial3D = mat_var as StandardMaterial3D
		if m != null:
			m.emission_energy_multiplier = win_e


func _sample_road_segments() -> Array:
	var segments: Array = []
	var road_points: Array = []
	_find_road_points(self, road_points)
	var samples_per_seg: int = 24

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

		var seg := PackedVector3Array()
		seg.resize(samples_per_seg + 1)
		for i: int in range(samples_per_seg + 1):
			var t: float = float(i) / float(samples_per_seg)
			var u: float = 1.0 - t
			seg[i] = (
				(u * u * u) * p0
				+ (3.0 * u * u * t) * c0
				+ (3.0 * u * t * t) * c1
				+ (t * t * t) * p1
			)
		segments.append(seg)
	return segments


func _flatten_road_points(segments: Array) -> PackedVector3Array:
	var flat := PackedVector3Array()
	for seg_var: Variant in segments:
		var seg: PackedVector3Array = seg_var as PackedVector3Array
		for i: int in range(seg.size()):
			flat.append(seg[i])
	return flat


func _find_road_points(node: Node, out_points: Array) -> void:
	if node is Node3D and node.get_script() != null:
		var scr: Script = node.get_script() as Script
		if scr != null and scr.resource_path.ends_with("road_point.gd"):
			out_points.append(node)
	for child: Node in node.get_children():
		_find_road_points(child, out_points)


func _nearest_road_dist_and_angle(pt: Vector2, road_pts: PackedVector3Array) -> Vector2:
	var best_d2: float = 1e12
	var best_diff := Vector2(0.0, 1.0)
	for i: int in range(road_pts.size()):
		var rp: Vector3 = road_pts[i]
		var diff := Vector2(rp.x - pt.x, rp.z - pt.y)
		var d2: float = diff.length_squared()
		if d2 < best_d2:
			best_d2 = d2
			best_diff = diff
	return Vector2(sqrt(best_d2), atan2(best_diff.x, best_diff.y))
