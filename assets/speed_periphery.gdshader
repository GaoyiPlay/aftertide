// Adapted from Yusuf1233's Radial Blur (CC0) and axilirate's polar Speed Lines (CC0).
// Sources and adaptation details: licenses/SPEED_EFFECTS.md.
shader_type canvas_item;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float strength : hint_range(0.0,1.0) = 0.0;
uniform vec2 center = vec2(0.5,0.46);
float hash(float n) { return fract(sin(n*12.9898)*43758.5453); }
void fragment() {
    vec2 direction = SCREEN_UV-center;
    vec2 aspect = vec2(SCREEN_PIXEL_SIZE.y/SCREEN_PIXEL_SIZE.x,1.0);
    float radius = length(direction*aspect);
    // Keep the car, road apex and all HUD layers sharp. Blur only the outside.
    float edge = smoothstep(0.35,0.85,radius);
    vec3 color = texture(screen_texture,SCREEN_UV).rgb;
    for (int i=1; i<=5; i++) {
        vec2 offset = direction*(float(i)*0.008*strength*edge);
        color += texture(screen_texture,clamp(SCREEN_UV-offset,vec2(0.001),vec2(0.999))).rgb;
    }
    color /= 6.0;
    float polar = (atan(direction.y*aspect.y,direction.x*aspect.x)+3.14159265)/6.2831853;
    float sector = floor(polar*137.0);
    float lane = fract(polar*137.0);
    float ink = 1.0-smoothstep(0.025,0.085,abs(lane-0.5));
    float motion = fract(radius*0.8-TIME*(1.2+strength)+hash(sector)*4.0);
    float streak = smoothstep(0.60,0.73,motion)*(1.0-smoothstep(0.95,1.0,motion));
    float sparse = step(0.79,hash(sector));
    float lines = ink*streak*sparse*edge*strength*0.38;
    COLOR = vec4(mix(color,vec3(0.72,0.91,0.96),lines),1.0);
}
