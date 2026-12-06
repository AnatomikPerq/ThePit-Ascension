@tool
class_name StructureDef
extends Resource
## One set piece: a small arrangement of platforms that was DRAWN rather than
## rolled, dropped into a level so the climb has places in it.
##
## Everything else the generator makes is rows of random ledges, and sixteen
## thousand pixels of that reads as one texture. A structure is a shape somebody
## decided on — a diamond, a bridge with a hole in it, a long stair — and it is
## data: `layout` is the drawing, one character per block, and adding another
## set piece is a `.tres` in data/worlds/structures/ and a row in the profile's
## list. No generator change.
##
## Reading the drawing:
##
## - each line is one row of platforms, TOP row first;
## - each character is one block (`WorldProfile.block_width` wide);
## - `#` is solid, anything else is air; a run of `#` becomes ONE platform;
## - the drawing is centred in the shaft, so its width in characters is how
##   wide the piece is. `WorldProfile.structure_columns()` is the widest that
##   fits between the side margins.
##
## What makes one fair: the bottom row is how a climber gets IN and the top row
## is how they get OUT, and both are reached from random ledges that could be
## anywhere — so spread the bottom row across the width, keep rows no further
## apart than the weakest first jump (Tessa's, 238 px), and keep the gap between
## one ledge and the next one up to about four blocks. Two more that are easy to
## break by accident: EVERY bottom ledge has a way to the top row (one under a
## lid is a trap, not an entrance), and no bottom ledge is much wider than five
## blocks, because a climber who comes up under one has to get round its end.
##
## test/world_generation_test.gd flies every drawing in the profile's list with
## every climber, both ways round, and fails on any of this.
## tools/world_balance.gd measures what came out in the pit.

## Stable id, for logs and for the debug overlay. Never shown to a player.
@export var id: StringName = &""
## The drawing. See the class comment.
@export_multiline var layout: String = ""
## Vertical distance between two rows of the drawing, in pixels.
@export_range(60.0, 240.0, 1.0) var row_height: float = 120.0
## May be built mirrored left-to-right. One draw decides; a symmetric drawing
## loses nothing by leaving it on.
@export var mirrorable: bool = true


## The drawing as rows, top first, blank lines and trailing spaces dropped.
func rows() -> PackedStringArray:
	var out := PackedStringArray()
	for line in layout.split("\n"):
		var row := line.strip_edges(false, true)
		if row.strip_edges() != "":
			out.append(row)
	return out


## How many blocks wide the drawing is.
func columns() -> int:
	var widest := 0
	for row in rows():
		widest = maxi(widest, row.length())
	return widest


## The vertical room the piece takes, top ledge to bottom ledge.
func span() -> float:
	return maxf(rows().size() - 1, 0) * row_height


## Every run of `#` in one row, as [first column, block count] pairs.
static func runs_in(row: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var start := -1
	for i in row.length() + 1:
		var solid := i < row.length() and row[i] == "#"
		if solid and start < 0:
			start = i
		elif not solid and start >= 0:
			out.append(Vector2i(start, i - start))
			start = -1
	return out
