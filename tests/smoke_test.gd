extends SceneTree
## Headless smoke test:  godot --headless -s tests/smoke_test.gd
## Loads the real main scene and checks the game's rules: the view, movement, the object model
## (every object answers a Hit in its own way), weapons, physical bodies, breakables, enemies and
## the restart loop. Exits non-zero on any failed assertion.

const Controls = preload("res://scripts/controls.gd")
const Sfx = preload("res://scripts/sfx.gd")
const Main = preload("res://scripts/main.gd")
const Level = preload("res://scripts/level.gd")
const Actor = preload("res://scripts/actors/actor.gd")
const Hit = preload("res://scripts/core/hit.gd")
const Table = preload("res://scripts/weapons/table.gd")
const Weapon = preload("res://scripts/weapons/weapon.gd")
const CharArt = preload("res://scripts/art/char_art.gd")

var fails := 0
var main
var cc


func _initialize() -> void:
	_run()


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() > 120000:
		print("== TIMED OUT ==")
		quit(1)
	return false


func ok(cond: bool, msg: String) -> void:
	print(("  ok    " if cond else "  FAIL  ") + msg)
	if not cond:
		fails += 1


## Dead actors are freed: gone() is true for a freed or dead actor.
func gone(a) -> bool:
	return not is_instance_valid(a) or a.dead


func frames(n: int) -> void:
	for i in n:
		await physics_frame


## Puts the player at `at`, still, aiming `aim`, holding `weapon`.
func place(at: Vector2, aim := Vector2.RIGHT, weapon := "unarmed", ammo := -1) -> void:
	var p = main.player
	p.global_position = at
	p.velocity = Vector2.ZERO
	p.reset_physics_interpolation()
	p.equip(Weapon.make(weapon, ammo))
	cc.move = Vector2.ZERO
	cc.aim = aim
	cc.fire = false


func attack(n := 20) -> void:
	main.player.weapon.cooldown = 0.0
	cc.fire = true
	await physics_frame
	cc.fire = false
	await frames(n)


func fresh(text := Level.TEST) -> void:
	main.build(text)
	await frames(3)


