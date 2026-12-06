extends Node
## Every UI surface, photographed in another language, for eyeballing:
##
##   godot --path . tools/i18n_check.tscn -- <out_dir> [locale]
##
## The locale defaults to "ru". It is set here, by hand, because nothing else
## will: a scene under tools/ is a harness, and under a harness the language
## setting deliberately leaves the locale alone so that every suite reads
## English. Then it is ui_check's tour, unchanged — the point is the same
## screens, with the longer words in them, to see what no longer fits.
##
## NOT a gate. test/i18n_test.gd is the gate for whether a string is
## translated; this is for whether the translation fits, which only looking
## can answer.

const UI_CHECK := preload("res://tools/ui_check.gd")


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	TranslationServer.set_locale(args[1] if args.size() > 1 else "ru")
	var tour: Node = UI_CHECK.new()
	tour.name = "UICheck"
	add_child(tour)
