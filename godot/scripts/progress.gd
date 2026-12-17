class_name TTProgress
extends RefCounted

# Save: ConfigFile user://progress.cfg, save_version 5.
# Version 5 (16 Dec 2026, trim to 33 doors / 165 levels): level ids
# L001-L165 are unchanged, but a v4 save can carry completed/stars/
# keys/best_times entries for removed L166-L216; those would inflate
# completed.size() past TOTAL_LEVELS=165 and falsely unlock
# Nightmare / TOWER MASTER / the celebration, and highest_unlocked
# can point past the last level. Safer to ignore v4 saves (fresh
# progress, never migrated) — the play-test wipe was already pending.
# Fix cycle 2 (16 Dec 2026): even a v5 file's id sets are filtered
# to shipped ids on load (see is_level_id below), a file with no
# save_version key at all is ignored, and nightmare.cfg/ghosts.cfg
# get the same filtering — counters can no longer be inflated by
# stale/duplicate ids.
# Fix cycle 3 (16 Dec 2026): bool save fields go through _as_bool
# (a corrupt non-bool value crashed load_progress via bool(...)),
# and save_version must be the exact int SAVE_VERSION (a float
# stamp like 5.5 truncated through int() and was honoured).
# Recheck fix round 1 (16 Dec 2026): numeric fields in _save go
# through _as_int/_as_float (a corrupt numeric save_features_patch
# value crashed _save before cfg.save, losing the whole patch),
# and ghost load/save guard seq/sample types (a corrupt ghosts.cfg
# crashed load_ghost and permanently blocked every save_ghost).
# Version 4: the Door-3 renumber (D7-1(d)) shifts every level id
# L015..L215 to L016..L216, so v3 saves are ignored (fresh progress),
# never migrated. Same rule as v2/v3, new version number only.
# Keys use stable level IDs, never array indices. highest_unlocked is monotonic.
# Version 2: the Run 2 redesign replaced every level ID/geometry, so a
# version mismatch returns fresh progress (the old file is left alone
# until the next save — downgrade-resurrection is documented, not fixed).
# Version 3: the Run 3 flatten + regeneration replaced every level
# ID/geometry again, so v2 saves are ignored (fresh progress), never
# migrated. Same rule as v2, new version number only.
#
# SHARED SAVE-FIELD CONTRACT (v1.0.5 Part B, see TTFeatures header):
# every lane's fields live in this ONE file, all with defaults, so a
# v1.0.4 save (old fields only) loads cleanly and no lane's save path
# wipes another lane's data. Every save path below writes ALL fields.
#   F1 stars/skins/bonus: stars_collected [], selected_skin "default",
#     bonus_completed [], bonus_highest 0 (bonus door locked).
#   U1 coins: coins_collected [] (ids "L016:0" = level id + coin index).
#   U4 keys + chapter deaths: keys_collected [] (ids "L017:0" = level
#     id + key index, 12 keys: 5+5+2 per chapter); chapter_deaths {}
#     (chapter id string -> int, B2 option (a)).
#   U5 speedrun + end screens: speedrun_best {} (chapter "1"/"2"/"3"
#     -> best seconds, float), credits_seen false (M7 shown once),
#     celebration_seen "" (M9: "" / "stars" / "keys" — which trigger
#     was already celebrated, so each fires once).
#   F3 achievements/stats/ghost: deaths 0, total_time 0.0,
#     best_times {}, achievements_unlocked [], best_improved_count 0,
#     ghost_visible true; ghosts live in a SEPARATE user://ghosts.cfg.
#   Daily / nightmare lanes: daily_best {}, nightmare_cleared false.
# A v1.0.4 save file on disk keeps working: load_progress() fills
# every new field from its default.

const PATH := "user://progress.cfg"
const GHOST_PATH := "user://ghosts.cfg"
const SAVE_VERSION := 5
# Lane F3 ghost bounds: at most 12 levels, 600 samples each (10 Hz,
# 60 s). The game recorder already caps at 600; save_ghost enforces
# it too, so a direct caller can never bloat ghosts.cfg.
const MAX_GHOST_LEVELS := 12
const TOTAL_BONUS_LEVELS := 5  # bonus door stages B001..B005


