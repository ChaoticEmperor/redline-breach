extends CanvasLayer
## Split: when something outside the picture has noticed the player, a hard-framed panel slides in
## from that edge of the screen and shows it live. The close view is about 15 x 8.5 tiles, but an
## enemy sees from 300 px and a gunman fires from about 300 px, so without this a gunman can
## notice, aim and kill from outside the picture. Where the panel sits tells the direction; the
## picture tells what is coming and how soon.
##   who     enemies in their notice beat or chasing, and lit bloater fuses, that are off screen
##   count   at most MAX, the nearest to the player first; a panel keeps its target while it lasts
##   where   on the screen edge toward the target, clear of the touch controls
## Each panel is a second SubViewport on the same world with its own camera, at the main view's
## whole-number scale, so it is drawn on the same art-pixel grid.

const Controls = preload("res://scripts/controls.gd")

const MAX := 2
const SIZE := Vector2i(96, 72) # art px shown in a panel: 3 x 2.25 tiles
const FRAME := 2 # art px of black frame
const LINE := 1 # art px of light line round the frame, so it reads on the dark border too
const MARGIN := 4 # art px between a panel and the screen edge
const SLIDE := 0.12 # seconds to slide in
const HOLD := 0.35 # a panel stays at least this long, so it never flickers
const INSIDE := 8.0 # art px inside the picture's edge before a target counts as on screen
const INK := Color("0d0709")
const PAPER := Color("f6ede4")

var main
var panels: Array = [] # {target, box, cam, dir, age}


func _init() -> void:
	layer = 3 # over the world, under the HUD and the touch controls


## The part of the world the main view shows.
func seen() -> Rect2:
	var size := Vector2(main.view.size)
	return Rect2(main.camera.get_screen_center_position() - size / 2.0, size)


## What deserves a panel right now, nearest to the player first.
func wanted() -> Array:
	var out := []
	if not is_instance_valid(main.player) or main.player.dead or main.state != "play":
		return out
	var inner := seen().grow(-INSIDE)
	for e in main.enemies():
		if e.brain.state in [e.brain.NOTICE_BEAT, e.brain.CHASE] and not inner.has_point(e.global_position):
			out.append(e)
	for b in main.get_tree().get_nodes_in_group("bursts"):
		if not b.done and not b.is_queued_for_deletion() and not inner.has_point(b.global_position):
			out.append(b)
	var at: Vector2 = main.player.global_position
	out.sort_custom(func(a, b): return a.global_position.distance_squared_to(at) < b.global_position.distance_squared_to(at))
	return out


## Where a panel of `size` window px sits on a `win` window for a target in direction `dir`: on
## the screen edge that way, `margin` px in, moved clear of the touch controls when `touch`.
static func place(dir: Vector2, win: Vector2, size: Vector2, margin: float, touch: bool) -> Rect2:
	var d := dir.normalized() if dir.length() > 0.001 else Vector2.UP
	var half := (win - size) / 2.0 - Vector2(margin, margin)
	var t := minf(half.x / maxf(absf(d.x), 0.0001), half.y / maxf(absf(d.y), 0.0001))
	var r := Rect2(win / 2.0 + d * t - size / 2.0, size)
	if touch:
		for zone in touch_zones(win):
			if r.intersects(zone):
				if absf(d.y) >= absf(d.x): # on the bottom edge: slide along it, toward the middle
					r.position.x = zone.position.x - size.x - margin if zone.position.x > win.x / 2.0 else zone.end.x + margin
				else: # on a side edge: lift it above the controls
					r.position.y = zone.position.y - size.y - margin
		for zone in touch_zones(win): # no room beside the controls (a narrow screen): sit above them
			if r.intersects(zone):
				r.position.y = minf(r.position.y, zone.position.y - size.y - margin)
	return r


