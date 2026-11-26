shader_type canvas_item;
// For something bright and see-through laid over the dark: a wash of light, a
// glowing ring, an afterimage. It makes it as see-through as it was DRAWN to be.
//
// The project renders 2D in linear light (`rendering/viewport/hdr_2d`), and in
// linear light half-transparent white over black is not mid-grey, it is the
// 73% grey a monitor shows for half the light. Every translucent bright thing
// authored before that setting was turned on came out far heavier than its
// alpha says: the explosion's screen wash, tuned to a quarter, covered the
// frame like fog, and the shockwave's soft inner edge filled in solid.
//
// Raising the alpha to the display's gamma puts it back: over a dark background
// the result is the one the same alpha gave before. It is only right for LIGHT
// over DARK, which is what the pit is - a dark veil over a bright scene needs
// the opposite correction and must not use this.
//
// The colour is left alone, so anything brighter than white still glows.

// The display's gamma. 2.2 undoes linear blending; 1.0 switches this off.
uniform float gamma : hint_range(1.0, 3.0) = 2.2;

void fragment() {
	COLOR.a = pow(COLOR.a, gamma);
}