# Fix cycle 2 (16 Dec 2026, skeptic MED1/LOW7): every id set read
# from disk is filtered to ids that exist in the shipped game and
# deduped, so stale (removed L166-L216), duplicated, or invented
# ids can never inflate a .size() past its real maximum and
# falsely unlock Nightmare / TOWER MASTER / the celebration /
# NIGHTMARE SLAYER. Legit ids pass untouched: completed,
# best_times, ghosts and nightmare hold L001-L165; stars also
# hold bonus B001-B005; bonus_completed holds B001-B005 only;
# coins/keys hold "Lxxx:<index>".
static func is_level_id(id: String) -> bool:
	return _is_numbered_id(id, "L", TTFeatures.TOTAL_LEVELS)


static func is_bonus_id(id: String) -> bool:
	return _is_numbered_id(id, "B", TOTAL_BONUS_LEVELS)


static func _is_numbered_id(id: String, prefix: String, total: int) -> bool:
	if id.length() != 4 or not id.begins_with(prefix):
		return false
	var digits := id.substr(1)
	if not digits.is_valid_int():
		return false
	var n := int(digits)
	return n >= 1 and n <= total and id == prefix + "%03d" % n


static func _filter_id_set(raw: Variant, allow_level: bool,
		allow_bonus: bool) -> Array:
	var out: Array = []
	if raw is Array:
		for id in raw:
			var s := str(id)
			if ((allow_level and is_level_id(s))
					or (allow_bonus and is_bonus_id(s))) \
					and not out.has(s):
				out.append(s)
	return out


# Coins/keys: "L017:0" (level id + pickup index, canonical form
# exactly as collect_coin/collect_key write it).
static func _filter_pickup_ids(raw: Variant) -> Array:
	var out: Array = []
	if raw is Array:
		for id in raw:
			var s := str(id)
			var parts := s.split(":")
			if parts.size() == 2 and is_level_id(parts[0]) \
					and parts[1].is_valid_int() \
					and int(parts[1]) >= 0 \
					and s == parts[0] + ":" + str(int(parts[1])) \
					and not out.has(s):
				out.append(s)
	return out


static func _as_dict(raw: Variant) -> Dictionary:
	return raw if raw is Dictionary else {}


static func _as_int(raw: Variant, fallback: int) -> int:
	return int(raw) if (raw is int or raw is float) else fallback


static func _as_float(raw: Variant, fallback: float) -> float:
	return float(raw) if (raw is int or raw is float) else fallback


# Only a real bool counts: bool("false") / bool([1]) / bool({})
# script-error (no such constructor) and used to kill the whole
# load. Anything else (string/int/array/dict/null) is false; a
# missing key still gets its get_value default, which is a real
# bool, so legit defaults (ghost_visible true) are preserved.
static func _as_bool(raw: Variant) -> bool:
	return raw if raw is bool else false


