extends StaticBody2D
## One scene/physics body for a terrain layer. Logical cells keep save identity.
const CellScript = preload("res://scenes/world/TerrainCell.gd")
const StrataScript = preload("res://scripts/world/TerrainStrata.gd")
const SIZE: float = 32.0
var cells: Dictionary = {}
var _shape: RectangleShape2D
var _textures: Dictionary = {}
var _draw_groups: Dictionary = {}
## Spatial index for O(1) neighbour lookup during _draw, needed for face shading.
## Keyed on ABSOLUTE block coordinates, not on (grid_x, grid_y). Those are column-
## relative — grid_y counts rows below THIS column's own ground — so on a step
## between two columns of different height the same grid_y sits at two different
## world heights and a (gx, gy) index would report the wrong neighbour.
var _by_grid: Dictionary = {}
## Horizontal extent of this batch. A chunk's outermost columns have their true
## neighbour in the adjacent chunk's batch, which this one cannot see, so they are
## excluded from side shading — otherwise every chunk boundary would grow a dark
## vertical line and reintroduce the seam that the tile de-seaming pass removed.
var _min_bx: int = 0
var _max_bx: int = 0
var _has_extent: bool = false

## Strata palette. tile_deep's art is BROWN (mean 133,94,71), which is why every
## underground row read as the same dirt however deep it went. These modulates turn
## the same tile into neutral stone and near-black deep rock without new art, which
## also avoids re-importing tiles and re-running the de-seaming pass on them.
const TINT_STONE := Color(0.79, 1.10, 1.55)
const TINT_DEEP := Color(0.54, 0.79, 1.21)

const ORE_COLORS: Dictionary = {
	StrataScript.ORE_COAL: Color(0.13, 0.13, 0.16),
	StrataScript.ORE_COPPER: Color(0.78, 0.45, 0.22),
	StrataScript.ORE_GOLD: Color(0.96, 0.79, 0.26),
	StrataScript.ORE_CRYSTAL: Color(0.56, 0.86, 0.96),
}

## Carved-edge shading. A dug chamber used to end in a hard rectangular cut because
## every cell was drawn as a flat square regardless of what was beside it.
const EDGE_SHADOW := Color(0.0, 0.0, 0.0, 0.26)
const EDGE_RIM := Color(1.0, 0.96, 0.85, 0.10)
const EDGE_THICKNESS: float = 5.0

## Colour of the grass tufts on this batch's surface row. Set per level: the tufts
## were a hardcoded green, so the ice level grew grass and so did the underworld.
##
## The per-tuft jitter is a BRIGHTNESS scale, not the old additive green bias. That
## bias added up to +0.2 to the GREEN channel alone — invisible on grass, which is
## green anyway, and the reason the Moon's surface still measured (130, 152, 100)
## after its rock was correctly grey. Scaling all three channels keeps the variety
## and keeps whatever hue the level asked for.
var tuft_color: Color = Color(0.25, 0.55, 0.22)
## Which art the surface row of a cavern level uses. `tile_cave_surface` carries a
## BAKED grass strip whose pixels run to (236, 255, 182) — so saturated that no
## multiplicative tint can neutralise it. Measured on the Moon: after a 0.68 green
## multiplier the strip still rendered (103, 145, 56), green-dominant, because the
## art underneath is roughly (117, 213, 49). A level that should not have grass must
## therefore not use the grass tile at all; tufts supply its accent instead.
var surface_tile: String = "tile_cave_surface"


func _init() -> void:
	collision_layer = 1
	collision_mask = 0
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_shape = RectangleShape2D.new()
	_shape.size = Vector2(SIZE, SIZE)

func add_cell(key: String, pos: Vector2, gx: int, gy: int, grass: bool, treasure: bool, cave: bool, depth: int, material_id: int = -1, ore_id: int = 0, level_tint: Color = Color.WHITE):
	var cell = CellScript.new()
	cell.batch_ref = weakref(self)
	cell.key = key
	cell.local_position = pos
	cell.grid_x = gx
	cell.grid_y = gy
	cell.is_grass = grass
	cell.has_treasure = treasure
	cell.is_cave = cave
	cell.total_depth = depth
	cell.material_id = material_id
	cell.ore_id = ore_id
	cell.shape_owner = create_shape_owner(self)
	shape_owner_set_transform(cell.shape_owner, Transform2D(0.0, pos))
	shape_owner_add_shape(cell.shape_owner, _shape)
	cell.tile = _tile_for(cell)
	cell.base_tint = level_tint if cell.is_cave else _base_tint_for(cell)
	if not _textures.has(cell.tile):
		_textures[cell.tile] = load("res://assets/sprites/world/%s.png" % cell.tile)
		_draw_groups[cell.tile] = {}
	cells[key] = cell
	var spatial := _spatial_key(pos)
	cell.spatial_key = spatial
	_by_grid[spatial] = cell
	if _has_extent:
		_min_bx = mini(_min_bx, spatial.x)
		_max_bx = maxi(_max_bx, spatial.x)
	else:
		_min_bx = spatial.x
		_max_bx = spatial.x
		_has_extent = true
	_draw_groups[cell.tile][key] = cell
	queue_redraw()
	return cell


