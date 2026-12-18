@tool
class_name CanyonTerrainSetup
extends Terrain3D

## One-click Utah Red-Rock Canyon terrain builder for Terrain3D + RoadGenerator.
## Generates real Terrain3D regions, conforms ground beneath RoadPoints,
## loads CC0 2K PBR textures from res://textures/terrain/, and saves to res://terrain_data/.

@export_group("Canyon Builder")
@export var terrain_seed: int = 42
@export var road_flat_radius: float = 9.5
@export var road_blend_radius: float = 28.0
@export var road_vertical_offset: float = -0.14
@export var mesa_max_height: float = 62.0
@export var scatter_boulders: bool = true

@export_tool_button("Build & Save Canyon Terrain") var build_canyon_btn = build_and_save_canyon
@export_tool_button("Save Terrain Data Only") var save_only_btn = save_terrain_data


func build_and_save_canyon() -> void:
	print("CanyonTerrainSetup: Starting red-rock canyon build...")
	var start_ms: int = Time.get_ticks_msec()

	var road_samples: PackedVector3Array = _sample_scene_roads()
	if road_samples.is_empty():
		push_warning("CanyonTerrainSetup: No RoadPoint nodes found in scene. Building un-conformed canyon.")

	_setup_pbr_textures()
	_setup_auto_shader()
	_generate_and_import_maps(road_samples)

	if scatter_boulders:
		_scatter_canyon_boulders(road_samples)

	save_terrain_data()
	var elapsed: float = float(Time.get_ticks_msec() - start_ms) * 0.001
	print("CanyonTerrainSetup: Canyon built and saved in %.2f s." % elapsed)


func save_terrain_data() -> void:
	var target_dir: String = data_directory
	if target_dir.is_empty():
		target_dir = "res://terrain_data"
		data_directory = target_dir
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target_dir))
	if data != null:
		data.save_directory(target_dir)
		print("CanyonTerrainSetup: Saved Terrain3D data to %s" % target_dir)


func _setup_auto_shader() -> void:
	if material == null:
		material = Terrain3DMaterial.new()
	material.world_background = Terrain3DMaterial.NONE
	material.auto_shader_enabled = true
	material.set_shader_param(&"auto_slope", 1.25)
	material.set_shader_param(&"auto_height_reduction", 0.08)
	material.set_shader_param(&"blend_sharpness", 0.85)


func _setup_pbr_textures() -> void:
	if assets == null:
		assets = Terrain3DAssets.new()

	var sand_asset: Terrain3DTextureAsset = _build_texture_asset(
		"Desert Sand",
		"res://textures/terrain/Ground054_2K-JPG_Color.jpg",
		"res://textures/terrain/Ground054_2K-JPG_NormalGL.jpg",
		"res://textures/terrain/Ground054_2K-JPG_Roughness.jpg",
		"res://textures/terrain/packed_sand",
		Color(0.84, 0.62, 0.44, 1.0),
		0.14
	)
	var rock_asset: Terrain3DTextureAsset = _build_texture_asset(
		"Red Sandstone",
		"res://textures/terrain/Rock035_2K-JPG_Color.jpg",
		"res://textures/terrain/Rock035_2K-JPG_NormalGL.jpg",
		"res://textures/terrain/Rock035_2K-JPG_Roughness.jpg",
		"res://textures/terrain/packed_rock",
		Color(0.74, 0.36, 0.22, 1.0),
		0.09
	)
	var gravel_asset: Terrain3DTextureAsset = _build_texture_asset(
		"Canyon Gravel",
		"res://textures/terrain/Gravel021_2K-JPG_Color.jpg",
		"res://textures/terrain/Gravel021_2K-JPG_NormalGL.jpg",
		"res://textures/terrain/Gravel021_2K-JPG_Roughness.jpg",
		"res://textures/terrain/packed_gravel",
		Color(0.68, 0.54, 0.42, 1.0),
		0.22
	)

	assets.set_texture_asset(0, sand_asset)
	assets.set_texture_asset(1, rock_asset)
	assets.set_texture_asset(2, gravel_asset)