static func load_progress() -> Dictionary:
	var data := {"save_version": SAVE_VERSION, "highest_unlocked": 0, "completed": [],
		"stars_collected": [], "skins_owned": [], "selected_skin": "default",
		"bonus_completed": [], "bonus_highest": 0, "coins_collected": [],
		"keys_collected": [], "chapter_deaths": {},
		"deaths": 0, "total_time": 0.0, "best_times": {},
		"achievements_unlocked": [], "best_improved_count": 0,
		"ghost_visible": true, "daily_best": {}, "nightmare_unlocked": false,
		"nightmare_cleared": false, "speedrun_best": {}, "credits_seen": false,
		"celebration_seen": ""}
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return data
	# A missing save_version key is NOT a v5 file (every v5 save
	# writes it), so it is ignored like any other mismatch —
	# defaulting it to SAVE_VERSION let an unversioned file with
	# stale/duplicated ids inflate the counters (LOW7).
	# Exact int stamp only: a float 5.5 truncated through int()
	# and was honoured as v5 (cycle 3); bool/string/float stamps
	# are all mismatches. The game only ever writes int 5.
	var ver: Variant = cfg.get_value("progress", "save_version", -1)
	if not (ver is int) or ver != SAVE_VERSION:
		return data
	data["highest_unlocked"] = clampi(
		_as_int(cfg.get_value("progress", "highest_unlocked", 0), 0),
		0, TTFeatures.TOTAL_LEVELS - 1)
	data["completed"] = _filter_id_set(
		cfg.get_value("progress", "completed", []), true, false)
	data["stars_collected"] = _filter_id_set(
		cfg.get_value("progress", "stars_collected", []), true, true)
	data["coins_collected"] = _filter_pickup_ids(
		cfg.get_value("progress", "coins_collected", []))
	data["keys_collected"] = _filter_pickup_ids(
		cfg.get_value("progress", "keys_collected", []))
	var cdeaths: Dictionary = {}
	var raw_cdeaths := _as_dict(cfg.get_value("progress", "chapter_deaths", {}))
	for k in raw_cdeaths.keys():
		if str(k) in ["1", "2", "3"]:
			cdeaths[str(k)] = maxi(0, _as_int(raw_cdeaths[k], 0))
	data["chapter_deaths"] = cdeaths
	data["selected_skin"] = str(cfg.get_value("progress", "selected_skin", "default"))
	var skins: Array = []
	var raw_skins: Variant = cfg.get_value("progress", "skins_owned", [])
	if raw_skins is Array:
		for id in raw_skins:
			if not skins.has(str(id)):
				skins.append(str(id))
	data["skins_owned"] = skins
	data["bonus_completed"] = _filter_id_set(
		cfg.get_value("progress", "bonus_completed", []), false, true)
	data["bonus_highest"] = clampi(
		_as_int(cfg.get_value("progress", "bonus_highest", 0), 0),
		0, TOTAL_BONUS_LEVELS - 1)
	data["deaths"] = maxi(0, _as_int(cfg.get_value("progress", "deaths", 0), 0))
	data["total_time"] = maxf(0.0,
		_as_float(cfg.get_value("progress", "total_time", 0.0), 0.0))
	var best: Dictionary = {}
	var raw_best := _as_dict(cfg.get_value("progress", "best_times", {}))
	for k in raw_best.keys():
		if is_level_id(str(k)):
			best[str(k)] = _as_float(raw_best[k], 0.0)
	data["best_times"] = best
	var ach: Array = []
	var raw_ach: Variant = cfg.get_value("progress", "achievements_unlocked", [])
	if raw_ach is Array:
		for id in raw_ach:
			if not ach.has(str(id)):
				ach.append(str(id))
	data["achievements_unlocked"] = ach
	data["best_improved_count"] = maxi(0,
		_as_int(cfg.get_value("progress", "best_improved_count", 0), 0))
	data["ghost_visible"] = _as_bool(cfg.get_value("progress", "ghost_visible", true))
	var daily: Dictionary = {}
	var raw_daily := _as_dict(cfg.get_value("progress", "daily_best", {}))
	for k in raw_daily.keys():
		daily[str(k)] = raw_daily[k]
	data["daily_best"] = daily
	data["nightmare_unlocked"] = _as_bool(cfg.get_value("progress", "nightmare_unlocked", false))
	data["nightmare_cleared"] = _as_bool(cfg.get_value("progress", "nightmare_cleared", false))
	# Lane U5: speedrun bests per chapter (N8 key format: chapter
	# number as string, "1"/"2"/"3") + end-screen one-shot flags.
	# A v1.0.4 save has none of these keys: defaults above apply.
	var sr_best: Dictionary = {}
	var raw_sr := _as_dict(cfg.get_value("progress", "speedrun_best", {}))
	for k in raw_sr.keys():
		if str(k) in ["1", "2", "3"]:
			sr_best[str(k)] = _as_float(raw_sr[k], 0.0)
	data["speedrun_best"] = sr_best
	data["credits_seen"] = _as_bool(cfg.get_value("progress", "credits_seen", false))
	data["celebration_seen"] = str(cfg.get_value("progress", "celebration_seen", ""))
	return data


