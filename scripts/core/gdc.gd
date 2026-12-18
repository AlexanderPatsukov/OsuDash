class_name GDC
extends RefCounted
## Global constants shared by the simulation, the generator and the renderer.

const BLOCK := 64.0            # pixels per block when rendering
const TPS := 240               # physics ticks per second
const TICK := 1.0 / 240.0

# Gamemodes
enum { CUBE, SHIP, BALL, UFO, WAVE, ROBOT, SPIDER }
const MODE_NAMES := ["Cube", "Ship", "Ball", "UFO", "Wave", "Robot", "Spider"]

# Speed portals (blocks per second), GD values
const SPEEDS := [8.4, 10.386, 12.91, 15.6, 19.2]
const SPEED_NAMES := ["0.5x", "1x", "2x", "3x", "4x"]

# Object types
enum { OBJ_BLOCK, OBJ_SPIKE, OBJ_SPIKE_SMALL, OBJ_SAW, OBJ_ORB, OBJ_PAD, OBJ_PORTAL, OBJ_DECO }
enum { ORB_YELLOW, ORB_PINK, ORB_RED, ORB_BLUE, ORB_GREEN, ORB_BLACK }
enum { PAD_YELLOW, PAD_PINK, PAD_BLUE }
enum { PORTAL_MODE, PORTAL_GRAVITY, PORTAL_SPEED, PORTAL_MIRROR, PORTAL_SIZE }

const ORB_COLORS := [
	Color8(255, 220, 0), Color8(255, 90, 210), Color8(255, 60, 40),
	Color8(40, 200, 255), Color8(60, 255, 90), Color8(30, 30, 30)]
const PAD_COLORS := [Color8(255, 220, 0), Color8(255, 90, 210), Color8(40, 200, 255)]
const MODE_PORTAL_COLORS := [
	Color8(60, 255, 60),    # cube - green
	Color8(255, 70, 220),   # ship - pink
	Color8(255, 110, 30),   # ball - orange/red
	Color8(255, 160, 0),    # ufo - orange
	Color8(40, 180, 255),   # wave - blue
	Color8(240, 240, 240),  # robot - white
	Color8(170, 60, 255)]   # spider - purple
const SPEED_COLORS := [Color8(255, 170, 30), Color8(60, 200, 255), Color8(80, 255, 80), Color8(255, 80, 230), Color8(255, 60, 60)]

# Background / ground colour schemes (bg, ground)
const SCHEMES := [
	[Color8(40, 125, 255), Color8(0, 86, 230)],
	[Color8(125, 0, 255), Color8(86, 0, 200)],
	[Color8(255, 0, 150), Color8(200, 0, 115)],
	[Color8(255, 50, 50), Color8(190, 25, 25)],
	[Color8(255, 125, 0), Color8(205, 90, 0)],
	[Color8(0, 190, 70), Color8(0, 140, 45)],
	[Color8(0, 200, 255), Color8(0, 145, 210)],
	[Color8(45, 40, 90), Color8(28, 25, 62)],
	[Color8(230, 190, 0), Color8(185, 145, 0)],
]

# GD icon colour palette (subset of the in-game one)
const PALETTE := [
	Color8(125, 255, 0), Color8(0, 255, 0), Color8(0, 255, 125), Color8(0, 255, 255),
	Color8(0, 125, 255), Color8(0, 0, 255), Color8(125, 0, 255), Color8(255, 0, 255),
	Color8(255, 0, 125), Color8(255, 0, 0), Color8(255, 125, 0), Color8(255, 255, 0),
	Color8(255, 255, 255), Color8(185, 0, 255), Color8(255, 185, 0), Color8(0, 0, 0),
	Color8(0, 200, 255), Color8(175, 175, 175), Color8(90, 90, 90), Color8(255, 125, 125),
	Color8(0, 175, 75), Color8(0, 125, 125), Color8(0, 75, 175), Color8(75, 0, 175),
	Color8(125, 0, 125), Color8(175, 0, 75), Color8(175, 75, 0), Color8(125, 125, 0),
	Color8(75, 175, 0), Color8(255, 75, 0), Color8(150, 50, 0), Color8(150, 100, 0),
]

static func w2s(x: float, y: float) -> Vector2:
	return Vector2(x * BLOCK, -y * BLOCK)
