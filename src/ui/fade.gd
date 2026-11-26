extends CanvasLayer
## The curtain between scenes: black, lifting. The Router owns one and calls
## play() the moment a new scene is in the tree.
##
## It only ever fades IN. A fade out would have to hold the swap back until it
## finished, and the swap is the one thing every probe in tools/ times itself
## against — so the old scene simply goes, and the new one arrives from black.
## How long that takes is the clip's length, in Fade.tscn.

@onready var anim: AnimationPlayer = $AnimationPlayer


func play() -> void:
	anim.stop()
	anim.play(&"fade_in")
