class_name PlatformChain
extends Node2D
## A length of chain hanging under a platform. Dressing: it has no collision, it
## is not replicated, and nothing in the simulation knows it is there.
##
## The chain is ONE link drawn once (assets/backdrop/chain_link.png) and tiled
## down a Sprite2D region, so its length is a region height rather than a row of
## nodes. `Atmosphere` hangs these once, when the world is built, and tells each
## one when the platform it hung from is gone.

## How far the chain drops, and how long it takes, once there is nothing left to
## hang from.
@export var fall_distance: float = 460.0
@export var fall_time: float = 0.55

@onready var links: Sprite2D = $Links
@onready var hook: Sprite2D = $Hook


## `length` in world pixels. It is rounded down to whole links — half a link is
## not something a chain has.
func hang(length: float) -> void:
	var link := float(links.texture.get_height())
	var count := maxi(1, int(length / (link * links.scale.y)))
	links.region_rect = Rect2(0.0, 0.0, links.texture.get_width(), count * link)
	hook.position.y = count * link * links.scale.y


## The platform this hung from was destroyed. Connected to its `tree_exiting`,
## which also fires when the whole world is being torn down — hence the guard:
## a chain on its way out of the tree has nowhere to fall.
func let_go() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var fall := create_tween().set_parallel()
	fall.tween_property(self, ^"position:y", position.y + fall_distance, fall_time) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fall.tween_property(self, ^"modulate:a", 0.0, fall_time)
	fall.chain().tween_callback(queue_free)