func _build_texture_asset(
	asset_name: String,
	color_path: String,
	normal_path: String,
	rough_path: String,
	out_prefix: String,
	fallback_tint: Color,
	uv_scale_val: float
) -> Terrain3DTextureAsset:
	var ta := Terrain3DTextureAsset.new()
	ta.name = asset_name
	ta.uv_scale = uv_scale_val
	ta.detiling_rotation = 0.25
	ta.detiling_shift = 0.25

	var abs_col: String = ProjectSettings.globalize_path(color_path)
	var abs_nrm: String = ProjectSettings.globalize_path(normal_path)
	var abs_rgh: String = ProjectSettings.globalize_path(rough_path)

	var col_img: Image = _load_resized_image(abs_col, 1024)
	var nrm_img: Image = _load_resized_image(abs_nrm, 1024)
	var rgh_img: Image = _load_resized_image(abs_rgh, 1024)

	if col_img == null:
		col_img = Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
		col_img.fill(fallback_tint)
	else:
		col_img.convert(Image.FORMAT_RGBA8)
		for y: int in range(col_img.get_height()):
			for x: int in range(col_img.get_width()):
				var c: Color = col_img.get_pixel(x, y)
				c.a = clampf(c.v, 0.05, 0.95)
				col_img.set_pixel(x, y, c)
	col_img.generate_mipmaps()

	if nrm_img == null:
		nrm_img = Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
		nrm_img.fill(Color(0.5, 0.5, 1.0, 0.85))
	else:
		nrm_img.convert(Image.FORMAT_RGBA8)
		var has_rgh: bool = rgh_img != null and rgh_img.get_size() == nrm_img.get_size()
		for y: int in range(nrm_img.get_height()):
			for x: int in range(nrm_img.get_width()):
				var n: Color = nrm_img.get_pixel(x, y)
				n.a = rgh_img.get_pixel(x, y).r if has_rgh else 0.85
				nrm_img.set_pixel(x, y, n)
	nrm_img.generate_mipmaps()

	var alb_tex: ImageTexture = ImageTexture.create_from_image(col_img)
	var nrm_tex: ImageTexture = ImageTexture.create_from_image(nrm_img)

	var alb_res_path: String = out_prefix + "_albedo.res"
	var nrm_res_path: String = out_prefix + "_normal.res"
	ResourceSaver.save(alb_tex, alb_res_path)
	ResourceSaver.save(nrm_tex, nrm_res_path)

	ta.albedo_texture = ResourceLoader.load(alb_res_path, "", ResourceLoader.CACHE_MODE_REPLACE) as Texture2D
	ta.normal_texture = ResourceLoader.load(nrm_res_path, "", ResourceLoader.CACHE_MODE_REPLACE) as Texture2D
	return ta


func _load_resized_image(abs_path: String, target_size: int) -> Image:
	if not FileAccess.file_exists(abs_path):
		return null
	var img := Image.new()
	var err: Error = img.load(abs_path)
	if err != OK:
		return null
	if img.get_width() != target_size or img.get_height() != target_size:
		img.resize(target_size, target_size, Image.INTERPOLATE_LANCZOS)
	return img


func _generate_and_import_maps(road_samples: PackedVector3Array) -> void:
	region_size = Terrain3D.SIZE_512
	var map_res: int = 512
	var half: float = 256.0

	var height_img: Image = Image.create_empty(map_res, map_res, false, Image.FORMAT_RF)
	var color_img: Image = Image.create_empty(map_res, map_res, false, Image.FORMAT_RGBA8)

	var mesa_noise := FastNoiseLite.new()
	mesa_noise.seed = terrain_seed
	mesa_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	mesa_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	mesa_noise.fractal_octaves = 4
	mesa_noise.frequency = 0.0065

	var detail_noise := FastNoiseLite.new()
	detail_noise.seed = terrain_seed + 101
	detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	detail_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	detail_noise.fractal_octaves = 3
	detail_noise.frequency = 0.022

	var sample_count: int = road_samples.size()

	for pz: int in range(map_res):
		var wz: float = float(pz) - half
		for px: int in range(map_res):
			var wx: float = float(px) - half

			var min_dist_sq: float = 1e12
			var nearest_y: float = 0.2
			for i: int in range(sample_count):
				var rp: Vector3 = road_samples[i]
				var dx: float = wx - rp.x
				var dz: float = wz - rp.z
				var d2: float = dx * dx + dz * dz
				if d2 < min_dist_sq:
					min_dist_sq = d2
					nearest_y = rp.y
			var road_dist: float = sqrt(min_dist_sq)

			# Base Utah canyon mesa height with sandstone terracing
			var n_base: float = mesa_noise.get_noise_2d(wx, wz) * 0.5 + 0.5
			var n_ridge: float = detail_noise.get_noise_2d(wx, wz) * 0.5 + 0.5
			var radial_edge: float = clampf((Vector2(wx, wz).length() - 165.0) / 85.0, 0.0, 1.0)
			var raw_h: float = (n_base * 0.72 + n_ridge * 0.28) * mesa_max_height
			raw_h += radial_edge * radial_edge * 28.0

			# Stepped sandstone strata ledges
			var step_size: float = 9.0
			var step_idx: float = floor(raw_h / step_size)
			var step_frac: float = (raw_h - step_idx * step_size) / step_size
			var terraced_h: float = (step_idx + smoothstep(0.18, 0.82, step_frac)) * step_size - 4.0

			# Conform smoothly to the RoadGenerator spline
			var final_h: float = terraced_h
			if sample_count > 0:
				var target_road_h: float = nearest_y + road_vertical_offset
				if road_dist <= road_flat_radius:
					final_h = target_road_h
				elif road_dist < road_blend_radius:
					var t: float = (road_dist - road_flat_radius) / maxf(road_blend_radius - road_flat_radius, 0.01)
					var smooth_t: float = t * t * (3.0 - 2.0 * t)
					final_h = lerpf(target_road_h, terraced_h, smooth_t)

			height_img.set_pixel(px, pz, Color(final_h, 0.0, 0.0, 1.0))

			# Rich Utah red-rock strata colormap tint
			var strata: float = sin(final_h * 0.42 + n_ridge * 2.2) * 0.5 + 0.5
			var cliff_tint := Color(
				lerpf(0.94, 0.78, strata),
				lerpf(0.72, 0.52, strata),
				lerpf(0.58, 0.40, strata),
				1.0
			)
			if sample_count > 0 and road_dist < road_flat_radius + 4.5:
				var shoulder_t: float = clampf((road_dist - road_flat_radius) / 4.5, 0.0, 1.0)
				cliff_tint = Color(0.86, 0.76, 0.66, 1.0).lerp(cliff_tint, shoulder_t)
			color_img.set_pixel(px, pz, cliff_tint)

	for existing: Terrain3DRegion in data.get_regions_active():
		data.remove_region(existing, false)

	var imported: Array[Image] = [height_img, null, color_img]
	data.import_images(imported, Vector3(-half, 0.0, -half), 0.0, 1.0)
	data.calc_height_range(true)
	data.update_maps(Terrain3DRegion.TYPE_MAX, true, false)


