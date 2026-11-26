extends CharacterBody2D
## An oil canister — what a destroyed drone sometimes leaves behind.
##
## It pops out of the wreck, falls, comes to rest on whatever is under it and
## waits. The first climber to touch it gets a heart back, or score if they had
## none missing (see Player.take_oil — the avatar's own machine decides which,
## because health is its business). Nobody takes it and it blinks and goes.
##
## Not an enemy: there is nothing to kill, nothing here is in the "enemy" group
## and no EnemyCombat is involved. It is on NO collision layer, so enemies, bombs
## and beams do not know it exists; its mask is WORLD, so it lands.
##
## Authority, in the usual split:
## - the machine simulating the room moves it, notices who touched it and frees
##   it — a MultiplayerSpawner mirrors the node and its position to everyone;
## - the heart belongs to the taker's machine, so that is a request to it;
## - the puff is cosmetic and fires on every machine from one event.

const PICKUP_BURST: BurstPreset = preload("res://data/fx/oil_pickup.tres")

## How it leaves the wreck: straight up at this speed, with up to this much
## sideways drift either way so two in a row do not stack.
@export var pop_speed: float = 620.0
@export var pop_drift: float = 140.0
@export var gravity: float = 2400.0
@export var max_fall_speed: float = 900.0

var _taken: bool = false

## Who is standing in it. Mask PLAYER only; a downed body is on no layer at all,
## so a corpse lying on a canister does not drink it.
@onready var reach: Area2D = $Reach
## A beat before it can be taken, so it is seen to pop out rather than vanishing
## inside the stomp that made it.
@onready var arm_timer: Timer = $ArmTimer
## How long it waits. The `life` clip blinks through the last stretch of it.
@onready var life_timer: Timer = $LifeTimer
@onready var session: NetSession = NetSession.of(self)


func _ready() -> void:
	if not Net.is_sim_authority():
		return
	velocity = Vector2(randf_range(-pop_drift, pop_drift), -pop_speed)
	life_timer.timeout.connect(queue_free)


func _physics_process(delta: float) -> void:
	if _taken or not Net.is_sim_authority():
		return # position is mirrored from the authority
	velocity.y = minf(velocity.y + gravity * delta, max_fall_speed)
	if is_on_floor():
		velocity.x = 0.0
	move_and_slide()
	if arm_timer.is_stopped():
		_look_for_a_taker()


func _look_for_a_taker() -> void:
	for body in reach.get_overlapping_bodies():
		if not body.is_in_group(&"player"):
			continue
		if int(body.get("health")) <= 0 or body.get("is_downed") == true:
			continue
		_give_to(body)
		return


## The authority saw it touched. The heart is the taker's own machine's to add.
func _give_to(body: Node) -> void:
	_taken = true
	if not session.active or body.is_multiplayer_authority():
		body.take_oil()
	else:
		body.rpc_id(body.get_multiplayer_authority(), &"remote_oil")
	session.broadcast(self, &"_taken_everywhere")


## Seen everywhere; freed by the authority alone, so the spawner mirrors the
## removal instead of finding the node already gone.
@rpc("authority", "call_local", "reliable")
func _taken_everywhere() -> void:
	_taken = true
	visible = false
	Fx.burst(global_position, PICKUP_BURST)
	if Net.is_sim_authority():
		queue_free()
