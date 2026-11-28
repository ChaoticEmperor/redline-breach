extends RefCounted
## The floor's score. Pure data and rules (no nodes), so it is easy to test and the same inputs
## always give the same grade.
##   kill      points by enemy kind, times the combo (how many kills inside the window, up to MAX_COMBO);
##             +BOLD_SHARE more when armed, alerted enemies are close (rewarding the risky kill)
##   combo     a kill inside COMBO_TIME of the last kill or knockdown keeps the chain going; a knockdown
##             refreshes the window without adding to the chain
##   variety   each different way of killing counts once (shot, blow, cut, finish, blast, impact)
##   time      a bonus for clearing under par
## result() lists each category for the floor-clear screen and the letter grade.

const POINTS := {"guard": 100, "gunman": 150, "infected": 100, "runner": 150, "bloater": 200, "riot": 300}
const COMBO_TIME := 4.0
const MAX_COMBO := 8
const BOLD_SHARE := 0.5
const BOLD_RADIUS := 160.0
const VARIETY_POINTS := 250
const BEST_COMBO_POINTS := 150 # per kill in the best chain
const PAR_TIME := 75.0 # seconds
const TIME_POINTS := 20 # per second under par
const GRADES := [["S", 6000], ["A", 4500], ["B", 3000], ["C", 1500], ["D", 0]]

var kill_points := 0
var bold_points := 0
var combo := 0
var best_combo := 0
var window := 0.0 # time left in the combo window
var methods := {}
var kills := 0
var log: Array = [] # [points, combo] per kill, newest last


## Scores a kill; returns the points it earned (for the pop-up).
func kill(kind: String, method: String, bold_enemies: int) -> int:
	combo = mini(combo + 1, MAX_COMBO) if window > 0.0 else 1
	best_combo = maxi(best_combo, combo)
	window = COMBO_TIME
	methods[method] = true
	kills += 1
	var base: int = POINTS.get(kind, 100) * combo
	var bold := int(base * BOLD_SHARE) if bold_enemies > 0 else 0
	kill_points += base
	bold_points += bold
	log.append([base + bold, combo])
	return base + bold


func knockdown() -> void:
	if window > 0.0 or combo > 0:
		window = COMBO_TIME


func tick(delta: float) -> void:
	if window > 0.0:
		window = maxf(0.0, window - delta)
		if window == 0.0:
			combo = 0


func running_total() -> int:
	return kill_points + bold_points


## The floor-clear tally: [[label, points], ...], the total and the grade.
func result(time: float) -> Dictionary:
	var lines := [
		["Kills", kill_points],
		["Boldness", bold_points],
		["Best combo x%d" % best_combo, best_combo * BEST_COMBO_POINTS],
		["Variety: %d %s" % [methods.size(), "way" if methods.size() == 1 else "ways"], methods.size() * VARIETY_POINTS],
		["Time %d s (par %d)" % [int(time), int(PAR_TIME)], maxi(0, int((PAR_TIME - time) * TIME_POINTS))],
	]
	var total := 0
	for l in lines:
		total += int(l[1])
	var grade := "D"
	for g in GRADES:
		if total >= int(g[1]):
			grade = g[0]
			break
	return {"lines": lines, "total": total, "grade": grade}
