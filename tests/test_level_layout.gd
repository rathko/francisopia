extends Node
## Unit tests for LevelLayout — the vertical stack of the five levels.
##
## WHY THIS MODULE HAS TO EXIST. Level depths used to be computed by hand in three
## different places: `_l3_top_y()` rebuilt Level 2's bedrock from its config to find
## Level 3's ceiling, `_process` decided which level Francis was on with a hardcoded
## ladder of two y-thresholds, and `_generate_chunk` passed literal descent targets.
## Three copies of one truth is how Level 3 ended up sealed under Level 2's terrain —
## the bedrock gap and the terrain loop disagreed about where the shaft was. With five
## levels that arithmetic is no longer something to keep in your head, so it lives in
## one pure function that both the generator and the depth probe read.
##
## VSDD Red Gate: written before LevelLayout.gd exists.

const LevelLayout = preload("res://scripts/world/LevelLayout.gd")

var _pass_count := 0
var _fail_count := 0
var _test_name := ""

## The real numbers MainScene uses, so the layout is checked against the shipping world
## and not against a toy fixture.
const GROUND_Y := 725.0
const BEDROCK_Y := 725.0 + (4 + 16 + 1) * 32.0 + 16.0 + 10.0


func _configs() -> Array:
	return LevelLayout.default_configs()


func run_all_tests() -> void:
	print("=== LevelLayout Tests ===")
	test_ten_levels_exist()
	test_every_level_has_a_signature_feature()
	test_gravity_scales_are_playable()
	test_the_descent_gets_floatier_and_the_top_does_not()
	test_tints_do_not_overexpose()
	test_two_quest_words_per_level()
	test_levels_are_ordered_and_disjoint()
	test_surface_matches_mainscene_constants()
	test_level2_matches_the_shipped_arithmetic()
	test_level3_matches_the_shipped_arithmetic()
	test_level_at_resolves_every_level()
	test_level_at_is_monotonic_in_depth()
	test_level_at_clamps_above_and_below()
	test_every_level_has_headroom()
	test_descent_targets_land_inside_the_next_level()
	test_deepest_level_has_no_descent()
	test_configs_cover_every_level()
	test_each_level_is_visually_distinct()
	test_every_level_has_a_display_name()
	test_save_key_names_are_unchanged()
	print("=== Results: %d passed, %d failed ===" % [_pass_count, _fail_count])


func test_ten_levels_exist() -> void:
	_test_name = "ten_levels_exist"
	var layout := LevelLayout.build(GROUND_Y, BEDROCK_Y, _configs())
	if LevelLayout.DEEPEST_LEVEL != 10:
		assert_true(false, "DEEPEST_LEVEL is %d, expected 10" % LevelLayout.DEEPEST_LEVEL)
		return
	for level in range(1, LevelLayout.DEEPEST_LEVEL + 1):
		if not layout[level] is Dictionary or layout[level].is_empty():
			assert_true(false, "level %d missing from layout" % level)
			return
	assert_true(true, "layout describes all ten levels")


func test_every_level_has_a_signature_feature() -> void:
	_test_name = "signature_feature_per_level"
	## Ten levels that differ only by palette are one level with ten paint jobs. Each
	## must carry at least one thing that is ITS thing — the water, the rockets, the
	## flowers, the craters — or the descent stops being worth making.
	var configs := _configs()
	var signature_keys := [
		"has_mushrooms", "has_glow_trees", "has_icicles", "has_lava_pools", "has_embers",
		"has_giant_flowers", "has_butterflies", "has_bubbles", "has_fish",
		"has_rockets", "has_launch_lights", "has_rainbows", "has_craters", "has_earthrise",
	]
	for level in range(2, LevelLayout.DEEPEST_LEVEL + 1):
		var cfg: Dictionary = configs[level]
		if String(cfg.get("kind", "")) == "street":
			continue  # Car Town's signature IS the street and the cars.
		var found := false
		for key in signature_keys:
			if cfg.get(key, false):
				found = true
				break
		if not found:
			assert_true(false, "level %d (%s) has no signature feature" % [
				level, LevelLayout.display_name(level, configs)])
			return
	assert_true(true, "every level below the surface has something that is only its own")


