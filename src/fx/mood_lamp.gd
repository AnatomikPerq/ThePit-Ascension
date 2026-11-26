class_name MoodLamp
extends PointLight2D
## The light a climber carries.
##
## Its colour and strength are not its own: they are the mood of the level she is
## in, handed down by `Atmosphere` from `WorldTheme.lamp_by_ascent`. It burns warm
## and strong at the bottom of the pit and is all but out by the surface, where
## the ambient is already near white — a lamp on top of daylight pushes everything
## next to her past white and into the glow, which is reserved for things that
## are actually lit from inside.
##
## Every avatar has one, puppets included, so in a session the other climbers are
## lights moving about the shaft before they are anything else.
##
## It is authored OFF (energy 0 in Player.tscn) and stays off until a world's
## Atmosphere says otherwise. An avatar that is not in a pit — a test, the sprite
## gallery — is standing in full light already, and a lamp added to that is the
## over-bright case this node exists to prevent.

## A per-scene multiplier on the mood's energy, for a light that should follow
## the mood but be dimmer or brighter than a climber's.
@export var gain: float = 1.0


## `mood` is a sample of `lamp_by_ascent`: RGB is the colour, ALPHA IS THE ENERGY.
func set_mood(mood: Color) -> void:
	color = Color(mood.r, mood.g, mood.b)
	energy = mood.a * gain
