class_name UpdatePanel
extends PanelContainer
## The update line: one sentence about whether a newer build exists, and one
## button for the only thing there is to do about it.
##
## It appears in two places and asks differently in each.
##
## On the main menu it asks by itself, once per launch, and stays out of sight
## unless there is something to say — nobody needs to be told the game is up to
## date every time they open it, and nobody needs to hear that the check could
## not reach the internet. `Settings.check_updates` turns that off.
##
## On the connect screen it is asked — a server has just refused this build as
## out of step — and there it says everything, including "you have the newest
## build", because that answer is the useful one: it means the SERVER is behind.
##
## It never downloads unasked. Finding a build makes a button; pressing the
## button fetches it; the fetched build makes another button, which restarts.
## All of the judgement is UpdateClient's — this only turns its states into
## words, and every word is in assets/i18n/update.ru.po.

## Say nothing when there is nothing to do. On for the menu, off where the
## player asked.
@export var quiet: bool = true

## The player has pressed something here. Until then a check that fails is
## nobody's concern but the log's — including a signature that does not verify,
## which on a menu nobody asked to see is far more often a release caught half
## way through being published than an attack, and installs nothing either way.
var _engaged: bool = false

## Checked once per run of the program, however many times the menu is opened.
static var _asked_this_launch: bool = false

@onready var client: UpdateClient = $Client
@onready var message: Label = $Row/Message
@onready var action: Button = $Row/Action
@onready var bar: ProgressBar = $Row/Bar


func _ready() -> void:
	client.changed.connect(_show.unbind(1))
	client.progressed.connect(_on_progress)
	action.pressed.connect(_on_action)
	visible = false
	if not quiet:
		return
	var boot := get_node_or_null(^"/root/Boot") as UpdateBoot
	if boot != null and boot.dropped == &"failed":
		# Said once: the launcher cleared the flag's cause, and the next start
		# of the program has no dropped build to mention.
		_say(tr("THE LAST UPDATE WOULD NOT START AND WAS REMOVED"), "", false)
		boot.dropped = &""
	if _asked_this_launch or not Settings.check_updates or not UpdateClient.wanted_here():
		return
	_asked_this_launch = true
	client.check()


## Ask now, and say whatever the answer is. For a screen where the player has a
## reason to want to know.
func ask() -> void:
	quiet = false
	_engaged = true
	if client.busy():
		return
	client.check()
	_show()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_show()


func _show() -> void:
	bar.visible = client.state == UpdateClient.State.DOWNLOADING
	match client.state:
		UpdateClient.State.CHECKING:
			_say(tr("CHECKING FOR UPDATES…"), "", quiet)
		UpdateClient.State.UP_TO_DATE:
			_say(tr("YOU HAVE THE NEWEST BUILD"), "", quiet)
		UpdateClient.State.AVAILABLE:
			_say(tr("VERSION %s IS OUT") % client.manifest.version, tr("UPDATE"), false)
		UpdateClient.State.MANUAL:
			_say(tr("VERSION %s IS OUT — IT NEEDS A FULL DOWNLOAD") % client.manifest.version,
				tr("OPEN THE PAGE"), false)
		UpdateClient.State.DOWNLOADING:
			_say(tr("DOWNLOADING VERSION %s") % client.manifest.version, tr("CANCEL"), false)
		UpdateClient.State.VERIFYING:
			_say(tr("CHECKING THE DOWNLOAD…"), "", false)
		UpdateClient.State.STAGED:
			_say(tr("VERSION %s IS READY") % client.manifest.version, tr("RESTART NOW"), false)
		UpdateClient.State.FAILED:
			# A check nobody asked for that fails is silence on the menu: a
			# player offline is not a player with a problem.
			_say(_failure(client.problem), tr("TRY AGAIN"), quiet and not _engaged)
		_:
			visible = false


func _say(words: String, button: String, hidden: bool) -> void:
	message.text = words
	action.text = button
	action.visible = button != ""
	visible = not hidden


func _failure(problem: StringName) -> String:
	match problem:
		UpdateClient.BAD_SIGNATURE, UpdateClient.BAD_MANIFEST:
			return tr("THE UPDATE WAS NOT SIGNED BY THE AUTHOR — NOT INSTALLED")
		UpdateClient.BAD_PACK:
			return tr("THE DOWNLOAD DID NOT MATCH — NOT INSTALLED")
		UpdateClient.STALLED:
			return tr("THE DOWNLOAD STOPPED")
		UpdateClient.DISK:
			return tr("COULD NOT SAVE THE UPDATE")
		UpdateClient.NOT_CONFIGURED:
			return tr("THIS BUILD DOES NOT UPDATE ITSELF")
		_:
			return tr("COULD NOT CHECK FOR UPDATES")


func _on_progress(received: int, total: int) -> void:
	bar.max_value = maxi(total, 1)
	bar.value = received


func _on_action() -> void:
	Audio.play(&"ui_confirm")
	_engaged = true
	match client.state:
		UpdateClient.State.AVAILABLE:
			client.download()
		UpdateClient.State.DOWNLOADING:
			client.cancel()
		UpdateClient.State.STAGED:
			if not client.restart():
				_say(tr("RESTART THE GAME TO FINISH UPDATING"), "", false)
		UpdateClient.State.MANUAL:
			OS.shell_open(_page())
		UpdateClient.State.FAILED:
			client.check()
		_:
			pass


## Where the full download is. The manifest's own page when it is a plain https
## address — it is signed, but it is about to be handed to a browser — and the
## project's releases page otherwise.
func _page() -> String:
	var page := client.manifest.page if client.manifest != null else ""
	return page if client.channel.allows(page) and page.begins_with("https://") \
			else ProjectLinks.RELEASES