static func _save(data: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "save_version", SAVE_VERSION)
	# Numeric scalars go through _as_int/_as_float, mirroring
	# _as_bool below: int([1]) / int({}) / float([1]) script-error
	# and used to abort _save before cfg.save (a corrupt numeric
	# save_features_patch value lost the whole patch). Legit
	# int/float values pass through exactly; anything else falls
	# back to 0, the same fallback load_progress uses.
	cfg.set_value("progress", "highest_unlocked", _as_int(data.get("highest_unlocked", 0), 0))
	cfg.set_value("progress", "completed", data["completed"])
	cfg.set_value("progress", "stars_collected", data["stars_collected"])
	cfg.set_value("progress", "coins_collected", data.get("coins_collected", []))
	cfg.set_value("progress", "keys_collected", data.get("keys_collected", []))
	cfg.set_value("progress", "chapter_deaths", data.get("chapter_deaths", {}))
	cfg.set_value("progress", "skins_owned", data.get("skins_owned", []))
	cfg.set_value("progress", "selected_skin", str(data["selected_skin"]))
	cfg.set_value("progress", "bonus_completed", data["bonus_completed"])
	cfg.set_value("progress", "bonus_highest", _as_int(data.get("bonus_highest", 0), 0))
	cfg.set_value("progress", "deaths", _as_int(data.get("deaths", 0), 0))
	cfg.set_value("progress", "total_time", _as_float(data.get("total_time", 0.0), 0.0))
	cfg.set_value("progress", "best_times", data["best_times"])
	cfg.set_value("progress", "achievements_unlocked", data["achievements_unlocked"])
	cfg.set_value("progress", "best_improved_count", _as_int(data.get("best_improved_count", 0), 0))
	cfg.set_value("progress", "ghost_visible", _as_bool(data["ghost_visible"]))
	cfg.set_value("progress", "daily_best", data["daily_best"])
	cfg.set_value("progress", "nightmare_unlocked", _as_bool(data.get("nightmare_unlocked", false)))
	cfg.set_value("progress", "nightmare_cleared", _as_bool(data["nightmare_cleared"]))
	# Lane U5: written by every save path like all other fields.
	cfg.set_value("progress", "speedrun_best", data.get("speedrun_best", {}))
	cfg.set_value("progress", "credits_seen", _as_bool(data.get("credits_seen", false)))
	cfg.set_value("progress", "celebration_seen", str(data.get("celebration_seen", "")))
	cfg.save(PATH)


static func complete_level(level_id: String, level_index: int, total: int) -> void:
	if total <= 0:
		return
	var data := load_progress()
	var done: Array = data["completed"]
	if not done.has(level_id):
		done.append(level_id)
	data["highest_unlocked"] = maxi(int(data["highest_unlocked"]), mini(level_index + 1, total - 1))
	_save(data)


# Skip: advance highest_unlocked monotonically (same cap as
# complete_level) WITHOUT appending to `completed`. No-op on the last
# stage, and no-op when the next stage is already unlocked.
static func unlock_level(level_index: int, total: int) -> void:
	if total <= 0:
		return
	if level_index >= total - 1:
		return
	var data := load_progress()
	var next := mini(level_index + 1, total - 1)
	if next <= int(data["highest_unlocked"]):
		return
	data["highest_unlocked"] = next
	_save(data)


# --- Lane F1: stars, skins, bonus door -------------------------------

static func collect_star(level_id: String) -> void:
	var data := load_progress()
	var stars: Array = data["stars_collected"]
	if stars.has(level_id):
		return
	stars.append(level_id)
	_save(data)


# Lane U1: collect one coin ("L016:0" = level id + coin index).
# Idempotent; a collected coin never respawns (game.gd hides it on
# rebuild from this list).
static func collect_coin(coin_id: String) -> void:
	var data := load_progress()
	var coins: Array = data["coins_collected"]
	if coins.has(coin_id):
		return
	coins.append(coin_id)
	_save(data)


# Lane U4: collect one key ("L017:0" = level id + key index).
# Idempotent; a collected key never respawns (game.gd hides it on
# rebuild from this list).
static func collect_key(key_id: String) -> void:
	var data := load_progress()
	var keys: Array = data["keys_collected"]
	if keys.has(key_id):
		return
	keys.append(key_id)
	_save(data)


static func set_skin(skin_id: String) -> void:
	var data := load_progress()
	data["selected_skin"] = TTSkins.skin_by_id(skin_id)["id"]
	_save(data)


static func complete_bonus_level(level_id: String, level_index: int, total: int) -> void:
	if total <= 0:
		return
	var data := load_progress()
	var done: Array = data["bonus_completed"]
	if not done.has(level_id):
		done.append(level_id)
	data["bonus_highest"] = maxi(int(data["bonus_highest"]), mini(level_index + 1, total - 1))
	_save(data)


