extends Node
## REDLINE // 1989, top-down prototype. Builds the pixel-true view and a floor, places every
## object the level names, and runs the loop: one hit kills, restart is instant (R), the floor
## is clear when every enemy is dead.
##
## Pixel-true view: the world is drawn into a SubViewport at a low resolution and shown
## `view_scale` times larger, so rotated sprites land on the same pixel grid as everything else.

const Controls = preload("res://scripts/controls.gd")
const Sfx = preload("res://scripts/sfx.gd")
const Level = preload("res://scripts/level.gd")
const Player = preload("res://scripts/actors/player.gd")
const Enemy = preload("res://scripts/actors/enemy.gd")
const Pickup = preload("res://scripts/world/pickup.gd")
const Glass = preload("res://scripts/world/glass.gd")
const Door = preload("res://scripts/world/door.gd")
const Furniture = preload("res://scripts/world/furniture.gd")
const Decals = preload("res://scripts/world/decals.gd")
const Outlines = preload("res://scripts/world/outlines.gd")
const Table = preload("res://scripts/weapons/table.gd")
const CharArt = preload("res://scripts/art/char_art.gd")
const Fx = preload("res://scripts/fx.gd")
const Hit = preload("res://scripts/core/hit.gd")
const Score = preload("res://scripts/core/score.gd")
const GradeScreen = preload("res://scripts/ui/grade_screen.gd")
const Perf = preload("res://scripts/ui/perf.gd")

## The view's short side aims for this many art px; the scale is the whole number that comes closest.
## CLOSE (Paul, 2026-11-28): about 9 tiles high, characters read better on phones (1080p x4 = 480x270,
## 1440p x5 = 512x288). WIDE: the earlier 20x11 tiles (16:9 desktops 640x360), kept to compare (?zoom=wide).
const SHORT_CLOSE := 288
const SHORT_WIDE := 330
const SHORT_TARGET := SHORT_CLOSE
static var short_target := SHORT_TARGET
const BORDER := Color("0d0709")
const LEAD := 40.0
const LOOK_FAR := 150.0
const CAM_RATE := 10.0
const NOISE_DRAWS := 4 # a shot alerts only the nearest few in earshot
const NOISE_SCATTER := 40.0 # each to a spot this far round the sound, not the exact pixel

var controls
var sfx
var container: SubViewportContainer
var view: SubViewport
var world: Node2D
var map: TileMapLayer
var grid: AStarGrid2D
var player
var camera: Camera2D
var fx
var decals
var hud: Label
var view_scale := 1
var floor_seed := 1989
var level_text := Level.club()
var rng := RandomNumberGenerator.new()
var noises: Array = []
var kills := 0
var score
var floor_time := 0.0
var grade_screen
var state := "play" # play | dead | clear
var _state_t := 0.0
var restart_usec := 0


static func scale_for(size: Vector2i, target := -1) -> int:
	return maxi(1, roundi(float(mini(size.x, size.y)) / (short_target if target < 0 else target)))


## Options from the web address (?zoom=wide&fps=1&stress=1) or the command line (-- zoom=wide fps=1).
static func options() -> Dictionary:
	var out := {}
	var args: Array = OS.get_cmdline_user_args()
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String and q.length() > 1:
			args += Array(q.substr(1).split("&"))
	for a in args:
		var kv: PackedStringArray = str(a).split("=")
		out[kv[0]] = kv[1] if kv.size() > 1 else "1"
	return out


var opts := {}
var started := false # false until the first touch, click or key: the floor waits behind "tap to start"
var start_label: Label
var perf # the ?fps=1 overlay


func _ready() -> void:
	opts = options()
	short_target = SHORT_WIDE if opts.get("zoom", "") == "wide" else SHORT_TARGET
	RenderingServer.set_default_clear_color(BORDER)
	Sfx.warm()
	sfx = Sfx.new()
	add_child(sfx)
	var layer := CanvasLayer.new()
	add_child(layer)
	container = SubViewportContainer.new()
	container.stretch = true
	container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(container)
	view = SubViewport.new()
	view.snap_2d_transforms_to_pixel = true
	view.snap_2d_vertices_to_pixel = true
	view.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	view.handle_input_locally = false
	container.add_child(view)
	world = Node2D.new()
	world.y_sort_enabled = false
	view.add_child(world)
	var ui := CanvasLayer.new()
	ui.layer = 5
	add_child(ui)
	hud = Label.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 22)
	hud.add_theme_color_override("font_color", Color("f6ede4"))
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 6)
	ui.add_child(hud)
	grade_screen = GradeScreen.new()
	grade_screen.visible = false
	ui.add_child(grade_screen)
	start_label = Label.new()
	start_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	start_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	start_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	start_label.add_theme_font_size_override("font_size", 34)
	start_label.add_theme_color_override("font_color", Color("f6ede4"))
	start_label.add_theme_color_override("font_outline_color", Color("ff2e88"))
	start_label.add_theme_constant_override("outline_size", 10)
	start_label.visible = false
	ui.add_child(start_label)
	if opts.has("fps"):
		perf = Perf.new()
		perf.main = self
		ui.add_child(perf)
	controls = Controls.new()
	add_child(controls)
	controls.aim_origin = func() -> Vector2: return to_window(player.global_position) if is_instance_valid(player) else Vector2.ZERO
	var music := AudioStreamPlayer.new()
	music.stream = Sfx.music()
	music.volume_db = -16.0
	add_child(music)
	music.play()
	get_viewport().size_changed.connect(_fit)
	_fit()
	build(level_text)