func test_gravity_scales_are_playable() -> void:
	_test_name = "gravity_scales_playable"
	## Per-level gravity is what makes water floaty and the Moon a place a six-year-old
	## can finally jump properly. Too low and he sails off the top of the screen with no
	## way back down; too high and the level is just normal with a different colour.
	var configs := _configs()
	var varied := false
	for level in range(1, LevelLayout.DEEPEST_LEVEL + 1):
		var g: float = float(configs[level].get("gravity_scale", 1.0))
		if g < 0.15 or g > 1.0:
			assert_true(false, "level %d gravity_scale %.2f is outside the playable range" % [level, g])
			return
		if not is_equal_approx(g, 1.0):
			varied = true
	assert_true(varied, "at least one level changes how the world feels to move in")


func test_the_descent_gets_floatier_and_the_top_does_not() -> void:
	_test_name = "gravity_ramp_deepens"
	## Francis's favourite thing about the Moon was the jumping, so the floatiness is a
	## RAMP now rather than a surprise at the bottom: full gravity down to level 5, then
	## progressively lighter. Two separate claims, and the second is the load-bearing one.
	var configs := _configs()
	## 1. Levels 1-5 MUST stay at exactly 1.0. The auto-step (34px) and the summoned
	##    hut's climb crates are tuned against full gravity, and the starter words all
	##    happen up here. Making the meadow floaty would quietly break the hut climb.
	for level in range(1, 6):
		var g: float = float(configs[level].get("gravity_scale", 1.0))
		if not is_equal_approx(g, 1.0):
			assert_true(false, "level %d must stay at full gravity, found %.2f" % [level, g])
			return
	assert_true(true, "levels 1 to 5 keep full gravity, so the hut climb and auto-step stay tuned")

	## 2. Every level from 6 down is lighter than full, so the change is noticeable at
	##    each new depth rather than only on the Moon.
	for level in range(6, LevelLayout.DEEPEST_LEVEL + 1):
		var g: float = float(configs[level].get("gravity_scale", 1.0))
		if g >= 1.0:
			assert_true(false, "level %d is deep but still at full gravity (%.2f)" % [level, g])
			return
	assert_true(true, "every level from 6 down is lighter than the surface")

	## 3. The Moon stays the lightest place in the game. It is the reward for reaching the
	##    bottom and nothing above it may out-float it.
	var moon: float = float(configs[LevelLayout.DEEPEST_LEVEL].get("gravity_scale", 1.0))
	for level in range(1, LevelLayout.DEEPEST_LEVEL):
		var g: float = float(configs[level].get("gravity_scale", 1.0))
		if g <= moon:
			assert_true(false, "level %d (%.2f) is as floaty as the Moon (%.2f)" % [level, g, moon])
			return
	assert_true(true, "the Moon is still the lightest place in the game (%.2f)" % moon)


func test_levels_are_ordered_and_disjoint() -> void:
	_test_name = "levels_ordered_disjoint"
	## Each level must start strictly below the one above it finishes. An overlap would
	## put two skies and two floors in the same band of world space.
	var layout := LevelLayout.build(GROUND_Y, BEDROCK_Y, _configs())
	for level in range(1, LevelLayout.DEEPEST_LEVEL):
		var here: Dictionary = layout[level]
		var below: Dictionary = layout[level + 1]
		if below.top_y <= here.bedrock_y:
			assert_true(false, "level %d starts at %.1f, at or above level %d's floor %.1f" % [
				level + 1, below.top_y, level, here.bedrock_y])
			return
		if here.ground_y >= here.bedrock_y:
			assert_true(false, "level %d ground %.1f is not above its own floor %.1f" % [
				level, here.ground_y, here.bedrock_y])
			return
	assert_true(true, "five levels stack in strict order with no overlap")


func test_surface_matches_mainscene_constants() -> void:
	_test_name = "surface_matches_constants"
	var layout := LevelLayout.build(GROUND_Y, BEDROCK_Y, _configs())
	assert_true(is_equal_approx(layout[1].ground_y, GROUND_Y) and is_equal_approx(layout[1].bedrock_y, BEDROCK_Y),
		"level 1 is the surface at ground %.1f / floor %.1f" % [GROUND_Y, BEDROCK_Y])


