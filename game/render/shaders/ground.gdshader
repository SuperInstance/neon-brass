shader_type spatial;
// Wet night asphalt with puddles, lane marks, sidewalks and fog-of-war.
// map_tex: R = blocked, G = decoration, B = sidewalk (curb next to blocks). 1 texel per tile.
// fog_tex: R = 1 visible, 0.5 explored, 0 unexplored.

uniform sampler2D map_tex : filter_nearest;
uniform sampler2D fog_tex : filter_linear;
uniform vec2 map_size = vec2(64.0, 64.0);
uniform float fog_enabled = 1.0;
uniform float time_scale = 1.0;
uniform vec3 asphalt = vec3(0.15, 0.155, 0.185);
uniform vec3 sidewalk = vec3(0.30, 0.285, 0.28);
uniform vec3 mark = vec3(0.95, 0.78, 0.32);
uniform vec3 curb = vec3(1.0, 0.62, 0.22);
uniform vec3 dead_zone = vec3(0.05, 0.25, 0.4);
// CC0 ambientCG surfaces (assets/terrain/ambientcg), sampled in world space (#33)
uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sidewalk_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D sidewalk_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail = 1.0;          // 0 = the old flat procedural look
uniform float d_albedo = 1.0;
uniform float d_normal = 1.0;
uniform float d_rough = 1.0;

varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * vnoise(p); p *= 2.03; a *= 0.5; }
	return v;
}

// Anti-aliased step for procedural lines (MSAA only smooths geometry edges). `w` is the
// screen-space footprint of x, taken from the continuous coordinate (fwidth of a fract()
// spikes at the wrap and would draw seams).
float aastep(float edge, float x, float w) {
	w = max(w, 1e-4) * 0.75;
	return smoothstep(edge - w, edge + w, x);
}

// Texture as a multiplier around 1.0: divide by its 1x1 mip (the average colour), so the
// procedural base colour keeps its brightness whatever the texture's exposure or encoding.
vec3 detail_mul(sampler2D t, vec2 uv) {
	return texture(t, uv).rgb / max(textureLod(t, vec2(0.5), 12.0).rgb, vec3(0.02));
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 t = wpos.xz;
	vec2 uv = t / map_size;
	vec4 m = texture(map_tex, uv);
	vec2 f = fract(t);
	float n = fbm(t * 0.35);
	float grit = vnoise(t * 3.0) * 0.6 + vnoise(t * 7.0) * 0.4;

	vec3 col = asphalt * (0.8 + 0.4 * grit);
	float rough = 0.55 + 0.25 * grit;
	float spec = 0.5;
	vec2 auv = t * 0.3;
	col *= mix(vec3(1.0), detail_mul(asphalt_albedo, auv), 0.7 * detail * d_albedo);
	rough = mix(rough, texture(asphalt_rough, auv).r, 0.6 * detail * d_rough);
	vec3 nmap = mix(vec3(0.5, 0.5, 1.0), texture(asphalt_normal, auv).rgb, detail * d_normal);

	// puddles: big smooth patches, very glossy and darker
	float puddle = smoothstep(0.56, 0.62, n);
	col = mix(col, asphalt * 0.7, puddle);
	rough = mix(rough, 0.04, puddle);
	spec = mix(spec, 0.9, puddle);
	nmap = mix(nmap, vec3(0.5, 0.5, 1.0), puddle * 0.85);   // standing water is flat

	// lane dashes every 8 tiles (streets run on the 12-grid of most maps; keep it subtle)
	vec2 tw = fwidth(t);
	float lane_x = (1.0 - aastep(0.05, abs(fract(t.x / 6.0) - 0.5) * 6.0, tw.x)) * aastep(0.5, fract(t.y * 0.5), tw.y * 0.5);
	float lane_y = (1.0 - aastep(0.05, abs(fract(t.y / 6.0) - 0.5) * 6.0, tw.y)) * aastep(0.5, fract(t.x * 0.5), tw.x * 0.5);
	float lanes = max(lane_x, lane_y) * (1.0 - m.b) * (1.0 - puddle * 0.7);
	col = mix(col, mark * 0.55, lanes * 0.85);
	vec3 emit = mark * lanes * 0.10;

	// sidewalks: paving slabs with seams
	if (m.b > 0.5 || m.r > 0.5) {
		vec2 g = abs(fract(t * 2.0) - 0.5);
		float seam = smoothstep(0.46, 0.5, max(g.x, g.y));
		col = sidewalk * (0.85 + 0.3 * grit) * (1.0 - seam * 0.5);
		vec2 suv = t * 0.5;
		col *= mix(vec3(1.0), detail_mul(sidewalk_albedo, suv), 0.7 * detail * d_albedo);
		nmap = mix(vec3(0.5, 0.5, 1.0), texture(sidewalk_normal, suv).rgb, detail * d_normal * (1.0 - puddle * 0.6));
		rough = mix(0.35, 0.7, grit) * (1.0 - puddle * 0.6);
		// lit curb edge where the sidewalk meets the road
		if (m.r < 0.5) {
			vec2 px = 1.0 / map_size;
			float e = 0.0;
			if (texture(map_tex, uv + vec2(px.x, 0.0)).b < 0.5 && texture(map_tex, uv + vec2(px.x, 0.0)).r < 0.5) e = max(e, smoothstep(0.88, 0.96, f.x));
			if (texture(map_tex, uv - vec2(px.x, 0.0)).b < 0.5 && texture(map_tex, uv - vec2(px.x, 0.0)).r < 0.5) e = max(e, smoothstep(0.12, 0.04, f.x));
			if (texture(map_tex, uv + vec2(0.0, px.y)).b < 0.5 && texture(map_tex, uv + vec2(0.0, px.y)).r < 0.5) e = max(e, smoothstep(0.88, 0.96, f.y));
			if (texture(map_tex, uv - vec2(0.0, px.y)).b < 0.5 && texture(map_tex, uv - vec2(0.0, px.y)).r < 0.5) e = max(e, smoothstep(0.12, 0.04, f.y));
			col = mix(col, curb * 0.5, e * 0.6);
			emit += curb * e * 0.35;
		}
	}
	// decoration tiles: brass grates
	if (m.g > 0.5) {
		vec2 g = abs(fract(t * 4.0) - 0.5);
		float bar = aastep(0.32, g.x, fwidth(t.x) * 4.0);
		col = mix(vec3(0.25, 0.18, 0.08), vec3(0.02), bar);
		rough = 0.3;
		spec = 0.7;
	}

	// fog of war
	float fog = mix(1.0, texture(fog_tex, uv).r, fog_enabled);
	float vis = smoothstep(0.6, 0.95, fog);
	float expl = smoothstep(0.15, 0.45, fog);
	float k = mix(0.1, mix(0.55, 1.0, vis), expl);
	ALBEDO = col * k;
	ROUGHNESS = mix(1.0, rough, expl);
	SPECULAR = spec * mix(0.0, mix(0.25, 1.0, vis), expl);
	METALLIC = 0.0;
	NORMAL_MAP = nmap;
	NORMAL_MAP_DEPTH = 1.0;
	// dead-zone grid in unexplored areas
	vec2 gg = abs(fract(t) - 0.5);
	float grid = smoothstep(0.47, 0.5, max(gg.x, gg.y));
	float scan = 0.5 + 0.5 * sin(t.y * 0.8 - TIME * 1.5 * time_scale);
	EMISSION = dead_zone * grid * (1.0 - expl) * (0.12 + 0.08 * scan) * fog_enabled + emit * k;
}
