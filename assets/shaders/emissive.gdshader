shader_type canvas_item;
// Makes the pixels of ONE colour in a sprite brighter than white, and leaves the
// rest of it alone.
//
// The project renders 2D in HDR and the world's glow only picks up what is
// above 1.0 (data/fx/pit_environment.tres), so "brighter than white" is exactly
// "glows". A golem's warning triangle, a bat's eyes, the core of a bomb: the
// drawing already says which pixels are lit by using a colour nothing else in
// it uses, and this reads that off instead of asking for a second, hand-painted
// mask per sprite. Repaint the sprite and the glow follows.
//
// One material per key colour lives next to this file, and sprites share them:
//
//   glow_red.tres    (255, 66, 48)   golem triangle, slime eyes, bomb core, and
//                                    the bat's (255, 63, 63), inside tolerance
//   glow_pale.tres   (229, 229, 204) spitter eyes
//   glow_green.tres  (153, 229, 80)  pursuer eye
//   glow_yellow.tres (255, 255, 37)  Cyn's fist
//   glow_white.tres  (255, 255, 255) the edge of Tessa's blade
//   glow_lime.tres   (180, 253, 18)  the railgun's energy cells
//   glow_eyes.tres   three keys      the climbers: Cyn's amber (232, 152, 19) /
//                                    (229, 131, 1), Uzi's lilac (221, 153, 253),
//                                    Tessa's white. One avatar scene shows all
//                                    three, so its material carries all three;
//                                    none of the keys occurs in another
//                                    climber's frames (checked over every PNG).
//
// The match is made on the texture as drawn, before `modulate`, so a sprite
// flashed red by damage keeps glowing in the same places.

// The colour to light up. Pick it out of the sprite.
uniform vec4 key_color : source_color = vec4(1.0, 0.26, 0.19, 1.0);
// Two more, for a node that is several drawings at once. Alpha 0 = slot off.
uniform vec4 key_color_b : source_color = vec4(0.0);
uniform vec4 key_color_c : source_color = vec4(0.0);
// How far from the key a pixel may be and still count, as a distance in RGB.
// Tight enough that a neighbouring shade of the same hue stays dark.
uniform float tolerance : hint_range(0.0, 1.0) = 0.12;
// How much brighter than drawn. Anything above 1 starts to glow.
uniform float strength : hint_range(1.0, 24.0) = 3.0;
// Per NODE, on top of the material's strength, so two sprites can share one
// material and still differ: a bat's eyes are ten pixels and a golem's triangle
// is fifty-six, and at the same strength the bat is the one you do not see.
// Set it in the scene as `instance_shader_parameters/boost`.
instance uniform float boost : hint_range(0.0, 8.0) = 1.0;

varying vec4 tint;

float matches(vec3 pixel, vec4 key) {
	return key.a * (1.0 - step(tolerance, distance(pixel, key.rgb)));
}

// The same hue, as bright as it goes, with everything past white put into its
// strongest channel alone.
//
// Multiplying the whole colour is the obvious way and it is wrong on screen:
// the display clips each channel at 1, so (8, 0.4, 0.2) shows as (1, 0.4, 0.2)
// and a red triangle turns salmon. Here the weak channels stay where the
// drawing put them and only the leading one goes over, which is the one the
// glow is made from.
vec3 lit_from_inside(vec3 pixel, float amount) {
	float peak = max(pixel.r, max(pixel.g, pixel.b));
	vec3 hue = pixel / max(peak, 0.0001);
	vec3 lead = pow(hue, vec3(12.0));
	return hue * (1.0 + (amount - 1.0) * lead);
}

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec3 pixel = texture(TEXTURE, UV).rgb;
	float lit = max(matches(pixel, key_color),
			max(matches(pixel, key_color_b), matches(pixel, key_color_c)));
	COLOR.rgb = mix(COLOR.rgb, lit_from_inside(pixel, strength * boost) * tint.rgb, lit);
}