func test_level2_matches_the_shipped_arithmetic() -> void:
	_test_name = "level2_matches_shipped"
	## Level 2's depths are load-bearing for every existing save: the teleport pad, the
	## stairwell house and Francis's own dug cells are all anchored to them. This
	## reproduces the arithmetic MainScene used before the refactor, literally.
	var layout := LevelLayout.build(GROUND_Y, BEDROCK_Y, _configs())
	var expected_top := BEDROCK_Y + 20.0
	var expected_ground := expected_top + 450.0
	var expected_bedrock := expected_ground + (8 + 1) * 32.0 + 16.0 + 10.0
	if not is_equal_approx(layout[2].top_y, expected_top):
		assert_true(false, "L2 top %.1f, expected %.1f" % [layout[2].top_y, expected_top])
		return
	if not is_equal_approx(layout[2].ground_y, expected_ground):
		assert_true(false, "L2 ground %.1f, expected %.1f" % [layout[2].ground_y, expected_ground])
		return
	if not is_equal_approx(layout[2].bedrock_y, expected_bedrock):
		assert_true(false, "L2 floor %.1f, expected %.1f" % [layout[2].bedrock_y, expected_bedrock])
		return
	assert_true(true, "Level 2 sits exactly where it always has")


func test_level3_matches_the_shipped_arithmetic() -> void:
	_test_name = "level3_matches_shipped"
	## Car Town's street y is baked into the return portal, the racing gate landing and
	## the parked-car slots. It must not move.
	var layout := LevelLayout.build(GROUND_Y, BEDROCK_Y, _configs())
	var l2_bedrock: float = (BEDROCK_Y + 20.0) + 450.0 + (8 + 1) * 32.0 + 16.0 + 10.0
	var expected_top := l2_bedrock + 20.0
	var expected_ground := expected_top + 420.0
	if not is_equal_approx(layout[3].top_y, expected_top):
		assert_true(false, "L3 top %.1f, expected %.1f" % [layout[3].top_y, expected_top])
		return
	if not is_equal_approx(layout[3].ground_y, expected_ground):
		assert_true(false, "L3 street %.1f, expected %.1f" % [layout[3].ground_y, expected_ground])
		return
	assert_true(true, "Car Town's street stays exactly where it always has")


func test_level_at_resolves_every_level() -> void:
	_test_name = "level_at_resolves"
	## Standing on a level's own ground must report that level. This is what drives word
	## difficulty and the descent-discovery unlocks, so a wrong answer here silently
	## gives a six-year-old the wrong reading task.
	var layout := LevelLayout.build(GROUND_Y, BEDROCK_Y, _configs())
	for level in range(1, LevelLayout.DEEPEST_LEVEL + 1):
		var standing_y: float = layout[level].ground_y - 20.0
		var got := LevelLayout.level_at(standing_y, layout)
		if got != level:
			assert_true(false, "standing on level %d at y=%.1f reported level %d" % [
				level, standing_y, got])
			return
	assert_true(true, "standing on each of the five grounds reports that level")


func test_level_at_is_monotonic_in_depth() -> void:
	_test_name = "level_at_monotonic"
	## Descending must never report a SHALLOWER level than a moment ago. A
	## non-monotonic probe would flicker the level readout at a boundary and could
	## repeatedly re-fire arrival effects.
	var layout := LevelLayout.build(GROUND_Y, BEDROCK_Y, _configs())
	var deepest: float = layout[LevelLayout.DEEPEST_LEVEL].bedrock_y + 400.0
	var prev := LevelLayout.level_at(-400.0, layout)
	var y := -400.0
	while y < deepest:
		var curr := LevelLayout.level_at(y, layout)
		if curr < prev:
			assert_true(false, "level went backwards at y=%.1f: %d -> %d" % [y, prev, curr])
			return
		prev = curr
		y += 8.0
	assert_true(true, "level never decreases over the full descent, sampled every 8 px")


func test_level_at_clamps_above_and_below() -> void:
	_test_name = "level_at_clamps"
	var layout := LevelLayout.build(GROUND_Y, BEDROCK_Y, _configs())
	var high := LevelLayout.level_at(-5000.0, layout)
	var low := LevelLayout.level_at(layout[LevelLayout.DEEPEST_LEVEL].bedrock_y + 5000.0, layout)
	if high != 1:
		assert_true(false, "far above the world reported level %d, expected 1" % high)
		return
	if low != LevelLayout.DEEPEST_LEVEL:
		assert_true(false, "far below the world reported level %d, expected %d" % [
			low, LevelLayout.DEEPEST_LEVEL])
		return
	assert_true(true, "sky and void clamp to the first and last level")


