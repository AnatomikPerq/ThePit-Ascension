shader_type canvas_item;
// One layer of the backdrop, seen through however much air there is in front of
// it.
//
// The textures under assets/backdrop/ keep their own contrast; DISTANCE is this
// shader. `fog_amount` is how far the layer has faded into the colour of the
// air, and it is the only thing that differs between the far heap and the
// chains by the wall. In dark air that makes distant things fainter; in the
// pale air near the surface the very same number makes them paler while the
// near ones stay as silhouettes - both are what distance looks like, and
// neither needed a second texture.
//
// Unshaded on purpose. The world's CanvasModulate and the climbers' lamps are
// about the gameplay layer; a backdrop that dimmed and flared with them would
// change every time the lighting was retuned, and could not be put behind the
// main menu, which has neither.
render_mode unshaded;

// Multiplies the texture. Set from WorldTheme.backdrop_tint_by_ascent.
uniform vec4 tint : source_color = vec4(1.0);
// The colour of the air. Set from WorldTheme.fog_by_ascent.
uniform vec4 fog : source_color = vec4(0.0, 0.0, 0.0, 1.0);
// 0 = right in front of you, 1 = gone. Authored per layer in Backdrop.tscn.
uniform float fog_amount : hint_range(0.0, 1.0) = 0.5;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	COLOR.rgb = mix(tex.rgb * tint.rgb, fog.rgb, fog_amount);
}