## Builds (or rebuilds, on restart) the floor from scratch: same text, same seed, same floor.
func build(text: String) -> void:
	var t0 := Time.get_ticks_usec()
	level_text = text
	for c in world.get_children():
		world.remove_child(c)
		c.queue_free()
	rng.seed = floor_seed
	seed(floor_seed)
	noises.clear()
	kills = 0
	score = Score.new()
	floor_time = 0.0
	state = "play"
	if grade_screen:
		grade_screen.visible = false
	var info := Level.build(text)
	map = info.map
	grid = info.grid
	world.add_child(map)
	var outlines := Outlines.new()
	outlines.setup(info.cells)
	world.add_child(outlines)
	decals = Decals.new()
	world.add_child(decals)
	for t in info.things:
		spawn(t.what, t.pos, (info.start - t.pos).normalized())
	player = Player.new()
	player.setup_player(self, controls)
	player.position = info.start
	world.add_child(player)
	controls.player = player
	camera = Camera2D.new()
	camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
	camera.position = player.position
	world.add_child(camera)
	camera.make_current()
	fx = Fx.new()
	world.add_child(fx)
	restart_usec = Time.get_ticks_usec() - t0
	if opts.has("stress"):
		stress()
	# The first floor waits for the player: on a phone the game would otherwise start while the page
	# is still in their pocket, and browsers keep audio locked until the first touch anyway.
	if not started and not controls.override:
		state = "ready"
		world.process_mode = Node.PROCESS_MODE_DISABLED
		start_label.text = "TAP TO START" if controls.touch_mode or DisplayServer.is_touchscreen_available() else "CLICK OR PRESS A KEY"
		start_label.visible = true
	else:
		world.process_mode = Node.PROCESS_MODE_INHERIT
	_update_hud()


## The worst case for frame rate (?stress=1): STRESS_BODIES corpses thrown across the lobby and the
## dancefloor, and the blood layer filled to its cap.
const STRESS_BODIES := 40


func stress() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 7
	for i in STRESS_BODIES:
		var at := Vector2(r.randf_range(2.0, 19.0), r.randf_range(10.5, 15.5)) * Level.TILE
		var e: Node = spawn("guard", at, Vector2.RIGHT)
		e.take_hit(Hit.make("shot", Vector2.RIGHT.rotated(r.randf() * TAU), r.randf_range(150.0, 400.0), null, "player"))
	while decals.blobs.size() < decals.MAX:
		decals.splat(Vector2(r.randf_range(2.0, 19.0), r.randf_range(8.0, 16.0)) * Level.TILE, Vector2.RIGHT.rotated(r.randf() * TAU), 1.5, r)


## Places one object the level (or a test) names at `pos`; returns it.
func spawn(what: String, pos: Vector2, facing := Vector2.RIGHT) -> Node:
	var n: Node
	match what:
		"guard", "gunman", "infected", "runner", "bloater", "riot":
			n = Enemy.new()
			n.setup_enemy(self, what, facing)
			n.position = pos
			world.add_child(n)
		"pipe", "bat", "pistol", "shotgun":
			n = drop(what, Table.full_ammo(what), pos)
		"glass_h", "glass_v":
			n = Glass.new()
			n.setup(self, what == "glass_v")
			n.position = pos
			world.add_child(n)
		"door_h", "door_v":
			n = Door.new()
			var vertical := what == "door_v"
			n.setup(self, PI / 2.0 if vertical else 0.0)
			n.position = pos + (Vector2(0, -Level.TILE / 2.0) if vertical else Vector2(-Level.TILE / 2.0, 0))
			world.add_child(n)
			n.attach_hinge()
		"table", "stool":
			n = Furniture.new()
			n.setup(what)
			n.position = pos
			world.add_child(n)
	return n


func enemies() -> Array:
	return get_tree().get_nodes_in_group("actors").filter(func(a): return a.team == "enemy" and not a.dead and not a.is_queued_for_deletion())


# ---------------------------------------------------------------- services for the objects