static func unlock_bonus_level(level_index: int, total: int) -> void:
	if total <= 0:
		return
	if level_index >= total - 1:
		return
	var data := load_progress()
	var next := mini(level_index + 1, total - 1)
	if next <= int(data["bonus_highest"]):
		return
	data["bonus_highest"] = next
	_save(data)


# --- Lane F3: deaths, play time, best times, ghosts, achievements ---

# Append every newly-met achievement to the save. Shared by
# record_death / record_level_win / check_achievements so all three
# unlock through the same path. level_ids [] skips the door checks.
static func _unlock_new(data: Dictionary, level_ids: Array, today_override: String = "") -> Array:
	var newly := TTFeatures.evaluate(data, level_ids, today_override)
	if newly.is_empty():
		return newly
	var unlocked: Array = data["achievements_unlocked"]
	for a in newly:
		if not unlocked.has(a):
			unlocked.append(a)
	data["achievements_unlocked"] = unlocked
	return newly


# Re-evaluate every achievement against the current save and persist
# any newly met ones. Other lanes call this after they change stars,
# daily_best or nightmare_cleared. Returns newly unlocked IDs.
static func check_achievements(level_ids: Array = [], today_override: String = "") -> Array:
	var data := load_progress()
	var newly := _unlock_new(data, level_ids, today_override)
	_save(data)
	return newly


# Merge the given feature keys into the save (other lanes / tests
# use this to set stars, daily_best or nightmare_cleared without
# touching progress). Unknown keys are ignored.
static func save_features_patch(patch: Dictionary) -> void:
	var data := load_progress()
	var allowed: Array = ["stars_collected", "coins_collected", "keys_collected",
		"chapter_deaths", "skins_owned", "selected_skin",
		"bonus_completed", "bonus_highest", "daily_best", "nightmare_unlocked",
		"nightmare_cleared", "deaths", "total_time", "best_times",
		"achievements_unlocked", "best_improved_count", "ghost_visible"]
	# Lane U5: appended AFTER the literal (not edited into it) so
	# this never conflicts with the U1/U4 allowlist edits above.
	allowed.append_array(["speedrun_best", "credits_seen", "celebration_seen"])
	for k in patch.keys():
		if allowed.has(str(k)):
			data[str(k)] = patch[k]
	_save(data)


# One death. Returns the achievement IDs unlocked by this death
# (deaths_100 at 100, deaths_500 at 500; usually []).
# Lane U4: optional `chapter` (1/2/3, from TTFeatures) also counts
# the death under chapter_deaths[str(chapter)] for the M8
# chapter-complete screen; default -1 counts the global total only
# (daily/bonus runs pass no chapter).
static func record_death(chapter: int = -1) -> Array:
	var data := load_progress()
	data["deaths"] = int(data["deaths"]) + 1
	if chapter >= 1:
		var cdeaths: Dictionary = data.get("chapter_deaths", {})
		cdeaths[str(chapter)] = int(cdeaths.get(str(chapter), 0)) + 1
		data["chapter_deaths"] = cdeaths
	var newly := _unlock_new(data, [])
	_save(data)
	return newly


static func add_play_time(seconds: float) -> void:
	if seconds <= 0.0:
		return
	var data := load_progress()
	data["total_time"] = float(data["total_time"]) + seconds
	_save(data)


static func set_ghost_visible(v: bool) -> void:
	var data := load_progress()
	data["ghost_visible"] = v
	_save(data)


# Best time + ghost (only the fastest run is kept) + achievement
# check. Called AFTER complete_level so door achievements see the
# win. First completion saves the ghost (fastest so far); a later
# faster run overwrites it and counts as beating a previous best.
static func record_level_win(level_id: String, attempt_time: float, ghost_rec: Array, level_ids: Array) -> void:
	var data := load_progress()
	var best_times: Dictionary = data["best_times"]
	var prev := float(best_times.get(level_id, -1.0))
	var is_first := prev < 0.0
	var improved := false
	if attempt_time > 0.0:
		if is_first:
			best_times[level_id] = attempt_time
		elif attempt_time < prev:
			best_times[level_id] = attempt_time
			data["best_improved_count"] = int(data["best_improved_count"]) + 1
			improved = true
	data["best_times"] = best_times
	if is_first or improved:
		save_ghost(level_id, ghost_rec)
	_unlock_new(data, level_ids)
	_save(data)


