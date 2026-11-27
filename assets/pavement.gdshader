shader_type spatial;
render_mode cull_disabled;
uniform vec4 pavement : source_color = vec4(0.14, 0.18, 0.20, 1.0);
uniform float runoff = 0.72;
varying vec3 local_point;
float random_value(vec2 v) {
	return fract(sin(dot(mod(v, 307.0), vec2(127.1, 311.7))) * 43758.5453);
}
float cells(vec2 v) {
	vec2 q = fract(v);
	vec2 p = floor(v);
	vec2 f = q * q * (3.0 - 2.0 * q);
	return mix(mix(random_value(p), random_value(p + vec2(1.,0.)), f.x), mix(random_value(p + vec2(0.,1.)),random_value(p + vec2(1.,1.)), f.x), f.y);
}
void vertex() {
	local_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 p = local_point.xz;
	float aggregate = cells(p * 15.) * 0.32 + cells(p * 4.) * 0.24 + cells(p * 0.4) * 0.44;
	float puddle = smoothstep(0.51,0.72,cells(p*vec2(0.16,0.08))) * runoff;
	float raking = pow(1.0 - abs(dot(normalize(VIEW),NORMAL)), 4.0);
	ALBEDO = pavement.rgb * (0.74 + aggregate*0.55) * (1.0 - puddle * 0.28) + vec3(0.045,0.086,0.115)*raking*puddle;
	ROUGHNESS = mix(0.91,0.32,puddle);
	SPECULAR = 0.30;
}