func test_every_level_has_headroom() -> void:
	_test_name = "every_level_has_headroom"
	## A level whose sky band is shorter than the player can jump is a level he is
	## permanently crouched inside. 200 px is roughly three player heights.
	var layout := LevelLayout.build(GROUND_Y, BEDROCK_Y, _configs())
	for level in range(2, LevelLayout.DEEPEST_LEVEL + 1):
		var headroom: float = layout[level].ground_y - layout[level].top_y
		if headroom < 200.0:
			assert_true(false, "level %d has only %.0f px of headroom" % [level, headroom])
			return
	assert_true(true, "every level below the surface has at least 200 px of sky")


func test_descent_targets_land_inside_the_next_level() -> void:
	_test_name = "descent_targets_land_inside"
	## The shaft's stated destination must be a place the next level actually is. This
	## is the exact class of bug that left Level 3 unreachable: a descent that pointed
	## at a y the level below did not occupy.
	var layout := LevelLayout.build(GROUND_Y, BEDROCK_Y, _configs())
	for level in range(1, LevelLayout.DEEPEST_LEVEL):
		var target := LevelLayout.descent_target_y(layout, level)
		var landed := LevelLayout.level_at(target - 20.0, layout)
		if landed != level + 1:
			assert_true(false, "level %d's descent targets y=%.1f, which is level %d not %d" % [
				level, target, landed, level + 1])
			return
	assert_true(true, "all four descents land inside the level they name")


func test_deepest_level_has_no_descent() -> void:
	_test_name = "deepest_has_no_descent"
	var layout := LevelLayout.build(GROUND_Y, BEDROCK_Y, _configs())
	if LevelLayout.has_descent(LevelLayout.DEEPEST_LEVEL):
		assert_true(false, "the bottom of the world claims a way down")
		return
	for level in range(1, LevelLayout.DEEPEST_LEVEL):
		if not LevelLayout.has_descent(level):
			assert_true(false, "level %d has no way down, so the stack is unreachable past it" % level)
			return
	assert_true(true, "levels 1-4 descend, level 5 is the bottom")


func test_configs_cover_every_level() -> void:
	_test_name = "configs_cover_every_level"
	var configs := _configs()
	for level in range(1, LevelLayout.DEEPEST_LEVEL + 1):
		if level >= configs.size():
			assert_true(false, "no config for level %d" % level)
			return
		var cfg: Dictionary = configs[level]
		if not cfg.has("name") or not cfg.has("kind"):
			assert_true(false, "level %d config is missing name or kind" % level)
			return
		if int(cfg.get("level", -1)) != level:
			assert_true(false, "level %d config declares level %s" % [level, cfg.get("level", "none")])
			return
	assert_true(true, "every level has a named, kinded config")


func test_each_level_is_visually_distinct() -> void:
	_test_name = "levels_visually_distinct"
	## Five levels that all look the same are one level with a counter. Each sky must
	## be perceptibly different from every other.
	var configs := _configs()
	for a in range(2, LevelLayout.DEEPEST_LEVEL + 1):
		for b in range(a + 1, LevelLayout.DEEPEST_LEVEL + 1):
			var ca: Color = configs[a].get("sky_color", Color.BLACK)
			var cb: Color = configs[b].get("sky_color", Color.BLACK)
			var dist: float = absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
			if dist < 0.15:
				assert_true(false, "level %d and level %d skies are near-identical (%.3f apart)" % [
					a, b, dist])
				return
	assert_true(true, "every level below the surface has its own sky")


func test_every_level_has_a_display_name() -> void:
	_test_name = "display_names"
	## "Level 4" is a number, not a place. A six-year-old who has just climbed down two
	## shafts should be told where he arrived.
	var configs := _configs()
	var seen := {}
	for level in range(1, LevelLayout.DEEPEST_LEVEL + 1):
		var display: String = LevelLayout.display_name(level, configs)
		if display.is_empty():
			assert_true(false, "level %d has no display name" % level)
			return
		if seen.has(display):
			assert_true(false, "level %d reuses the display name %s" % [level, display])
			return
		seen[display] = true
	assert_true(true, "%d distinct display names: %s" % [seen.size(), ", ".join(seen.keys())])


func test_save_key_names_are_unchanged() -> void:
	_test_name = "save_key_names_unchanged"
	## `name` is the SAVE KEY PREFIX — every dug cell below the surface is stored as
	## "Level 2_chunk,gx,gy". Renaming a level to something friendlier would orphan
	## every hole Francis has ever dug down there. The pretty name is a separate field
	## for exactly this reason, and these two are the ones with saves in the wild.
	var configs := _configs()
	if String(configs[2].get("name", "")) != "Level 2":
		assert_true(false, "Level 2's save-key name changed to %s" % configs[2].get("name", ""))
		return
	if String(configs[3].get("name", "")) != "Level 3":
		assert_true(false, "Level 3's save-key name changed to %s" % configs[3].get("name", ""))
		return
	assert_true(true, "save-key names for the pre-existing levels are untouched")


