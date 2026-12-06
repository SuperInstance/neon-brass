shader_type spatial;
// City block towers: grimy iron/brick walls, procedural lit windows, brass cornices; fog aware.

uniform sampler2D fog_tex : filter_linear;
uniform vec2 map_size = vec2(64.0, 64.0);
uniform float fog_enabled = 1.0;
uniform vec3 wall = vec3(0.12, 0.11, 0.125);
uniform vec3 trim = vec3(0.45, 0.32, 0.14);
uniform float seed = 0.0;
uniform float window_density = 0.35;

varying vec3 wpos;
varying vec3 wnorm;
varying vec3 opos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 17.13) * 43758.5453); }

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	opos = VERTEX;
}

void fragment() {
	vec3 col = wall;
	vec3 emit = vec3(0.0);
	float rough = 0.8;
	float metal = 0.0;
	if (abs(wnorm.y) < 0.5) {
		float along = abs(wnorm.x) > 0.5 ? wpos.z : wpos.x;
		vec2 cell = vec2(along * 3.0, wpos.y * 2.6);
		vec2 id = floor(cell);
		vec2 f = fract(cell);
		float win = step(0.2, f.x) * step(f.x, 0.8) * step(0.25, f.y) * step(f.y, 0.75);
		float r = hash(id + floor(wpos.xz * 0.1) * 13.0);
		float lit = step(1.0 - window_density, r) * win * step(0.8, wpos.y);
		vec3 wc = r > 0.93 ? vec3(0.3, 0.9, 1.0) : (r > 0.86 ? vec3(1.0, 0.35, 0.7) : vec3(1.0, 0.7, 0.35));
		emit = wc * lit * 0.9;
		col = mix(col, vec3(0.02, 0.025, 0.04), win);
		rough = mix(rough, 0.15, win);
		// horizontal brass bands every 3 units
		float band = step(fract(wpos.y / 3.0), 0.05);
		col = mix(col, trim, band);
		metal = band * 0.8;
		rough = mix(rough, 0.35, band);
	} else {
		col = wall * 0.7;
		// roof vents
		vec2 g = abs(fract(wpos.xz * 0.5) - 0.5);
		col *= 0.8 + 0.4 * step(0.4, max(g.x, g.y));
	}
	vec2 uv = wpos.xz / map_size;
	float fog = mix(1.0, texture(fog_tex, uv).r, fog_enabled);
	float expl = smoothstep(0.15, 0.45, fog);
	float vis = smoothstep(0.6, 0.95, fog);
	float k = mix(0.05, mix(0.4, 1.0, vis), expl);
	ALBEDO = col * k;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = emit * mix(0.0, mix(0.5, 1.0, vis), expl);
}
