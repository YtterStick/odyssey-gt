shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D asphalt_roughness : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D road_markings : source_color, filter_linear_mipmap, repeat_enable;

uniform float asphalt_scale : hint_range(0.02, 0.5) = 0.14;
uniform float asphalt_darken : hint_range(0.3, 1.2) = 0.72;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.15;
uniform float roughness_scale : hint_range(0.3, 1.2) = 0.88;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 asp_uv = world_pos.xz * asphalt_scale;
	vec3 asp_col = texture(asphalt_albedo, asp_uv).rgb * asphalt_darken;
	float asp_rgh = texture(asphalt_roughness, asp_uv).r * roughness_scale;

	// Extract crisp painted lane markings from RoadGenerator's UV-mapped marking texture
	vec3 mark_sample = texture(road_markings, UV).rgb;
	float max_ch = max(mark_sample.r, max(mark_sample.g, mark_sample.b));
	float line_mask = smoothstep(0.46, 0.62, max_ch);

	// Realistic weathered Japanese highway paint (crisp white + warm amber-yellow center)
	float is_yellow = smoothstep(0.14, 0.30, mark_sample.r - mark_sample.b);
	vec3 paint_col = mix(vec3(0.90, 0.91, 0.92), vec3(0.92, 0.68, 0.14), is_yellow);
	// Subtle asphalt grain showing through painted lines
	float wear = mix(0.84, 1.0, asp_rgh);
	vec3 final_col = mix(asp_col, paint_col * wear, line_mask * 0.92);

	ALBEDO = final_col;
	ROUGHNESS = clamp(mix(asp_rgh, 0.55, line_mask), 0.25, 0.96);
	METALLIC = 0.02;
	NORMAL_MAP = texture(asphalt_normal, asp_uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
}