func test_tints_do_not_overexpose() -> void:
	_test_name = "tints_do_not_overexpose"
	## The cavern tiles are tinted by MULTIPLICATION, so a multiplier that pushes the
	## tile's brightest pixel past 255 does not colour it, it clamps it to white. A grey
	## Moon was once attempted with a 2.96 blue multiplier and rendered as a near-white
	## band at (240, 255, 189). Hue comes from the RATIO between channels, not their size.
	##
	## THE TWO TILES HAVE DIFFERENT HEADROOM and this test used to apply one ceiling to
	## both. tile_cave_dirt's brightest pixel is 96, so it tolerates 2.6x; the surface
	## tile carries a lit lip at 124 and tolerates only 2.05x. A single ceiling is wrong
	## in one direction or the other: set it at the surface tile's limit and the Moon
	## cannot be made grey, set it at the body rock's and the lip blows out.
	var configs := _configs()
	var ceilings := {
		"cave_tint": LevelLayout.MAX_TINT_CHANNEL,
		"cave_surface_tint": LevelLayout.MAX_SURFACE_TINT_CHANNEL,
	}
	for level in range(2, LevelLayout.DEEPEST_LEVEL + 1):
		for key: String in ceilings:
			if not configs[level].has(key):
				continue
			var ceiling: float = float(ceilings[key])
			var c: Color = configs[level][key]
			for pair in [["r", c.r], ["g", c.g], ["b", c.b]]:
				if float(pair[1]) > ceiling:
					assert_true(false, "level %d %s.%s is %.2f, above its %.2f ceiling — it will blow out to white" % [
						level, key, pair[0], float(pair[1]), ceiling])
					return
	assert_true(true, "every level tint stays under its tile's overexposure ceiling (%.2f body, %.2f surface)" % [
		LevelLayout.MAX_TINT_CHANNEL, LevelLayout.MAX_SURFACE_TINT_CHANNEL])


func test_two_quest_words_per_level() -> void:
	_test_name = "two_quest_words_per_level"
	## The north star is learning to read, so every level owes the player exactly two
	## words to go and earn. They must be REAL bank words with recorded audio, or the
	## quest names something he cannot hear, and they must be distinct across the whole
	## world or the descent starts repeating itself.
	var configs := _configs()
	var bank_file := FileAccess.open("res://data/words.json", FileAccess.READ)
	if bank_file == null:
		assert_true(false, "word bank is unreadable")
		return
	var bank: Dictionary = JSON.parse_string(bank_file.get_as_text())
	var known := {}
	for entry in bank.get("words", []):
		known[String(entry.get("word", "")).to_lower()] = true
	var seen := {}
	for level in range(1, LevelLayout.DEEPEST_LEVEL + 1):
		var words: Array = LevelLayout.quest_words(level, configs)
		if words.size() != LevelLayout.QUESTS_PER_LEVEL:
			assert_true(false, "level %d has %d quest words, expected %d" % [
				level, words.size(), LevelLayout.QUESTS_PER_LEVEL])
			return
		for w in words:
			var key: String = String(w).to_lower()
			if not known.has(key):
				assert_true(false, "level %d quest word '%s' is not in the word bank" % [level, key])
				return
			if seen.has(key):
				assert_true(false, "quest word '%s' is used on more than one level" % key)
				return
			seen[key] = true
	assert_true(true, "%d levels x %d real, distinct quest words" % [
		LevelLayout.DEEPEST_LEVEL, LevelLayout.QUESTS_PER_LEVEL])


# --- Test helpers ---

func assert_true(condition: bool, message: String) -> void:
	if condition:
		_pass_count += 1
		print("  PASS: %s - %s" % [_test_name, message])
	else:
		_fail_count += 1
		print("  FAIL: %s - %s" % [_test_name, message])


func assert_eq(actual: Variant, expected: Variant, message: String) -> void:
	if actual == expected:
		_pass_count += 1
		print("  PASS: %s - %s" % [_test_name, message])
	else:
		_fail_count += 1
		print("  FAIL: %s - %s (got %s, expected %s)" % [_test_name, message, str(actual), str(expected)])
