shader_type spatial;
render_mode unshaded, cull_front, fog_disabled, shadows_disabled;
uniform sampler2D panorama : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 dome_direction;

void vertex() {
	dome_direction = normalize(VERTEX);
}

void fragment() {
	vec3 ray = normalize(dome_direction);
	vec2 coordinate = vec2(atan(ray.x,-ray.z)/6.28318530718,acos(clamp(ray.y,-1.0,1.0))/3.14159265359);
	ALBEDO = texture(panorama,coordinate).rgb;
}
