class_name RunRecorder
extends RefCounted
## Turns this machine's run into one RunReport when it ends, and hands it to
## Telemetry — which decides whether anything is sent.
##
## A World holds one. It knows three moments: the run started (`begin`), the
## local climber took an upgrade (`took`), and the run is over for this machine
## (`finish`). Everything else is read off the world at the end, from the same
## places the end screen reads it.
##
## Exactly one report per run, whatever the ending: `finish` makes one and every
## later call is ignored, so a death followed by RESTART, or a win followed by
## MAIN MENU, is the death or the win and not also a "left". A machine with no
## climber of its own — a spectator, a dedicated server — never begins, and so
## never reports.
##
## Nothing here is simulation: it reads state, writes none, and runs only on
## the machine that owns the avatar it describes.

var _world: Node2D
var _begun: bool = false
var _done: bool = false
var _start_tick: int = 0
var _players: int = 1
var _upgrades: PackedStringArray = []
## What was on the menu for each of them, index for index.
var _offered: Array[PackedStringArray] = []


## The run has started. Call once the avatars exist, on a world that has a face.
func begin(world: Node2D) -> void:
	_world = world
	var avatar: Variant = world.get(&"player")
	if not is_instance_valid(avatar):
		return # watching, not climbing: nothing of ours to report
	var me := avatar as CharacterBody2D
	_begun = true
	_start_tick = Engine.get_physics_frames()
	# Climbers, not everybody in the room: a spectator has no avatar.
	_players = maxi((world.get(&"players") as Dictionary).size(), 1)
	_upgrades.clear()
	_offered.clear()
	me.reset_hurts()


## The local climber took `def` from `menu` — every upgrade that was on offer at
## that moment, `def` among them. A grant made without asking is a menu of one.
## "Taken in 90% of runs" means nothing until it is known how often it was the
## only thing there to take; this is the half that says.
func took(def: UpgradeDef, menu: Array[UpgradeDef]) -> void:
	if not _begun or _done or def == null or _upgrades.size() >= RunReport.MAX_UPGRADES:
		return
	# In menu order, left to right. The one taken is always in it, even past the
	# cap: a menu entry that does not contain its own choice is refused.
	var id := String(def.id)
	var shown := PackedStringArray()
	for other in menu:
		if other != null:
			shown.append(String(other.id))
	if not shown.has(id):
		shown.append(id)
	var last := shown.size() - 1
	while shown.size() > RunReport.MAX_OFFERED:
		if shown[last] != id:
			shown.remove_at(last)
		last -= 1
	_upgrades.append(String(def.id))
	_offered.append(shown)


## The run is over for this machine. `outcome` is one of RunReport.OUTCOMES.
## Returns the report that was made, or null when there was none to make —
## already made, never begun, or the climber is gone.
func finish(outcome: String) -> RunReport:
	if not _begun or _done:
		return null
	_done = true
	var report := build(outcome)
	if report != null:
		Telemetry.submit(report)
	return report


## A session's run is over because somebody reached the surface. `won` is the
## team's win in co-op and this machine's own in a race.
##
## Lying on the floor when it ends is "died", whoever won — the climber's run
## ended down. A racer still on her feet when somebody else reached the surface
## "lost": not won, not dead, and not walked away from, and a race is the one
## mode where where-she-was-when-it-ended is the whole result.
func finish_session(won: bool) -> RunReport:
	var avatar: Variant = _world.get(&"player") if is_instance_valid(_world) else null
	if is_instance_valid(avatar) and bool((avatar as Node).get(&"is_downed")):
		return finish("died")
	return finish("won" if won else "lost")


## The report, without sending it or marking the run reported. Public so a test
## can look at what WOULD go.
func build(outcome: String) -> RunReport:
	if not is_instance_valid(_world):
		return null
	# Variant first: a freed avatar cannot be bound to a typed variable, and
	# "already freed" is one of the answers being asked about.
	var avatar: Variant = _world.get(&"player")
	var ledger := _world.get(&"run") as RunLedger
	var mine: PlayerRun = ledger.local_run() if ledger != null else null
	if not is_instance_valid(avatar) or mine == null:
		return null
	var me := avatar as CharacterBody2D
	var report := RunReport.new()
	_fill_build(report)
	_fill_run(report, me)
	_fill_ending(report, me, outcome)
	report.score = mine.score
	report.kills = mine.kills
	report.max_combo = mine.max_combo
	report.ticks = maxi(Engine.get_physics_frames() - _start_tick, 0)
	report.upgrades = _upgrades.duplicate()
	report.offered = _offered.duplicate(true)
	report.hurt_by = (me.get(&"hurt_by") as Dictionary).duplicate()
	return report


func _fill_build(report: RunReport) -> void:
	report.build = BuildInfo.build()
	report.version = BuildInfo.version()
	report.content = NetProtocol.content_hash().left(12)


func _fill_run(report: RunReport, me: CharacterBody2D) -> void:
	var session: NetSession = _world.get(&"session")
	if session == null or not session.active:
		report.mode = "solo"
	else:
		report.mode = "race" if session.is_versus() else "coop"
	report.players = _players
	var def: CharacterDef = me.get(&"character")
	report.character = String(def.id) if def != null else ""
	# Unsigned: a seed is 64 bits of pattern, and the report's alphabet for it is
	# digits only.
	report.world_seed = String.num_uint64(int(_world.get(&"world_seed")))
	report.device = "pad" if DeviceTracker.pad_active() else "keys"


func _fill_ending(report: RunReport, me: CharacterBody2D, outcome: String) -> void:
	# A climber out of hearts whose run is being walked away from — RESTART
	# pressed during the death animation, before the end screen — died.
	if outcome == "left" and int(me.get(&"health")) <= 0:
		outcome = "died"
	report.outcome = outcome
	report.cause = String(me.get(&"last_hurt")) if outcome == "died" else ""
	var profile: WorldProfile = _world.get(&"profile")
	var max_depth: float = _world.get(&"max_depth")
	# Out of the tree is a real case here: a world reports "left" from its own
	# _exit_tree, after its children have gone. Avatars are children of the world
	# and the world sits at the origin, so the local position is the same number.
	var y: float = me.global_position.y if me.is_inside_tree() else me.position.y
	report.level_count = profile.level_count
	report.level = clampi(int((max_depth - y) / profile.level_height) + 1, 1,
		profile.level_count)
	report.ascent = clampf(1.0 - y / max_depth, 0.0, 1.0)
	report.max_hearts = maxi(int(me.get(&"max_health")), 1)
	report.hearts = clampi(int(me.get(&"health")), 0, report.max_hearts)
