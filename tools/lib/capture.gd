extends RefCounted
## What the window is showing, as an image a PNG can hold.
##
##   const Capture := preload("res://tools/lib/capture.gd")
##   var img := await Capture.grab(self)
##
## This exists because of `rendering/viewport/hdr_2d`. With it on, 2D is drawn
## into a half-float buffer in LINEAR light and only turned into sRGB as it is
## handed to the screen — so `get_viewport().get_texture().get_image()` is no
## longer the picture on the monitor. Saved as it comes it is a dark, crushed
## version of the frame, and a harness that compares or eyeballs it is looking at
## something no player ever sees. Every capture tool in this folder goes through
## here instead, so they all agree with the window and with each other.
##
## The conversion is done by the GPU, in float, exactly as the final blit does
## it: the frame is put on a quad in a one-shot 8-bit SubViewport behind a
## linear-to-sRGB shader. `Image.linear_to_srgb()` would have been one line, but
## it only works on 8-bit images, and squeezing a linear frame into 8 bits first
## leaves about a dozen levels for the whole bottom third of the pit.
##
## With HDR off this hands back the viewport image untouched, so the tools keep
## working if the setting is ever turned off again.
##
## A coroutine: it costs one extra rendered frame. Call it after the frame you
## want has been drawn — `await RenderingServer.frame_post_draw` first, exactly
## as before.

const TO_SRGB := """
shader_type canvas_item;
render_mode unshaded, blend_disabled;
void fragment() {
	vec3 lin = clamp(texture(TEXTURE, UV).rgb, 0.0, 1.0);
	vec3 lo = lin * 12.92;
	vec3 hi = 1.055 * pow(lin, vec3(1.0 / 2.4)) - 0.055;
	COLOR = vec4(mix(hi, lo, vec3(lessThan(lin, vec3(0.0031308)))), 1.0);
}
"""


## `host` is any node in the tree whose viewport is the one to photograph.
static func grab(host: Node) -> Image:
	var viewport := host.get_viewport()
	var frame := viewport.get_texture().get_image()
	if not viewport.use_hdr_2d:
		return frame

	var stage := SubViewport.new()
	stage.size = frame.get_size()
	stage.disable_3d = true
	stage.use_hdr_2d = false
	stage.render_target_update_mode = SubViewport.UPDATE_ONCE

	var shader := Shader.new()
	shader.code = TO_SRGB
	var material := ShaderMaterial.new()
	material.shader = shader

	var quad := TextureRect.new()
	quad.texture = ImageTexture.create_from_image(frame)
	quad.material = material
	quad.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	quad.size = Vector2(frame.get_size())
	stage.add_child(quad)

	host.get_tree().root.add_child(stage)
	await RenderingServer.frame_post_draw
	var out := stage.get_texture().get_image()
	stage.queue_free()
	return out
