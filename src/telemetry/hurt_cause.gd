class_name HurtCause
extends RefCounted
## What took a heart, as one short id — the vocabulary of `RunReport.cause` and
## the keys of `RunReport.hurt_by`.
##
## It exists so the question "what is unfair in the pit" has an answer that is
## not a guess: every call that costs a climber a heart names what did it, and
## the avatar's own machine counts them (Player.hurt_by). Nothing here decides
## anything in the game. A cause is a label on a hit that was going to happen
## anyway, and it never crosses the wire.
##
## The whole vocabulary, which must stay inside RunReport's limits (an id of at
## most 32 characters from [a-z0-9_], at most 16 of them in one report):
##
##   golem slime pursuer bat spitter   an enemy's body, or landing on one that
##                                     does not allow it — the file name of its
##                                     EnemyStats, so a sixth enemy names itself
##   spit                              the spitter's acid blob
##   bomb                              a bomb's blast wave (again its stats file)
##   bomb_point_blank                  a bomb set off against your own body
##   crush                             squeezed between two pieces of level
##   rival                             a racer's strike, shockwave, shot, beam or
##                                     dash-stomp
##   own_beam                          your own railgun beam coming back at you
##   enemy, blast                      the fallbacks when the thing that hurt you
##                                     cannot name itself

const CRUSH: StringName = &"crush"
const RIVAL: StringName = &"rival"
const OWN_BEAM: StringName = &"own_beam"
const SPIT: StringName = &"spit"
const ENEMY: StringName = &"enemy"
const BLAST: StringName = &"blast"
## A bomb going off against your body is a different event from being caught in
## its wave — it costs two hearts and it is the bomb landing on you rather than
## you misjudging a radius — so it gets its own id. Which of the two ends runs is
## exactly the kind of thing the report is for.
const POINT_BLANK_SUFFIX := "_point_blank"
## How far a hazard decided on another machine may be from the enemy we blame
## for it. See `nearest_enemy`.
const NEAREST_ENEMY_REACH: float = 400.0

static var _id_shape: RegEx


## The id of whatever a stats resource describes: its file name. `golem.tres`
## is "golem". A resource with no file of its own (built in code, or embedded
## in a scene) has no stable name, so it is `fallback` rather than a guess.
static func of(stats: Resource, fallback: StringName = ENEMY) -> StringName:
	if stats == null or stats.resource_path == "" or stats.resource_path.contains("::"):
		return fallback
	return clean(stats.resource_path.get_file().get_basename(), fallback)


## `text` if it is already a valid id, otherwise `fallback`. Nothing is rewritten
## into shape: a name that does not fit is a name somebody should look at.
static func clean(text: String, fallback: StringName = ENEMY) -> StringName:
	if _id_shape == null:
		_id_shape = RegEx.create_from_string("^[a-z0-9_]{1,32}$")
	return StringName(text) if _id_shape.search(text) != null else fallback


static func point_blank(cause: StringName) -> StringName:
	return clean(String(cause) + POINT_BLANK_SUFFIX, cause)


## The enemy nearest `from`, by id. For harm that was resolved on another
## machine and arrives as a bare `remote_hurt`: the message carries no cause and
## the wire is not changed to add one, but outside a race the only thing that
## sends it is an enemy we just landed on wrongly — which is under our feet.
static func nearest_enemy(from: Node2D) -> StringName:
	var best: StringName = ENEMY
	var best_distance := NEAREST_ENEMY_REACH * NEAREST_ENEMY_REACH
	for node: Node in NetSession.in_world(from, &"enemy"):
		var enemy := node as Node2D
		var combat: EnemyCombat = \
				enemy.get_node_or_null(^"Combat") as EnemyCombat if enemy != null else null
		if combat == null or combat.stats == null:
			continue
		var d := enemy.global_position.distance_squared_to(from.global_position)
		if d < best_distance:
			best_distance = d
			best = of(combat.stats)
	return best