static func _spatial_key(pos: Vector2) -> Vector2i:
	return Vector2i(roundi((pos.x - SIZE / 2.0) / SIZE), roundi((pos.y - SIZE / 2.0) / SIZE))


func _tile_for(cell) -> String:
	## Cave LEVELS (Level 2 and below) keep their own art and ignore strata entirely.
	if cell.is_cave:
		return surface_tile if cell.is_grass else _cave_body_tile(cell)
	if cell.is_grass:
		return "tile_grass"
	## material_id < 0 means a pre-v4 world, which had no strata. Those worlds must
	## keep their original look, so the legacy row>=6 rule stands untouched.
	if cell.material_id < 0:
		return "tile_deep" if cell.grid_y >= 6 else "tile_dirt"
	return "tile_dirt" if cell.material_id == StrataScript.MAT_DIRT else "tile_deep"


## Pick one of four quarter-turns of the cavern rock, per cell.
##
## A single 32px tile repeated over a whole wall shows its own crack network as a
## regular lattice, and a lattice is exactly the "blocky" read this art was redrawn to
## remove — the tile can be as painterly as you like and the GRID is still what the eye
## picks up. The four PNGs are rotations of one drawing (tools/svg/manifest.json), so
## there is one source to maintain, and a square tile that wraps on both axes still
## wraps after a quarter turn. Cracks no longer line up across cells, which is the
## point: a wall of rough rock does not have continuous seams.
##
## Keyed on the cell's own coordinates rather than on a counter, so the same cell draws
## the same variant every time its chunk is streamed back in.
static func _cave_body_tile(cell) -> String:
	var variant: int = absi(cell.grid_x * 73856093 + cell.grid_y * 19349663) % 4
	return "tile_cave_dirt" if variant == 0 else "tile_cave_dirt_%d" % variant


func _base_tint_for(cell) -> Color:
	if cell.is_cave or cell.material_id < 0:
		return Color.WHITE
	match cell.material_id:
		StrataScript.MAT_STONE:
			return TINT_STONE
		StrataScript.MAT_DEEP:
			return TINT_DEEP
		_:
			return Color.WHITE


func remove_cell(key: String) -> void:
	if not cells.has(key):
		return
	var cell = cells[key]
	remove_shape_owner(cell.shape_owner)
	_draw_groups[cell.tile].erase(key)
	cells.erase(key)
	if _by_grid.get(cell.spatial_key) == cell:
		_by_grid.erase(cell.spatial_key)
	cell.removed = true
	queue_redraw()

func dig() -> void:
	pass # Touch identifies this collider as terrain; MainScene resolves the aimed cell.


func _depth_brightness(cell) -> float:
	if cell.is_grass or cell.grid_y < 3:
		return 1.0
	return lerpf(1.0, 0.4, clampf(float(cell.grid_y - 3) / maxi(cell.total_depth - 3, 1), 0, 1))


func _draw() -> void:
	# Group non-overlapping tiles by texture to preserve batching.
	for tile: String in _draw_groups:
		var texture: Texture2D = _textures[tile]
		for key: String in _draw_groups[tile]:
			var cell = _draw_groups[tile][key]
			var brightness: float = _depth_brightness(cell)
			draw_texture_rect(texture, Rect2(cell.local_position - Vector2.ONE * 16, Vector2.ONE * 32), false, Color(brightness, brightness, brightness) * cell.base_tint * cell.tint)
	for key: String in cells:
		var cell = cells[key]
		if cell.is_grass:
			_draw_tufts(cell)
		if cell.ore_id != StrataScript.ORE_NONE:
			_draw_ore(cell)
		_draw_carved_edges(cell)
		if cell.has_treasure:
			var brightness: float = _depth_brightness(cell)
			draw_rect(Rect2(cell.local_position - Vector2(2, 2), Vector2(4, 4)), Color(brightness, 0.85 * brightness, 0.2 * brightness, 0.4))