func _run() -> void:
	print("== project ==")
	ok(ProjectSettings.get_setting("physics/common/physics_interpolation"), "physics interpolation is on")
	ok(int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second")) == 60, "physics runs at 60 Hz")
	for n in Sfx.NAMES:
		if Sfx.snd(n) == null:
			ok(false, "sound '%s' is synthesised" % n)
	ok(true, "every sound is synthesised")

	print("== controls and view ==")
	for sz in [Vector2(640, 360), Vector2(800, 360), Vector2(360, 640), Vector2(360, 780)]:
		var at: Dictionary = Controls.layout(sz.x, sz.y)
		var good := true
		var r := {"stick": Controls.STICK_R, "fire": Controls.FIRE_R}
		var keys := at.keys()
		for i in keys.size():
			var p: Vector2 = at[keys[i]]
			good = good and p.x > 0 and p.y > 0 and p.x < sz.x and p.y < sz.y
			for j in range(i + 1, keys.size()):
				good = good and p.distance_to(at[keys[j]]) >= r.get(keys[i], Controls.BTN_R) + r.get(keys[j], Controls.BTN_R)
		ok(good, "touch controls fit and do not overlap at %dx%d units" % [sz.x, sz.y])
	var want := {Vector2i(1280, 720): 3, Vector2i(1920, 1080): 4, Vector2i(2560, 1440): 5, Vector2i(2556, 1179): 4, Vector2i(2400, 1080): 4}
	var scales_ok := true
	var tiles_ok := true
	for sz in want:
		var k := Main.scale_for(sz, Main.SHORT_CLOSE)
		scales_ok = scales_ok and k == want[sz]
		var short_tiles := mini(sz.x, sz.y) / k / 32.0
		tiles_ok = tiles_ok and short_tiles >= 7.0 and short_tiles <= 9.5
	ok(scales_ok, "the close view scales by a whole number (720p x3, 1080p x4, 1440p x5, phones x4)")
	ok(tiles_ok, "the close view shows 7 to 9.5 tiles on the short side on every screen")
	ok(Main.scale_for(Vector2i(1920, 1080), Main.SHORT_WIDE) == 3, "the wide view (?zoom=wide) keeps 1080p at x3 (640x360)")

	print("== art ==")
	for skin in ["player", "guard", "infected"]:
		var art := CharArt.load_skin(skin)
		var sf: SpriteFrames = art.frames
		ok(sf.get_frame_count("legs_walk") == 8 and sf.get_frame_count("pipe_walk") == 8 and sf.has_animation("dead_shot"),
				"skin '%s' has the 8-frame legs and walk, attacks and deaths" % skin)

	print("== level ==")
	var club := Level.parse(Level.club())
	var rows := Level.club().strip_edges().split("\n")
	var widths := {}
	for r in rows:
		widths[r.length()] = true
	ok(widths.size() == 1, "every row of the club floor is the same width")
	var built := Level.build(Level.club())
	var grid: AStarGrid2D = built.grid
	var start := Vector2i((club.start / Level.TILE).floor())
	var reach := true
	for t in club.things:
		if t.what in ["guard", "gunman", "infected", "pipe", "bat", "pistol", "shotgun"]:
			reach = reach and not grid.get_id_path(start, t.cell).is_empty()
	ok(reach, "every enemy and weapon on the club floor can be walked to")
	built.map.free()

	print("== main scene ==")
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(5)
	cc = main.controls
	cc.override = true
	var want_enemies := 0
	for t in Level.parse(Level.club()).things:
		if t.what in ["guard", "gunman", "infected", "runner", "bloater", "riot"]:
			want_enemies += 1
	ok(main.enemies().size() == want_enemies and main.player != null, "the club floor builds with the player and its %d enemies" % want_enemies)
	ok(main.restart_usec < 200000, "a floor builds in under 0.2 s (%d ms)" % (main.restart_usec / 1000))

	print("== movement ==")
	await fresh()
	var p = main.player
	place(Vector2(10.5, 6.5) * 32.0)
	cc.move = Vector2.RIGHT
	await frames(6)
	ok(p.velocity.length() >= p.speed * 0.95, "reaches walking speed in 0.1 s")
	cc.move = Vector2.ZERO
	await frames(6)
	ok(p.velocity.length() < 5.0, "stops from walking speed in 0.1 s")
	place(Vector2(254, 176))
	cc.move = Vector2.UP
	await frames(40)
	ok(p.global_position.y < 128.0, "walking into a doorway's edge slides round it")
	cc.move = Vector2.ZERO
	place(Vector2(10.5, 6.5) * 32.0, Vector2.DOWN)
	await frames(2)
	ok(is_equal_approx(p.look.torso.rotation, Vector2.DOWN.angle()), "the torso turns to the aim")
	cc.move = Vector2.LEFT
	var seen := {}
	for i in 30:
		await physics_frame
		seen[p.look.walk_frame] = true
	ok(absf(angle_difference(p.look.legs.rotation, Vector2.LEFT.angle())) < 0.01 and seen.size() >= 6,
			"the legs turn to the movement and step through their frames")
	cc.move = Vector2.ZERO

	print("== objects answer a Hit ==")
	await fresh()
	var g = main.spawn("glass_h", Vector2(12.5, 2.5) * 32.0)
	var tbl = main.spawn("table", Vector2(4.5, 2.5) * 32.0)
	var e = main.spawn("guard", Vector2(9.5, 7.5) * 32.0, Vector2.LEFT)
	await frames(2)
	g.take_hit(Hit.make("impact", Vector2.UP, 200.0))
	var t0: Vector2 = tbl.global_position
	tbl.take_hit(Hit.make("kick", Vector2.RIGHT, 340.0))
	await frames(20)
	ok(g.broken, "glass shatters when hit")
	ok(tbl.global_position.x > t0.x + 4.0, "a table slides when kicked (%.0f px)" % (tbl.global_position.x - t0.x))
	e.take_hit(Hit.make("shot", Vector2.RIGHT, 300.0, main.player, "player"))
	await frames(3)
	var bodies: Array = main.get_tree().get_nodes_in_group("bodies")
	ok(gone(e) and bodies.size() == 1, "an enemy dies from one shot and becomes a body")
	ok(bodies.size() == 1 and bodies[0].linear_velocity.x > 60.0, "the body is thrown the way the shot pushed it")
	var e2 = main.spawn("guard", Vector2(4.5, 7.5) * 32.0, Vector2.LEFT)
	await frames(2)
	e2.take_hit(Hit.make("blunt", Vector2.LEFT, 300.0, e2, "enemy"))
	await frames(2)
	ok(not gone(e2), "an actor ignores blows from its own side")

	print("== weapons ==")
	await fresh()
	var spot := Vector2(10.5, 2.5) * 32.0
	place(spot, Vector2.RIGHT, "unarmed")
	var d1 = main.spawn("guard", spot + Vector2(18, 0), Vector2.LEFT)
	await frames(1)
	await attack(25)
	ok(not gone(d1) and d1.is_down(), "a punch knocks down and does not kill")
	place(d1.global_position - Vector2(20, 0), Vector2.RIGHT, "pipe")
	await attack(25)
	ok(gone(d1), "a blow on a downed enemy finishes it")
	await fresh()
	place(spot, Vector2.RIGHT, "pipe")
	var front = main.spawn("guard", spot + Vector2(24, 0), Vector2.LEFT)
	var back = main.spawn("guard", spot + Vector2(-24, 0), Vector2.RIGHT)
	await frames(1)
	var heard: int = main.noises.size()
	cc.fire = true
	await frames(2)
	cc.fire = false
	ok(not gone(front), "the swing has not landed after 2 frames")
	await frames(30)
	ok(gone(front) and not gone(back), "a pipe kills in one hit in front and misses behind")
	ok(main.noises.size() == heard, "melee is silent")
	await fresh()
	place(spot, Vector2.RIGHT, "pistol")
	var far = main.spawn("guard", spot + Vector2(150, 0), Vector2.LEFT)
	await frames(1)
	heard = main.noises.size()
	await attack(3)
	ok(gone(far) and main.player.weapon.ammo == Table.full_ammo("pistol") - 1, "a pistol kills at 150 px and costs one round")
	ok(main.noises.size() == heard + 1, "a shot is loud")
	await fresh()
	place(spot, Vector2.RIGHT, "pistol", 3)
	var tgt = main.spawn("guard", spot + Vector2(110, 0), Vector2.LEFT)
	await frames(1)
	cc.press("throw")
	await frames(40)
	ok(not gone(tgt) and tgt.is_down() and main.player.weapon.name == "unarmed", "a thrown gun knocks down without killing")
	var landed = null
	for pk in main.get_tree().get_nodes_in_group("pickups"):
		if pk.weapon == "pistol":
			landed = pk
	ok(landed != null and landed.ammo == 3, "the thrown gun lands as a pickup with its ammo")

	print("== physical bodies and breakables ==")
	await fresh()
	var pane = main.spawn("glass_h", Vector2(12.5, 6.0) * 32.0)
	var victim = main.spawn("guard", Vector2(12.5, 8.3) * 32.0, Vector2.DOWN)
	await frames(2)
	victim.take_hit(Hit.make("shot", Vector2.UP, 420.0, main.player, "player"))
	await frames(40)
	ok(pane.broken, "a body thrown into glass breaks it")
	await fresh()
	var stool = main.spawn("stool", Vector2(12.5, 5.6) * 32.0)
	var v2 = main.spawn("guard", Vector2(12.5, 8.3) * 32.0, Vector2.DOWN)
	await frames(2)
	var s0: Vector2 = stool.global_position
	v2.take_hit(Hit.make("shot", Vector2.UP, 420.0, main.player, "player"))
	await frames(40)
	ok(stool.global_position.distance_to(s0) > 3.0, "a flying body knocks a stool away")
	await fresh()
	var door = main.spawn("door_h", Vector2(7.5, 4.5) * 32.0)
	await frames(2)
	door.take_hit(Hit.make("kick", Vector2.DOWN, 340.0))
	await frames(4)
	ok(absf(door.angular_velocity) > 1.0 or absf(door.rotation) > 0.1, "a kicked door swings on its hinge")

	print("== enemies ==")
	await fresh()
	place(Vector2(4.5, 6.5) * 32.0, Vector2.RIGHT)
	main.player.health.invulnerable = true
	var gm = main.spawn("guard", Vector2(12.5, 6.5) * 32.0, Vector2.LEFT)
	await frames(8)
	ok(gm.brain.state == gm.brain.NOTICE_BEAT, "an enemy that sees the player first waits a notice beat")
	var x0: float = gm.global_position.x
	await frames(30)
	ok(gm.brain.state == gm.brain.CHASE and gm.global_position.x < x0 - 10.0, "then it comes for the player")
	await fresh()
	for i in 6:
		main.spawn("guard", Vector2(2.5 + i * 2.5, 2.5) * 32.0, Vector2.UP)
	await frames(2)
	main.noise(Vector2(10.5, 2.5) * 32.0, 1000.0)
	var drawn: int = main.enemies().filter(func(x): return x.brain.state == x.brain.SEARCH).size()
	ok(drawn == Main.NOISE_DRAWS, "a noise draws only the nearest %d enemies (%d)" % [Main.NOISE_DRAWS, drawn])

	print("== enemy kinds ==")
	const Burst = preload("res://scripts/world/burst.gd")
	await fresh()
	place(Vector2(4.5, 6.5) * 32.0, Vector2.RIGHT)
	main.player.health.invulnerable = true
	var run = main.spawn("runner", Vector2(8.0, 6.5) * 32.0, Vector2.LEFT)
	var top := 0.0
	for i in 50:
		await physics_frame
		if is_instance_valid(run):
			top = maxf(top, run.velocity.length())
	ok(top > run.speed * 1.4, "a runner charges faster than it walks (%.0f against %.0f)" % [top, run.speed])
	await fresh()
	ok(Burst.FUSE >= Burst.REACTION + Burst.RADIUS / 192.0, "a burst's fuse leaves time to step out of its reach")
	place(Vector2(3.5, 6.5) * 32.0, Vector2.RIGHT)
	var blo = main.spawn("bloater", Vector2(12.5, 6.5) * 32.0, Vector2.LEFT)
	var near = main.spawn("guard", Vector2(13.5, 6.5) * 32.0, Vector2.LEFT)
	var pane2 = main.spawn("glass_h", Vector2(12.5, 5.5) * 32.0)
	await frames(2)
	blo.take_hit(Hit.make("shot", Vector2.RIGHT, 100.0, main.player, "player"))
	await frames(5)
	ok(not gone(near) and main.get_tree().get_nodes_in_group("bursts").size() == 1, "a dead bloater does not burst at once: the fuse shows first")
	var swelling = main.get_tree().get_nodes_in_group("bodies").filter(func(b): return not b._frames.is_empty())
	ok(swelling.size() == 1, "its body swells over the fuse")
	await frames(int(Burst.FUSE * 60) + 5)
	ok(gone(near), "the burst kills an enemy inside its reach")
	ok(swelling.size() == 1 and not is_instance_valid(swelling[0]), "the burst blows the swollen body apart")
	ok(pane2.broken, "the burst breaks glass inside its reach")
	ok(not main.player.dead, "the player outside the reach is unharmed")
	await fresh()
	var riot = main.spawn("riot", Vector2(9.5, 6.5) * 32.0, Vector2.LEFT)
	await frames(2)
	riot.aim = Vector2.LEFT
	riot.take_hit(Hit.make("shot", Vector2.RIGHT, 260.0, main.player, "player"))
	await frames(2)
	ok(not gone(riot), "a riot guard's shield stops a shot from the front")
	riot.aim = Vector2.LEFT
	riot.take_hit(Hit.make("kick", Vector2.RIGHT, 340.0, main.player, "player"))
	await frames(2)
	ok(not gone(riot) and riot.is_down(), "a kick from the front knocks it down")
	var riot2 = main.spawn("riot", Vector2(14.5, 2.5) * 32.0, Vector2.LEFT)
	await frames(2)
	riot2.aim = Vector2.LEFT
	riot2.take_hit(Hit.make("shot", Vector2.LEFT, 260.0, main.player, "player"))
	await frames(2)
	ok(gone(riot2), "a shot from behind kills it")

	print("== scoring ==")
	const Score = preload("res://scripts/core/score.gd")
	var sc = Score.new()
	var p1: int = sc.kill("guard", "blow", 0)
	var p2: int = sc.kill("guard", "shot", 0)
	ok(p1 == 100 and p2 == 200 and sc.combo == 2, "a kill inside the window doubles the next (%d, %d)" % [p1, p2])
	sc.tick(Score.COMBO_TIME + 0.1)
	ok(sc.combo == 0, "the combo ends when the window runs out")
	sc.kill("guard", "blow", 0)
	sc.tick(Score.COMBO_TIME - 0.5)
	sc.knockdown()
	sc.tick(Score.COMBO_TIME - 0.5)
	ok(sc.combo == 1 and sc.window > 0.0, "a knockdown keeps the window open without adding to the chain")
	var bold: int = Score.new().kill("riot", "shot", 2)
	ok(bold == int(Score.POINTS.riot * (1.0 + Score.BOLD_SHARE)), "a kill near alerted enemies pays more (%d)" % bold)
	var r1: Dictionary = sc.result(60.0)
	var r2: Dictionary = sc.result(60.0)
	ok(r1.total == r2.total and r1.grade == r2.grade, "the same play gives the same grade")
	ok(sc.methods.size() == 2, "variety counts each way of killing once (%d)" % sc.methods.size())
	await fresh()
	place(Vector2(4.5, 6.5) * 32.0, Vector2.RIGHT, "pistol")
	var a1 = main.spawn("guard", Vector2(9.5, 6.5) * 32.0, Vector2.LEFT)
	await frames(2)
	a1.take_hit(Hit.make("shot", Vector2.RIGHT, 260.0, main.player, "player"))
	await frames(3)
	ok(main.state == "clear" and main.grade_screen.visible and main.score.kills == 1, "clearing the floor shows the grade screen")
	ok(main.score.running_total() > 0, "the kill scored (%d)" % main.score.running_total())

	print("== split ==")
	var Split = load("res://scripts/ui/split.gd")
	var split_placed := true
	for split_win in [Vector2(1920, 1080), Vector2(2556, 1179), Vector2(2400, 1080), Vector2(1179, 2556), Vector2(1280, 720)]:
		var split_k := Main.scale_for(Vector2i(split_win), Main.SHORT_CLOSE)
		var split_size := Vector2(Split.SIZE + Vector2i.ONE * (Split.FRAME + Split.LINE) * 2) * split_k
		var split_u := minf(split_win.x, split_win.y) / 360.0
		var split_at: Dictionary = Controls.layout(split_win.x / split_u, split_win.y / split_u)
		for i in 16:
			var split_r: Rect2 = Split.place(Vector2.RIGHT.rotated(TAU * i / 16.0), split_win, split_size, Split.MARGIN * split_k, true)
			split_placed = split_placed and Rect2(Vector2.ZERO, split_win).encloses(split_r)
			for split_key in split_at:
				var split_c: Vector2 = split_at[split_key] * split_u
				var split_rad: float = {"stick": Controls.STICK_R, "fire": Controls.FIRE_R}.get(split_key, Controls.BTN_R) * split_u
				var split_closest := Vector2(clampf(split_c.x, split_r.position.x, split_r.end.x), clampf(split_c.y, split_r.position.y, split_r.end.y))
				split_placed = split_placed and split_closest.distance_to(split_c) >= split_rad
	ok(split_placed, "a panel fits the screen and stays off the touch controls, in every direction on five screens")
	var split_old: Vector2i = root.size
	root.size = Vector2i(1920, 1080)
	await frames(2)
	var split_long := "#".repeat(44) + "\n" + ("#" + ".".repeat(42) + "#\n").repeat(3) + "#".repeat(44) + "\n"
	await fresh(split_long)
	place(Vector2(8.5, 2.5) * 32.0, Vector2.RIGHT)
	main.player.health.invulnerable = true
	main.camera.position = main.player.global_position
	main.camera.reset_physics_interpolation()
	await frames(20)
	var panels_of = main.split
	ok(main.view_scale == 4 and Vector2(main.view.size) == Vector2(480, 270), "at 1080p the picture is 480x270 art px")
	var split_idle = main.spawn("guard", main.player.global_position + Vector2(420, 0), Vector2.RIGHT)
	await frames(20)
	ok(panels_of.panels.is_empty(), "an enemy outside the picture that has not noticed the player gets no panel")
	var split_g = main.spawn("gunman", main.player.global_position + Vector2(285, 0), Vector2.LEFT)
	await frames(12)
	ok(not panels_of.seen().has_point(split_g.global_position) and panels_of.panels.size() == 1 and panels_of.panels[0].target == split_g,
			"a gunman that notices the player from outside the picture gets a panel")
	await frames(10)
	var split_rect: Rect2 = panels_of.panels[0].rect if panels_of.panels.size() > 0 else Rect2()
	ok(split_rect.get_center().x > 1920 * 0.75 and Rect2(0, 0, 1920, 1080).encloses(split_rect) and panels_of.panels[0].box.position == split_rect.position,
			"the panel sits on the screen edge toward it, slid fully in")
	var split_holder = panels_of.panels[0].box.get_child(1)
	ok(split_holder.stretch_shrink == main.view_scale and split_holder.get_child(0).size == Split.SIZE,
			"the panel is drawn at the view's whole-number scale (%dx%d art px)" % [Split.SIZE.x, Split.SIZE.y])
	ok(split_holder.get_child(0).world_2d == main.view.world_2d and panels_of.panels[0].cam.position.distance_to(split_g.global_position) < 2.0,
			"the panel shows the same world, centred on the enemy")
	for i in 3:
		var split_c = main.spawn("guard", main.player.global_position + Vector2(700 + i * 40, 0), Vector2.LEFT)
		split_c.brain.state = split_c.brain.CHASE
	await frames(3)
	ok(panels_of.panels.size() == Split.MAX, "never more than %d panels" % Split.MAX)
	ok(panels_of.panels.size() == 2 and not panels_of.panels[0].rect.intersects(panels_of.panels[1].rect), "two panels on one edge do not overlap")
	split_g.take_hit(Hit.make("shot", Vector2.RIGHT, 260.0, main.player, "player"))
	split_idle.take_hit(Hit.make("shot", Vector2.RIGHT, 260.0, main.player, "player"))
	await frames(30)
	ok(panels_of.panels.all(func(p): return is_instance_valid(p.target) and p.target.kind != "gunman"), "a panel closes when its enemy dies")
	await frames(420)
	ok(panels_of.panels.is_empty() and main.enemies().size() == 3, "a panel closes once its enemy is in the picture")
	root.size = split_old
	await frames(2)

	print("== the loop ==")
	await fresh()
	place(Vector2(4.5, 6.5) * 32.0, Vector2.RIGHT)
	main.spawn("infected", Vector2(5.4, 6.5) * 32.0, Vector2.LEFT)
	await frames(60)
	ok(main.state == "dead" and main.player.dead, "an infected that reaches the player kills it")
	await fresh(Level.club())
	cc.press("restart")
	await frames(2)
	ok(main.state == "play" and main.enemies().size() == want_enemies and main.restart_usec < 200000,
			"R restarts the same floor in under 0.2 s (%d ms)" % (main.restart_usec / 1000))
	for x in main.enemies():
		x.take_hit(Hit.make("blast", Vector2.RIGHT, 200.0, main.player, "player"))
	await frames(3)
	ok(main.state == "clear", "the floor is clear when every enemy is dead")

	print("== %s ==" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	quit(0 if fails == 0 else 1)