## The window areas the touch controls use (the stick's corner and the button cluster).
static func touch_zones(win: Vector2) -> Array:
	var u := minf(win.x, win.y) / 360.0
	var at := Controls.layout(win.x / u, win.y / u)
	var left := Rect2((at.stick - Vector2(Controls.STICK_R, Controls.STICK_R)) * u, Vector2.ONE * Controls.STICK_R * 2.0 * u)
	left = left.expand(Vector2(0, win.y))
	var right := Rect2((at.fire - Vector2(Controls.FIRE_R, Controls.FIRE_R)) * u, Vector2.ONE * Controls.FIRE_R * 2.0 * u)
	for k in ["kick", "throw", "look"]:
		right = right.expand((at[k] - Vector2(Controls.BTN_R, Controls.BTN_R)) * u)
	right = right.expand(win)
	return [left, right]


## Drops every panel (the view was resized, or the floor rebuilt).
func clear() -> void:
	for p in panels:
		p.box.queue_free()
	panels.clear()


func _physics_process(delta: float) -> void:
	if main == null or not is_instance_valid(main.camera):
		return
	var want := wanted()
	# a panel lasts while its target still deserves one (and at least HOLD)
	for i in range(panels.size() - 1, -1, -1):
		var p: Dictionary = panels[i]
		p.age += delta
		if not is_instance_valid(p.target) or (p.age >= HOLD and not p.target in want):
			p.box.queue_free()
			panels.remove_at(i)
	for t in want:
		if panels.size() >= MAX:
			break
		if panels.all(func(p): return p.target != t):
			panels.append(_open(t))
	_layout()


func _open(target) -> Dictionary:
	var k: int = main.view_scale
	var box := ColorRect.new()
	box.color = PAPER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size = Vector2(SIZE + Vector2i.ONE * (FRAME + LINE) * 2) * k
	var frame := ColorRect.new()
	frame.color = INK
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.position = Vector2.ONE * LINE * k
	frame.size = Vector2(SIZE + Vector2i.ONE * FRAME * 2) * k
	box.add_child(frame)
	var holder := SubViewportContainer.new()
	holder.stretch = true
	holder.stretch_shrink = k
	holder.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.position = Vector2.ONE * (FRAME + LINE) * k
	holder.size = Vector2(SIZE) * k
	box.add_child(holder)
	var vp := SubViewport.new()
	vp.world_2d = main.view.world_2d # the same world, seen through another camera
	vp.snap_2d_transforms_to_pixel = true
	vp.snap_2d_vertices_to_pixel = true
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	vp.handle_input_locally = false
	holder.add_child(vp)
	var cam := Camera2D.new()
	cam.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
	cam.position = target.global_position
	vp.add_child(cam)
	add_child(box)
	cam.make_current()
	return {"target": target, "box": box, "cam": cam, "dir": Vector2.UP, "age": 0.0, "rect": Rect2()}


func _layout() -> void:
	var win: Vector2 = get_viewport().get_visible_rect().size
	var k: int = main.view_scale
	var centre: Vector2 = main.camera.get_screen_center_position()
	var taken: Array = []
	for p in panels:
		if not is_instance_valid(p.target):
			continue
		p.cam.position = p.target.global_position
		p.dir = (p.target.global_position - centre).normalized()
		var r := place(p.dir, win, p.box.size, MARGIN * k, main.controls.touch_mode)
		for other in taken: # two panels on one edge sit side by side
			if r.intersects(other):
				var along: Vector2 = Vector2(1, 0) if absf(p.dir.y) >= absf(p.dir.x) else Vector2(0, 1)
				var step: Vector2 = along * (other.size + Vector2.ONE * MARGIN * k)
				var a := Rect2(other.position + step, r.size)
				var b := Rect2(other.position - step, r.size)
				r = a if Rect2(Vector2.ZERO, win).encloses(a) else b
		taken.append(r)
		# slide in from outside the edge it sits on
		var out: Vector2 = (Vector2(signf(p.dir.x), 0) if absf(p.dir.x) > absf(p.dir.y) else Vector2(0, signf(p.dir.y))) * (r.size + Vector2.ONE * MARGIN * k)
		p.box.position = (r.position + out * (1.0 - clampf(p.age / SLIDE, 0.0, 1.0))).round()
		p.rect = r