func _draw_tufts(cell) -> void:
	## The accent along the walkable row: grass on Level 1, frost in the Frozen Caverns,
	## ash in the Underworld, rock chips on the Moon. One shape has to carry all four,
	## which it can, because what separates them is colour and the eye reads a small
	## tapered sliver as a blade or as a chip depending on what is around it.
	##
	## These were axis-aligned RECTANGLES, 2 to 4 pixels wide. On a green level that
	## passes for grass. On the Moon it was a row of little white blocks standing to
	## attention along the horizon — a picket fence, and the single most obviously
	## "blocky" thing left in the terrain once the tiles were redrawn.
	##
	## A tapered quad with a per-tuft lean costs one more vector than the rect did.
	var hash_value: int = absi((cell.grid_x * 7919 + 13) % 1000)
	for i in 2 + hash_value % 3:
		var tuft_hash: int = absi((cell.grid_x * 3571 + i * 997) % 1000)
		var width: float = 2.0 + float(tuft_hash % 3)
		var height: float = 3.0 + float(tuft_hash % 6)
		var x: float = -16.0 + float(tuft_hash % 28) + 2.0
		## Lean is signed and deterministic. A field of tufts all leaning the same way
		## looks combed; alternating by hash looks wind-blown.
		var lean: float = (float(tuft_hash % 7) - 3.0) * 0.45
		var base_y: float = cell.local_position.y - 16.0
		var left: float = cell.local_position.x + x
		var tip: float = left + width * 0.5 + lean
		var shift: float = float(tuft_hash % 100) / 500.0
		var col := Color(tuft_color.r * (1.0 + shift), tuft_color.g * (1.0 + shift), tuft_color.b * (1.0 + shift))
		draw_colored_polygon(PackedVector2Array([
			Vector2(left, base_y),
			Vector2(left + width, base_y),
			Vector2(tip + width * 0.18, base_y - height),
			Vector2(tip - width * 0.18, base_y - height),
		]), col)


func _draw_ore(cell) -> void:
	## Three nuggets, placed deterministically from the cell's own grid coordinates so
	## a re-entered chunk draws the identical vein. Kept off the tile border, or the
	## speckles would line up across neighbours and read as a grid again.
	var base: Color = ORE_COLORS.get(cell.ore_id, Color.WHITE)
	var brightness: float = _depth_brightness(cell)
	## Crystal is the reward at the bottom of the dig and should stay legible in the
	## dark, so it ignores the depth dimming that everything else obeys.
	var lit: float = 1.0 if cell.ore_id == StrataScript.ORE_CRYSTAL else brightness
	var tinted := Color(base.r * lit, base.g * lit, base.b * lit)
	## Nuggets are hexagons, not squares. A 4-to-7 pixel SQUARE of flat colour on a rock
	## wall does not read as ore, it reads as a dropped tile, and a vein of three of them
	## was one of the things that made the underground look built out of blocks. The same
	## three marks cut to a hexagon read as something embedded in the rock.
	var lit_face := Color(minf(tinted.r * 1.35, 1.0), minf(tinted.g * 1.35, 1.0), minf(tinted.b * 1.35, 1.0))
	for i in 3:
		var h: int = absi((cell.grid_x * 6151 + cell.grid_y * 2749 + i * 1409) % 10000)
		var size: float = 4.0 + float(h % 3)
		var ox: float = -10.0 + float((h / 7) % 16)
		var oy: float = -10.0 + float((h / 131) % 16)
		var c: Vector2 = cell.local_position + Vector2(ox + size * 0.5, oy + size * 0.5)
		var rx: float = size * 0.5
		var ry: float = size * 0.58
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(0, -ry), c + Vector2(rx, -ry * 0.38), c + Vector2(rx, ry * 0.38),
			c + Vector2(0, ry), c + Vector2(-rx, ry * 0.38), c + Vector2(-rx, -ry * 0.38),
		]), tinted)
		## One lit facet on the upper left, the same trick the rock tiles use.
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(0, -ry), c + Vector2(rx * 0.55, -ry * 0.42),
			c + Vector2(0, 0), c + Vector2(-rx * 0.55, -ry * 0.42),
		]), lit_face)


func _draw_carved_edges(cell) -> void:
	## Shade the faces that touch open air. Without this a dug chamber or a cave ends
	## in a flat rectangular cut, because a cell is drawn the same whether it is buried
	## or standing at the edge of a void. Grass rows are skipped: their exposed top is
	## already the lit surface of the world.
	var at: Vector2i = cell.spatial_key
	var pos: Vector2 = cell.local_position
	if not cell.is_grass and not _by_grid.has(at + Vector2i(0, -1)):
		draw_rect(Rect2(pos + Vector2(-16, -16), Vector2(32, EDGE_THICKNESS)), EDGE_RIM)
	if not _by_grid.has(at + Vector2i(0, 1)):
		draw_rect(Rect2(pos + Vector2(-16, 16 - EDGE_THICKNESS), Vector2(32, EDGE_THICKNESS)), EDGE_SHADOW)
	if at.x > _min_bx and not _by_grid.has(at + Vector2i(-1, 0)):
		draw_rect(Rect2(pos + Vector2(-16, -16), Vector2(EDGE_THICKNESS, 32)), EDGE_SHADOW)
	if at.x < _max_bx and not _by_grid.has(at + Vector2i(1, 0)):
		draw_rect(Rect2(pos + Vector2(16 - EDGE_THICKNESS, -16), Vector2(EDGE_THICKNESS, 32)), EDGE_SHADOW)
