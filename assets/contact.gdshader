shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;
void fragment() {
	vec2 p=(UV-.5)*2.;
	ALBEDO=vec3(.015,.029,.044);
	ALPHA=(1.-smoothstep(.32,1.,length(p)))*.65;
}