func drop(weapon: String, ammo: int, pos: Vector2, angle := 0.0) -> Node:
	var pk := Pickup.new()
	pk.setup(weapon, ammo, angle)
	pk.position = pos
	world.add_child(pk)
	return pk


## A loud sound: the nearest NOISE_DRAWS enemies within `radius` come to a spot near it.
func noise(pos: Vector2, radius: float, source = null) -> void:
	noises.append([pos, radius])
	var near := enemies().filter(func(e): return e != source and e.global_position.distance_to(pos) <= radius)
	near.sort_custom(func(a, b): return a.global_position.distance_to(pos) < b.global_position.distance_to(pos))
	for e in near.slice(0, NOISE_DRAWS):
		e.hear(pos + Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * NOISE_SCATTER)


func path(from: Vector2, to: Vector2) -> PackedVector2Array:
	var a := Vector2i((from / Level.TILE).floor())
	var b := Vector2i((to / Level.TILE).floor())
	if not grid.is_in_boundsv(a) or not grid.is_in_boundsv(b) or grid.is_point_solid(b):
		return PackedVector2Array()
	return grid.get_point_path(a, b, true)


func corpse_texture(skin: String, cause: String, i: int) -> Texture2D:
	var art := CharArt.load_skin(skin)
	return art.frames.get_frame_texture("dead_" + cause, clampi(i, 0, 2))


## Every frame of a skin's animation as textures (empty if the skin has none).
func anim_textures(skin: String, anim: String) -> Array:
	var sf: SpriteFrames = CharArt.load_skin(skin).frames
	var out := []
	if sf.has_animation(anim):
		for i in sf.get_frame_count(anim):
			out.append(sf.get_frame_texture(anim, i))
	return out


func blood(at: Vector2, dir: Vector2, size: float) -> void:
	decals.splat(at, dir, size, rng)


func shards(at: Vector2, dir: Vector2) -> void:
	fx.glass(at, dir, rng)


func popup(at: Vector2, text: String) -> void:
	fx.pop(at, text)


## How a kill was made, for the variety bonus.
static func kill_method(a, hit) -> String:
	if a.finished:
		return "finish"
	return {"shot": "shot", "cut": "cut", "blast": "blast", "blunt": "blow"}.get(hit.kind, hit.kind)


func on_actor_died(a, hit) -> void:
	if a == player:
		state = "dead"
		_state_t = 0.0
	else:
		kills += 1
		var bold := 0 # alerted enemies close to the player at the moment of the kill
		for e in enemies():
			if e != a and e.brain.state in [e.brain.CHASE, e.brain.NOTICE_BEAT] and is_instance_valid(player) \
					and e.global_position.distance_to(player.global_position) < Score.BOLD_RADIUS:
				bold += 1
		var pts: int = score.kill(a.kind, kill_method(a, hit), bold)
		popup(a.global_position + Vector2(-6, -12), "+%d" % pts + (" x%d" % score.combo if score.combo > 1 else ""))
		if enemies().filter(func(e): return e != a).is_empty() and state == "play":
			state = "clear"
			sfx.play("clear")
			grade_screen.show_result(score.result(floor_time))
	_update_hud()


func on_knockdown(a) -> void:
	if a != player and score:
		score.knockdown()


func _update_hud() -> void:
	var line := "%d PTS   KILLS %d   ENEMIES %d" % [score.running_total() if score else 0, kills, enemies().size()]
	if score and score.combo > 1 and score.window > 0.0:
		line += "\nCOMBO x%d  %s" % [score.combo, "|".repeat(int(ceil(score.window / Score.COMBO_TIME * 10.0)))]
	if state == "dead":
		line += "\nYOU DIED   press R to restart"
	hud.text = line


# ---------------------------------------------------------------- view

func _fit() -> void:
	var win := Vector2i(get_viewport().get_visible_rect().size)
	view_scale = scale_for(win)
	container.stretch_shrink = view_scale
	container.size = Vector2(win / view_scale * view_scale)


func to_window(p: Vector2) -> Vector2:
	return container.position + (view.get_canvas_transform() * p) * view_scale


func _physics_process(delta: float) -> void:
	if state == "ready":
		if controls.take("any") or controls.override:
			started = true
			state = "play"
			world.process_mode = Node.PROCESS_MODE_INHERIT
			start_label.visible = false
		return
	_state_t += delta
	if state == "play":
		floor_time += delta
		score.tick(delta)
	if controls.take("restart"):
		build(level_text)
		return
	if is_instance_valid(player) and not player.dead:
		var target: Vector2 = player.global_position + player.aim * (LOOK_FAR if controls.look else LEAD)
		camera.position = camera.position.lerp(target, 1.0 - exp(-CAM_RATE * delta))
	camera.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * fx.shake if fx.shake > 0.0 else Vector2.ZERO
	_update_hud()
