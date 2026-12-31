shader_type spatial;
// Paint for the Steelfront atlases: the camouflage texture, with the player's team colour applied where the pack's
// TeamMask texture is white. `tint` dims the model (finished activation), `flash` blends it to white (hit).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D team_mask : source_color, hint_default_black, filter_linear_mipmap, repeat_enable;
uniform bool use_mask = false;
uniform bool invert_mask = false;
uniform vec4 team_color : source_color = vec4(1.0);
uniform float tint = 1.0;
uniform float flash = 0.0;
uniform vec2 uv_offset = vec2(0.0);
uniform float roughness_value = 0.85;
uniform float metallic_value = 0.05;

void fragment() {
	vec3 base = texture(albedo_tex, UV + uv_offset).rgb;
	float mask = 0.0;
	if (use_mask) {
		mask = texture(team_mask, UV).r;
		if (invert_mask) {
			mask = 1.0 - mask;
		}
	}
	float shade = dot(base, vec3(0.333));
	vec3 painted = mix(base, team_color.rgb * (0.35 + 0.65 * shade), mask);
	ALBEDO = mix(painted * tint, vec3(1.0), flash);
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
}