# Ghosts live in a separate file so the (large) sample arrays never
# bloat progress.cfg. Samples are Vector3(x, y, facing), recorded at
# 10 Hz by game.gd; stored as plain [x, y, z] triples (ConfigFile
# round-trips plain arrays most reliably). ghosts_meta holds a
# whole-second save timestamp per level; ghosts_seq holds a monotonic
# save-order counter per level and is the SOLE prune order (Lane 3b:
# timestamps are coarse and the clock is non-monotonic, so they
# cannot order saves at all).
# One ghost sample as a plain [x, y, z] triple, or [] when the
# sample is corrupt. Only real numbers count: float([]) /
# float({}) / float("x") script-error and used to crash ghost
# load/save. Legit samples (Vector3 from the recorder, [x, y, z]
# triples from disk) pass through with the same rounding/sign
# normalisation save_ghost always applied.
static func _ghost_triple(s: Variant) -> Array:
	if s is Vector3:
		return [int(round(s.x)), int(round(s.y)),
			1 if s.z >= 0.0 else -1]
	if s is Array and (s as Array).size() >= 3 \
			and (s[0] is int or s[0] is float) \
			and (s[1] is int or s[1] is float) \
			and (s[2] is int or s[2] is float):
		return [int(round(float(s[0]))), int(round(float(s[1]))),
			1 if float(s[2]) >= 0.0 else -1]
	return []


# A stored ghost entry filtered to its valid samples; a corrupt
# container (bool/string/int/dict) or all-corrupt samples -> [].
static func _ghost_samples(raw: Variant) -> Array:
	var out: Array = []
	if raw is Array:
		for s in raw:
			var t := _ghost_triple(s)
			if not t.is_empty():
				out.append(t)
	return out


static func load_ghost(level_id: String) -> Array:
	# Stale ghosts for removed levels never load (MED1 class).
	if not is_level_id(level_id):
		return []
	var cfg := ConfigFile.new()
	if cfg.load(GHOST_PATH) != OK:
		return []
	var out: Array = []
	for t in _ghost_samples(cfg.get_value("ghosts", level_id, [])):
		out.append(Vector3(float(t[0]), float(t[1]), float(t[2])))
	return out


static func save_ghost(level_id: String, samples: Array) -> void:
	if not is_level_id(level_id):
		return
	var cfg := ConfigFile.new()
	cfg.load(GHOST_PATH)
	# Drop stale entries for removed levels so they can never
	# count toward GHOSTS SAVED or crowd out real ghosts in the
	# MAX_GHOST_LEVELS prune below (MED1 class).
	for section in ["ghosts", "ghosts_meta", "ghosts_seq"]:
		if cfg.has_section(section):
			for k in cfg.get_section_keys(section):
				if not is_level_id(str(k)):
					cfg.erase_section_key(section, k)
	# Self-heal corrupt entries (recheck fix round 1): a corrupt
	# container/sample/seq used to crash load_ghost and block
	# every save_ghost before cfg.save, so ghosts stayed broken
	# until the file was deleted by hand. Existing entries are
	# rewritten filtered (legit triples unchanged); an entry with
	# no valid sample is erased with its meta/seq, so this save
	# overwrites the file clean.
	if cfg.has_section("ghosts"):
		for k in cfg.get_section_keys("ghosts"):
			var kept := _ghost_samples(cfg.get_value("ghosts", k, []))
			if kept.is_empty():
				cfg.erase_section_key("ghosts", k)
				cfg.erase_section_key("ghosts_meta", k)
				cfg.erase_section_key("ghosts_seq", k)
			else:
				cfg.set_value("ghosts", k, kept)
	var plain: Array = []
	var n := mini(samples.size(), TTGhost.MAX_SAMPLES)
	for i in range(n):
		var t := _ghost_triple(samples[i])
		if not t.is_empty():
			plain.append(t)
	cfg.set_value("ghosts", level_id, plain)
	cfg.set_value("ghosts_meta", level_id, Time.get_unix_time_from_system())
	# Monotonic save-order sequence (Lane 3b fix): ghosts_meta
	# timestamps are whole seconds AND the clock is not monotonic
	# (observed in-sandbox: a just-saved ghost stamped 1795148936
	# while older entries held 1795150000), so timestamps cannot
	# order saves at all — the old time-only sort kept the OLDEST
	# 12 ghosts and erased the newest one. Every save gets a
	# strictly increasing seq in ghosts_seq, and the prune sorts on
	# seq ALONE: the 12 most recently SAVED ghosts survive, whatever
	# the clock does. Legacy files have no ghosts_seq section: their
	# entries get seqs in stored key order (never wiped, never
	# reordered), then saving continues as normal. A re-save of an
	# existing ghost bumps it to the newest seq.
	var seqs: Dictionary = {}
	var max_seq := 0
	if cfg.has_section("ghosts_seq"):
		for k in cfg.get_section_keys("ghosts_seq"):
			# _as_int, not int(): a corrupt seq ([1], {}, "x")
			# script-errored here and blocked every save.
			seqs[str(k)] = _as_int(cfg.get_value("ghosts_seq", k, 0), 0)
			max_seq = maxi(max_seq, int(seqs[str(k)]))
	var is_resave := seqs.has(level_id)
	if cfg.has_section("ghosts"):
		for k in cfg.get_section_keys("ghosts"):
			if not seqs.has(str(k)):
				max_seq += 1
				seqs[str(k)] = max_seq
	if is_resave:
		max_seq += 1
		seqs[level_id] = max_seq
	for k in seqs.keys():
		cfg.set_value("ghosts_seq", str(k), int(seqs[k]))
	if cfg.has_section("ghosts"):
		var keys: Array = []
		for k in cfg.get_section_keys("ghosts"):
			keys.append(str(k))
		if keys.size() > MAX_GHOST_LEVELS:
			keys.sort_custom(func(a, b): return int(seqs[a]) < int(seqs[b]))
			for k in keys.slice(0, keys.size() - MAX_GHOST_LEVELS):
				cfg.erase_section_key("ghosts", k)
				cfg.erase_section_key("ghosts_meta", k)
				cfg.erase_section_key("ghosts_seq", k)
	cfg.save(GHOST_PATH)