func _scatter_canyon_boulders(road_samples: PackedVector3Array) -> void:
	if instancer == null or assets == null or data == null:
		return

	var rock_paths: Array = [
		"res://demo/assets/models/RockA.tscn",
		"res://demo/assets/models/RockB.tscn",
	]
	var loaded_ids: Array = []
	for idx: int in range(rock_paths.size()):
		var p: String = rock_paths[idx] as String
		if not ResourceLoader.exists(p):
			continue
		var ma := Terrain3DMeshAsset.new()
		ma.name = "CanyonRock_%d" % idx
		ma.set_scene_file(ResourceLoader.load(p) as PackedScene)
		ma.height_offset = -0.35
		ma.lod0_range = 180.0
		assets.set_mesh_asset(idx, ma)
		instancer.clear_by_mesh(idx)
		loaded_ids.append(idx)

	if loaded_ids.is_empty():
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = terrain_seed + 777
	var sample_count: int = road_samples.size()

	for mesh_id_var: Variant in loaded_ids:
		var mesh_id: int = int(mesh_id_var)
		var xforms: Array[Transform3D] = []
		var attempts: int = 0
		while xforms.size() < 75 and attempts < 800:
			attempts += 1
			var wx: float = rng.randf_range(-230.0, 230.0)
			var wz: float = rng.randf_range(-230.0, 230.0)
			var min_d2: float = 1e12
			for i: int in range(sample_count):
				var rp: Vector3 = road_samples[i]
				var dx: float = wx - rp.x
				var dz: float = wz - rp.z
				var d2: float = dx * dx + dz * dz
				if d2 < min_d2:
					min_d2 = d2
			var d: float = sqrt(min_d2)
			if sample_count > 0 and (d < road_flat_radius + 3.5 or d > 95.0):
				continue

			var wy: float = data.get_height(Vector3(wx, 0.0, wz))
			if is_nan(wy):
				continue
			var sc: float = rng.randf_range(0.65, 2.4)
			var b := Basis.from_euler(Vector3(
				rng.randf_range(-0.18, 0.18),
				rng.randf_range(0.0, TAU),
				rng.randf_range(-0.18, 0.18)
			)).scaled(Vector3(sc, sc * rng.randf_range(0.75, 1.25), sc))
			xforms.append(Transform3D(b, Vector3(wx, wy, wz)))

		if not xforms.is_empty():
			instancer.add_transforms(mesh_id, xforms)


func _sample_scene_roads() -> PackedVector3Array:
	var result := PackedVector3Array()
	var root: Node = get_parent()
	if root == null:
		return result

	var road_points: Array = []
	_find_road_points(root, road_points)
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

		for i: int in range(samples_per_seg):
			var t: float = float(i) / float(samples_per_seg)
			var u: float = 1.0 - t
			var pt: Vector3 = (
				(u * u * u) * p0
				+ (3.0 * u * u * t) * c0
				+ (3.0 * u * t * t) * c1
				+ (t * t * t) * p1
			)
			result.append(pt)
	return result


func _find_road_points(node: Node, out_points: Array) -> void:
	if node is Node3D and node.get_script() != null:
		var scr: Script = node.get_script() as Script
		if scr != null and scr.resource_path.ends_with("road_point.gd"):
			out_points.append(node)
	for child: Node in node.get_children():
		_find_road_points(child, out_points)
