shader_type spatial;
render_mode cull_disabled;
varying vec3 water_point;
void vertex() { water_point = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz; }
void fragment() {
	vec2 p=water_point.xz;
	float lines = pow(max(0.,sin(p.y*.92+sin(p.x*.09+p.y*.11)*2.6+TIME*.67)),8.)*.4;
	lines += pow(max(0.,sin(p.y*2.03+p.x*.35-TIME*.8)),12.)*.2;
	float facing = pow(1.0-abs(dot(normalize(VIEW),NORMAL)),3.);
	ALBEDO = mix(vec3(.026,.14,.18),vec3(.24,.39,.43), facing*.80)+vec3(.1,.16,.18)*lines;
	ROUGHNESS=.29;
	SPECULAR=.63;
}