static func ghost_count() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(GHOST_PATH) != OK:
		return 0
	var count := 0
	if cfg.has_section("ghosts"):
		for k in cfg.get_section_keys("ghosts"):
			if is_level_id(str(k)) and not _ghost_samples(
					cfg.get_value("ghosts", k, [])).is_empty():
				count += 1
	return count


# --- Lane U5: speedrun bests (M4) + end-screen one-shots (M7/M9) ---
# speedrun_best keys are chapter numbers as strings ("1"/"2"/"3",
# GATE-AMENDMENT-1 N8). The chapter->door mapping lives with U4's
# chapter API; these helpers only store/return by chapter number
# and never derive a chapter themselves.

# Best speedrun time for a chapter, or -1.0 when none is saved.
static func speedrun_best_for(chapter: int) -> float:
	var data := load_progress()
	var best: Dictionary = data.get("speedrun_best", {})
	return float(best.get(str(chapter), -1.0))


# Record a finished speedrun. Keeps the FASTER time only. Returns
# true when the run is a new best (first run, or faster than the
# saved best) and false when it is slower (nothing is overwritten).
# Non-positive times are ignored (a run that never started).
static func record_speedrun_best(chapter: int, seconds: float) -> bool:
	if seconds <= 0.0:
		return false
	var data := load_progress()
	var best: Dictionary = data.get("speedrun_best", {})
	var prev := float(best.get(str(chapter), -1.0))
	if prev > 0.0 and seconds >= prev:
		return false
	best[str(chapter)] = seconds
	data["speedrun_best"] = best
	_save(data)
	return true


# M7 credits: mark the end-credits screen as shown (one-shot — the
# map only offers credits while credits_seen is false).
static func mark_credits_seen() -> void:
	var data := load_progress()
	if bool(data.get("credits_seen", false)):
		return
	data["credits_seen"] = true
	_save(data)


# M9 celebration: mark WHICH trigger was celebrated ("" / "stars" /
# "keys"). Each trigger fires once; a later different trigger (e.g.
# keys after stars) still fires, because the stored value differs.
static func mark_celebration_seen(kind: String) -> void:
	var data := load_progress()
	if str(data.get("celebration_seen", "")) == kind:
		return
	data["celebration_seen"] = kind
	_save(data)
