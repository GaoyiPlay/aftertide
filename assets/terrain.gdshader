shader_type spatial;
render_mode cull_disabled;
varying vec3 point_world;
float seed(vec2 p) { return fract(sin(dot(mod(p, 301.), vec2(127.3,272.5)))*43617.7); }
float noise2(vec2 p) {
	vec2 i=floor(p),f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(seed(i),seed(i+vec2(1,0)),f.x),mix(seed(i+vec2(0,1)),seed(i+vec2(1)),f.x),f.y);
}
void vertex() {
	point_world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}
void fragment() {
	vec2 p=point_world.xz+vec2(point_world.y*.28,point_world.y*.42);
	float grit=noise2(p*9.)*.34+noise2(p*.8)*.37+noise2(p*.12)*.29;
	float beds=noise2(p*vec2(.10,.27));
	vec3 tone=COLOR.rgb;
	tone*=.59+grit*.58;
	tone=mix(tone,tone*vec3(1.31,1.10,.84),smoothstep(.46,.74,beds)*.34);
	ALBEDO=tone;
	ROUGHNESS=.93;
	SPECULAR=.18;
}
