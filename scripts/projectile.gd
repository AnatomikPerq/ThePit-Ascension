extends Area2D
## Projectile — lobbed acid blob fired by the Spitter.
## Travels in a straight line at spawn velocity, despawns off-screen or on
## contact with the player. Strikes/Shockwaves can also destroy it.

const LIFETIME: float = 4.0
const SPEED: float = 700.0
const HIT_BURST: BurstPreset = preload("res://data/fx/projectile_hit.tres")
const FIZZLE_BURST: BurstPreset = preload("res://data/fx/projectile_fizzle.tres")

var _velocity: Vector2 = Vector2.ZERO
var _life: float = LIFETIME
var _player: CharacterBody2D

@onready var sprite: Sprite2D = $Sprite2D


func setup(origin: Vector2, target: Vector2, player: CharacterBody2D) -> void:
	global_position = origin
	_player = player
	var dir := (target - origin)
	if dir.length() < 1.0:
		dir = Vector2.RIGHT
	_velocity = dir.normalized() * SPEED
	# Slight arc: add a bit of upward velocity so the blob lobs.
	_velocity.y -= 150.0


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	area_entered.connect(_on_area_entered)


func _physics_process(delta: float) -> void:
	sprite.rotation += delta * 12.0 # cosmetic spin, every machine
	if not Net.is_sim_authority():
		return # motion is mirrored from the host

	_life -= delta
	if _life <= 0.0:
		queue_free()
		return

	# Gravity for the lob arc.
	_velocity.y += 900.0 * delta
	position += _velocity * delta

	# Despawn far away from the player.
	if is_instance_valid(_player):
		var below := global_position.y > _player.global_position.y + 1400.0
		var far := global_position.distance_to(_player.global_position) > 2200.0
		if below or far:
			queue_free()


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		# Each machine hurts only its own avatar; the host owns the free, so a
		# blob the host saw miss cannot hurt anyone.
		if body.get("peer_id") == Game.local_peer_id:
			body.take_damage(1, HurtCause.SPIT)
			Fx.burst(global_position, HIT_BURST)
		if Net.is_sim_authority():
			queue_free()


func _on_area_entered(area: Area2D) -> void:
	# Destroyed by the player's Strike or Shockwave. Scoring is the sim
	# authority's call; the strike hitboxes exist there too.
	if not Net.is_sim_authority():
		return
	if area.is_in_group("strike"):
		Fx.burst(global_position, FIZZLE_BURST)
		RunLedger.of(self).add_score(10, global_position, Color(0.45, 0.95, 0.3),
			area.get_meta(&"owner_peer", 0))
		queue_free()


