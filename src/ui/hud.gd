## The game's race HUD drawn over the 3D view: the 32-row bar at the top (all views), the R&T tachometer
## (bottom left) in the views outside the cockpit and the map (bottom right, all views, M toggles it). Fed from the
## ported state (CarModel, TrackRoad), a race clock of its own and the race's standings (`race`, race_order.gd: laps,
## lap times, the race position "n/N", ahead / behind on the map; 2026-12-11).
## How the EXE does it (static reading, not compared in game; toolkit/docs/EXE.md "Game HUD"):
## - bar 'stat' and its labels: full redraw 0x2f2a4; values: 0x30d8c (640x480 branch, [0x4c308] != 0), which
##   calls the digit painters 0x2d5dc (clock), 0x2ddc0 (speed), 0x2dee8 (gear), 0x2df78 (miles), 0x2e100 (laps),
##   0x2e368 (position). Fonts from the shape names in data 0xf6c84 (grey 'gry0'..'gryb' -> [0x656b8], yellow
##   'yel0'..'yelb' -> [0x656e8], red 'red0'..'redb' -> [0x65728]), loaded at 0x5f574.
## - tachometer: 0x31168 (exterior HUD 0x314e4 only), needle from 0x5f382 / 0x311b6.
## - map: 0x31cb4 draws it into its own buffer every frame, in every view; the cockpit draw 0x31684 and the
##   exterior HUD 0x314e4 both blit that buffer to the screen; the M key toggles it (see the map notes below).
##
## Reloaded draws the bar and the map itself (antialiased, at the window's resolution) in the style of the game's
## bitmaps: lines, dots and the map's board, and all text with the font Copperplate CC Bold (assets/fonts/, SIL OFL 1.1), the
## same design as the game's digits. Only these are still the game's art: the bar's five icons, the start lights
## and the tachometer. They come from the game's HUD archive, exported with
## `python3 toolkit/nfsse/maskhi.py <game>/SIMDATA/MISC/MASKHI.FSH gamedata/cars/hud` (EA data, ignored by git):
## res://gamedata/cars/hud/hud.json plus one PNG per shape, positions on the 640x480 screen.
##
## Layout: the 640x480 positions scaled like the whole cockpit art (as large as the window allows, centred
## vertically); on a window wider than 4:3 the bar's groups, the tachometer and the map are spread over the
## width the way the Enhanced patch spreads them (patcher nfsse/hud.py, 1024x768 reference layout).
## Tachometer and map are scaled by `element_scale` (Reloaded option "HUD scale", default 0.65; 1.0 = the game's
## size) about their outer bottom corner (tachometer: bottom left, map: bottom right), so they keep their place at
## the window's edges; the bar and the start lights keep their size.
## Race simulation on (`start` enabled, race_start.gd): the clock is the game's race clock ([0x65c94] - 300,
## 0x2d3ac), the start lights (0x2dbbc) replace the bar while the clock is under 360, the yellow time appears
## at clock 390 (0x2d5e5). Off: the clock counts the simulated time since the reset and the bar shows at once.
## Keys: F3 = Reloaded's debug overlay (cycles off / text + FPS line / + frame-time graph; text + FPS line at startup,
## placed below the bar), F8 = this HUD on/off (the game's HUD key; its HUD modes are not ported yet), M = the map
## on/off (the game's map key, see `map_on`). Option --nomap: start with the map off (screenshots).
class_name GameHud
extends Control

const HUD_DIR := GamePaths.CARS + "/hud"
const ART_SIZE := Vector2(640, 480)
const ART_FILTER := CanvasItem.TEXTURE_FILTER_LINEAR
const SHAPES := ["tach", "srdd", "srdl", "syld", "syll", "sgrn"]      # drawn whole: tachometer, start lights
## The pause box (draw_pause). The game draws its shape 'paus' (200 x 72, "PAUSED / Press 'P' to continue"; German
## install "PAUSE / 'P' drücken zum fortsetzen") with 0x2dac4, one call 0x8129c (at 0x2daef) on the pointer [0x65764]
## (loaded at 0x5f2bf), at the place of its own shape header: (205, 186) of the 640x480 screen (the Enhanced patch
## moves it by that header: nfsse/hud.py centres it). Reloaded draws the box itself at that place and size, measured on
## the bitmap: black, a 1-pixel yellow frame 1 pixel inside the edge, the dark granite from 4 pixels in, the text in the
## bar's font, weight and colour but upright as on the bitmap (_font_upright, YELLOW), with the bitmap's black drop
## shadow instead of the bar's highlight. No EA art: the same with or without gamedata/cars/hud.
const PAUSE_AT := Vector2(205, 186)
const PAUSE_SIZE := Vector2(200, 72)
const PAUSE_FRAME := 1.0                  # the yellow frame's inset (and width: 1 pixel)
const PAUSE_GRANITE := 4.0                # the granite's inset
## The granite: grey levels (0..255) and their shares as counted on the bitmap (the rest is PAUSE_GREY[0]).
const PAUSE_GREY := [24, 0, 40, 56, 72]
const PAUSE_GREY_SHARE := [0.0, 0.085, 0.085, 0.006, 0.002]
## Text: centre x, baseline y in the box, em size, extra space after each letter (640x480 pixels; on the bitmap
## "PAUSED" is 93 pixels wide with 12-pixel capitals, the second line 168 wide with 8-pixel capitals: the em gives the
## height, the spacing the width). Upper case only (Copperplate CC has no small capitals).
const PAUSE_TITLE := [100.0, 27.0, 15.6, 4.1]
const PAUSE_LINE := [99.0, 55.0, 10.4, 1.1]
const PAUSE_LINE_GAP := 11.0              # a second line one below the other (German), baselines this far apart
const PAUSE_SHADOW := Vector2(2, 2)      # the text's hard black drop shadow (bitmap: 2 pixels right and down; no highlight)
const PAUSE_TEXT_W := 184.0               # a line wider than this is wrapped at its last fitting space
const PAUSE_TEXT := {"en": ["PAUSED", "PRESS 'P' TO CONTINUE"], "de": ["PAUSE", "'P' DRÜCKEN ZUM FORTSETZEN"]}
const BAR_ROWS := 32.0           # the bar 'stat' and the start-light strip over it (640x480 rows)
## Column groups of the bar (patcher hud.py regroup of 'stat') and their shift at the patch's 1024x768
## layout (D = 384 extra columns); Reloaded scales the shifts by D / 384 for any window width.
const GROUP_CUTS := [0, 113, 258, 349, 405, 542, 640]
const GROUP_SHIFT := [0.0, 16.0, 192.0, 352.0, 368.0, 384.0]
const GROUP_REF_D := 384.0
## Digit positions on the 640x480 screen (0x30d8c, 640x480 branch) and the bar's group they move with:
const CLOCK_YEL := [144, 5, 19, 8, 1]     # x, y, digit step, gap after mm and ss, group (0x2d5dc)
const CLOCK_GRY := [31, 8, 13, 7, 0]      # reference time (0x2f2a4 -> 0x2d6b4)
const SPEED_AT := [262, 2, 27, 2]         # x, y, step, group: red digits, 3 of them (0x2ddc0)
const GEAR_AT := [378, 5, 3]              # x, y, group (0x2dee8)
const MILES_AT := [440, 5, 19, 7, 4]      # x, y, step, gap, group (0x2df78)
const LAPS_AT := [448, 5, 19, 498, 4]     # x, y, step, x of the total, group (0x2e100)
const POS_AT := [580, 5, 5]               # x, y, group (0x2e368)
## The bar's own drawing (Reloaded). Places, sizes and colours measured on the game's bar: 'stat' with the labels 'segt'
## (left half of a normal race, [0x4b8cc] = 0), 'mile' / 'lap#' at (433, 1) and 'head' ("/2") at (569, 5).
const YELLOW := Color8(255, 206, 0)
const RED := Color8(222, 0, 0)
const GREY := Color8(105, 105, 105)        # grey digits, frame and underline, the bar's bottom edge (rows 30, 31)
const EDGE_Y := 30.0
## Icons, cut from the game's art: shape, its place on the screen, x of the 28 x 28 frame (y 1, 1 pixel wide; the
## picture is the 26 x 26 inside), end of the 1-pixel underline (row 24), group, frame colour.
const ICONS := [["segt", Vector2i(1, 1), 1, 110, 0, GREY], ["segt", Vector2i(1, 1), 114, 253, 1, YELLOW],
		["stat", Vector2i(0, 0), 349, 402, 3, YELLOW], ["stat", Vector2i(0, 0), 406, 538, 4, YELLOW],
		["stat", Vector2i(0, 0), 542, 640, 5, YELLOW]]
const ICON_Y := 1
const ICON_SIZE := 28
const UNDERLINE_Y := 24.0
## Dots of the labels: x, y of the centre (the grey colon is slanted), radius.
const DOTS_GRY := [Vector2(61.7, 11.2), Vector2(60.7, 17.6), Vector2(94.6, 17.4)]
const DOTS_YEL := [Vector2(185.9, 11.8), Vector2(185.9, 18.8), Vector2(231.9, 19.8)]
const DOT_MILES := Vector2(461.9, 19.8)
const DOT_R_GRY := 1.67
const DOT_R_YEL := 2.3
## Text: the font slanted and slightly emboldened; under every glyph and dot a white copy, moved up and to the left
## by the same 640x480 pixels in all three sizes (the game's highlight edge; its art has no other shading). "MILES"
## and "LAP" have no highlight. Fitted to the game's digits (least squares over the pixels of red*, yel*, gry*).
const FONT_PATH := GamePaths.FONTS + "/CopperplateCC-Bold.otf"
## Glyphs with the highlight come from a version of the font without serifs, its weight (FONT_BOLD) built in
## (assets/fonts/make_hud_font.py): the serifs are about as wide as the highlight's offset and looked frayed with it.
const FONT_DIGITS_PATH := GamePaths.FONTS + "/CopperplateHud.ttf"
const FONT_SLANT := 0.172
const FONT_BOLD := 0.28
const FONT_PX := 96                        # size the glyphs are drawn at before the scale (distance field font)
const HILITE := Vector2(-1.06, -0.94)
const HILITE_DOT := Vector2(-0.9, -0.88)
const GLYPHS := "0123456789RN"
const GLYPH_W := [0.965, 1.13, 1.07, 1.08, 1.045, 1.04, 1.09, 1.09, 1.03, 1.04, 0.995, 0.81]     # width / the font's own
## Per digit font: colour, em size, baseline below the cell's top, x of each glyph's origin in the cell.
const FONTS := {
	"red": [RED, 33.26, 26.09, [-1.6, 3.8, 0.4, -1.3, -0.4, -0.3, -0.9, -2.6, -0.6, 0.1]],                  # cell 28 x 27
	"yel": [YELLOW, 21.19, 17.04, [0.3, 2.5, 1.5, -0.1, 1.2, 0.1, 0.6, -0.9, -0.1, 0.5, 0.5, 1.1]],         # 19 x 18
	"gry": [GREY, 14.21, 12.03, [0.2, 1.3, 0.1, -0.4, 0.1, 0.4, 0.4, -0.3, 0.4, 0.2]]}                      # 13 x 13
const MILES_EM := Vector2(11.2, 10.33)     # "MILES" (label 'mile'): em size, baseline, x of the letters
const MILES_Y := 16.9
const MILES_X := [491.5, 503.8, 509.4, 518.7, 528.2]
const LAP_EM := Vector2(10.4, 8.8)         # "LAP" (label 'lap#'), one letter below the other: em size, x, baselines
const LAP_X := 435.3
const LAP_Y := [7.9, 15.1, 22.0]
const SLASH_EM := Vector2(11.4, 20.1)      # "/" of 'lap#' and 'head': em size, baseline, x
const SLASH_Y := 21.65
const SLASH_LAP_X := 488.6
const SLASH_POS_X := 601.6
const RACERS_AT := [611, 5]                # the "2" of 'head': cell x, y
const MPH_PER_MPS := 0x23d70 / 65536.0    # 2.24 (0x2de09); the metric switch [0x7d140] is not ported
## The game's clock [0x65c94] runs at 60 Hz; the bar shows mm:ss.t (0x2d3ac: t = ticks % 60 / 6).
const CLOCK_HZ := 60
## Remaining distance in tenths of a mile per segment: 3 × 16 / 1600 (0x2dfd4); km: / 1000.
const MILES_NUM := 48
const MILES_DEN := 1600
## Tachometer (0x5f382, 0x311b6): needle angle 425 + 600 × rpm / redline in 1/1024 circle (x by cos, y by
## sin, screen y down: 0 rpm lower left, clockwise), rpm clamped to redline + 980 (PBS 0x0ac); tip at 3/4 of
## the half size of 'tach' from its centre, the needle from the tip to a quarter of the way to the centre,
## three 1-pixel lines (+0, +x, +y), colour = palette nearest to VGA (63, 0, 0) (0x55abf).
const TACH_A0 := 425
const TACH_SPAN := 600
const TACH_OVER := 980
const NEEDLE_COLOR := Color(1, 0, 0)
## Map (0x31cb4, 640x480 branch; static reading, not compared in game): heading-up around the node of the
## player's segment (node angle +0x16), 1 pixel per 8 track units (positions >> 19).
## Reloaded's own drawing, same scale, places, sizes and colours: everything moves between the nodes with the cars'
## drawn (interpolated) positions, the map turns with the road direction interpolated between two nodes, the road goes through
## every node instead of every 16th, the board is a shader (hud_map_board.gdshader) instead of 'mpbd', dots and
## arrows are antialiased shapes instead of rects, 'pos1', 'aro1' and 'aru1'. The game's way:
## Buffer and placement (FACTS, static reading): 0x31cb4 draws into its own 116 x 142 buffer [0x14584] (created at
## 0x5bb06; 320x200: 58 x 54) with origin (2, 2), and both views blit that buffer to the screen at (518, 304)
## (0x81280 at 0x31bdf in the cockpit, 0x31634 outside; 320x200: (259, 126)), only while [0x4b988] (map on) is set.
## The shape header's own position of 'mpbd' (510, 303) is not used: 0x814e0 draws it at the given (2, 2), so the
## board's top left lands at (520, 306). Background by view (0x31dad): outside the cockpit (camera mode != 0, or
## the dashboard off with F9, [0x4ba2c]) the board 'mpbd'; in the cockpit view the 113 x 140 crop [0x14580] of the
## dashboard at (520, 306), grabbed by the dashboard redraw 0x30094 (0x300f9) and darkened there by two passes of the
## polygon shader 0x8a0cf over the whole crop with the shade table 0x18118 (set at 0x55c60 from 0x89f98: every
## palette colour × 0x9999/65536 = 0.6, nearest palette entry). Before the first grab ([0x4ba0c] = 0) nothing is
## blitted there. Then (both views) two 1-pixel outlines (1, 1)-(114, 140) and (0, 0)-(115, 141) in buffer pixels,
## colour [0x4ba08] = nearest to VGA (26, 26, 26) (0x55c24): a 2-pixel grey frame round the buffer that covers the
## board's last 4 columns and rows. ASSUMED: the nearest-palette rounding of the shade is ignored (Reloaded
## multiplies by 0.6 × 0.6); the frame colour is shown as (104, 104, 104).
## In the board (all coordinates below are relative to the buffer origin (2, 2)):
## - Road: lines through the nodes player node + 16 i, i = -29 .. 30 (tables 0xa6b8 / 0xa6dc by track number
##   [0x4da12]; TR1: -19 .. 20 with 13.5 nodes per step (i × 0x6c >> 3, 0x32079); TR7: -31 .. 32), white
##   ([0x5d5c4] = VGA (63, 63, 63)), centred at (+0x38, +0x45). Open roads (0x32099): a node < 0 is clamped to 0,
##   a node past E + 60 to E + 60, E = word table 0xaab4 + 6 × track + 2 × stage (CY 1740 1580 2020, CL 1740 1660
##   1660, AL 1900 2132 1988) = node count - 180 on all nine stages = finish segment [0x5c164] + 1; the road
##   ends 60 nodes past it. Circuits wrap (+ node count [0x4ba00]).
## - Finish (0x321e4): a short red line ([0x5d5a4] = VGA (63, 0, 0)) across the road at node E (circuits: 0),
##   direction from E to E + 8; its length (about 2 px each side, 0x323ca) is approximated here.
## - Cars (0x32455): racer slots n - 1 down to 0 (n = 1 single race, 2 head-to-head, 8 tournament: [0x4da20]),
##   so the player (slot 0) last, on top; traffic is never drawn. A car is placed at its NODE (+0x48), not at its
##   position. If its node is within MAP_NODE_RANGE of the player's (480; TR1 256, TR7 512; table 0xa694 ->
##   [0x4b98c]) and it lands within |x| < 56, |y| < 61 of the centre (+0x38, +0x46), 0x32ac0 draws a dot in the
##   slot's colour (MAP_SLOT_COLOURS): a 7 x 5 rect from (x - 3, y - 3), 3-px rows at y - 4 and y + 2, then
##   'pos1' (a ring) at (x - 4, y - 5): 7 x 7 in a 9 x 9 ring around pixel (x, y - 1), so exactly on the road line,
##   whose centre is one row higher (0x45). Otherwise an arrow: a triangle in the slot's colour plus 'aro1' at the
##   bottom (y 0x83, pointing down) for a car behind the player, or 'aru1' at the top (y 0, pointing up) for one
##   ahead; x 0x5b head-to-head, else 0x60 - 13 × slot. Behind: head-to-head = the player's race position
##   [0x4b8c8] is 1, else the car's position [0x4bd33 + slot] > the player's. Reloaded: the race positions of
##   race_order.gd (`race`; without it: further along the road, circuits the shorter way round).
## - Police (0x328ed): only head-to-head with police ([0x4dd08]), slot 2 car flag +0x51a & 4, within 320 nodes
##   and |x| < 56, |y| < 68: a dot blinking between the slot-0 colour and index 252 (counter [0x4ba04] 0..10 per
##   map draw, > 5 = slot 0's colour); never an arrow. Reloaded counts at a fixed MAP_BLINK_HZ (ASSUMED rate).
## The M key (FACTS, static reading): 0x2f644 (called by both HUD draws, i.e. in every view, once per drawn
## frame) toggles [0x4b988] = 1 - [0x4b988] on a key press (debounce [0xa9a0]: once per press). The key is the
## configurable map key, word [0x7cb62] (controls menu), default 'M' (0x39ba5; English and German), turned into
## a scan code at 0x36c05 -> [0x4d950], tested in the key table 0x17ac8; or a joystick button ([0x4f1d8],
## [0x4f274] & 2, not ported). Two states only, one flag for all views: the state carries over between views.
## The race display setup 0x5ba1c sets it to 1 (0x5ba52), so every race starts with the map on. Turning it off
## sets [0x4b8d4], which makes the cockpit redraw the whole dashboard (0x30094) where the map was; outside the
## cockpit 0x2f84c repaints the area. While the map is on, the cockpit's gear lever (0x2e522) is not animated: the
## map covers it (Cockpit.map_on). Reloaded keeps the state over car resets and track changes (it has no race
## restart); --nomap starts with it off.
const MAP_BUF_AT := Vector2(518, 304)      # screen position of the buffer (0x31634 / 0x31bdf)
const MAP_BUF_SIZE := Vector2(116, 142)    # buffer size (0x5bb06)
const MAP_ORIGIN := Vector2(2, 2)          # buffer origin of the board and of everything below (0x31cc9)
const MAP_COCKPIT_CROP := Rect2(520, 306, 113, 140)   # dashboard crop [0x14580] (0x300db, 0x5bae2)
const MAP_COCKPIT_MARGIN := 6.0           # art rows kept free below a moved map (Reloaded; = the 6 columns right of it)
const MAP_COCKPIT_SHADE := 0.6 * 0.6      # two shade passes of × 0.6 (0x30128, 0x3019d; table 0x89f98(0x9999))
const MAP_FRAME_COLOR := Color8(104, 104, 104)        # [0x4ba08] = nearest to VGA (26, 26, 26)
const MAP_CENTRE := Vector2(56.5, 69.5)    # middle of pixel (56, 69): the player's place on the road line and its dot
const MAP_DOT_R := 3.5                     # 7 x 7 pixels of colour ...
const MAP_RIM := 1.0                       # ... in the 1-pixel ring 'pos1'
const MAP_RIM_COLOR := Color8(24, 24, 24)  # pos1, aro1, aru1
const MAP_LINE_W := 1.0                    # map pixels; at least MAP_LINE_MIN window pixels (Reloaded)
const MAP_LINE_MIN := 1.5
const MAP_BLINK_HZ := 30.0
const MAP_UNITS_PER_PX := 8.0
const MAP_LINE_COLOR := Color(1, 1, 1)
const MAP_STEPS := {"": [-29, 30, 16.0, 480], "TR1": [-19, 20, 13.5, 256], "TR7": [-31, 32, 16.0, 512]}
const MAP_PAST_FINISH := 60
const MAP_BOX := Vector2(56, 61)
const MAP_POLICE_BOX := Vector2(56, 68)
const MAP_POLICE_NODES := 320
const MAP_ARROW_Y := [131, 0]          # aro1 (behind, bottom), aru1 (ahead, top)
const MAP_ARROW := Vector2(11, 7)      # their size
## Colours of the car slots on the map. FACT (static reading): the map takes palette index [0x5d5e8 + slot],
## set at 0x55c6e: 245, 248, 240, 250, [0x5d5c4] (nearest to white), 249, 252, 251. The HUD loader 0x5f7c8
## queues entries 240 .. 252 from the EXE's data 0x16d18 (6-bit VGA, 0x5f8cc -> queue 0x55ea0), after the car
## loader 0x64e14 (police lights 250 .. 253) and the cockpit palette, flushed at 0x63791 (0x55f58 -> 0x84080,
## which keeps 6-bit × 4 as the 8-bit RGB). 245 (55,0,0) red, 248 (63,51,0) yellow, 240 (0,47,0) green,
## 250 (63,32,1) orange, 249 (36,1,49) purple, 252 (1,1,63) blue, 251 (0,63,63) cyan. ASSUMED: slot 4's
## nearest-to-white entry is shown as (63,63,63). Not ported: with police lights on, 0x66971 rewrites 250 .. 253
## every 15 ticks (red / blue from 0x16de0 / 0x16dec), which recolours slots 3, 6, 7.
const MAP_SLOT_COLOURS := [Color8(220, 0, 0), Color8(252, 204, 0), Color8(0, 188, 0), Color8(252, 128, 4),
		Color8(252, 252, 252), Color8(144, 4, 196), Color8(4, 4, 252), Color8(0, 252, 252)]
const MAP_INDEX_252 := Color8(4, 4, 252)
## Laps and race position (0x2e100, 0x2e368; toolkit docs/EXE.md "Race positions and results") come from the race's
## standings `race` (race_order.gd, main.gd): "LAP x/y" with y = the race's laps (race setup, --laps), the position
## "n/N" with N = the racers (duel n/2, single race n/8, time trial 1/1: the game's 1/2 or 2/2 there compares with the
## track record, which Reloaded has not). The game's bar art has the fixed label 'head' "/2"; Reloaded draws N.
## Without `race` (scripts that build the HUD alone): lap counted here, position 1 of 1.
## Scale of the tachometer and the map outside the cockpit view (Reloaded, not in the game): 1.0 = the game's size
## and layout. In the cockpit view the map keeps the dashboard art's scale.
const ELEMENT_SCALE_DEFAULT := 0.65
const ELEMENT_SCALE_MIN := 0.4
const ELEMENT_SCALE_MAX := 1.0

var info := {}                 # shape name -> {x, y, w, h}
var tex := {}                  # shape name -> ImageTexture (SHAPES)
var pause_lang := "en"         # PAUSE_TEXT: "de" when the HUD export comes from the German MASKHIG.FSH (hud.json "source")
var _granite: ImageTexture     # the pause box's background (_granite_tex)
var _font_upright: FontVariation   # the pause box's text: FONT_PATH emboldened like _font, not slanted (as the bitmap)
var _icons: Array[ImageTexture] = []     # the pictures of ICONS
var _font: FontVariation       # FONT_PATH slanted and emboldened
var _font_digits: FontVariation    # FONT_DIGITS_PATH slanted
var _k := 1.0                  # the bar: 640x480 pixels -> window pixels (_draw)
var _o := Vector2.ZERO         # its top left corner in the window
var hint := ""                 # why there is no HUD (status line), "" = fine
var car: CarModel
var road: TrackRoad
var exterior := true           # tachometer and the map's board: every view except the cockpit (mode 0)
var cockpit: Cockpit           # main.gd: the cockpit overlay (dashboard art for the map's background, gear lever)
var map_on := true :           # [0x4b988], toggled with M (see the map notes)
	set(v):
		map_on = v
		if cockpit != null: cockpit.map_on = v
		queue_redraw()
var _map_k := 1.0              # scale of the map buffer on screen (640x480 pixels -> window pixels)
var debug_label: DebugOverlay  # Reloaded's debug overlay (main.gd), cycled with F3, kept below the bar
var clock := 0.0               # race time in seconds: the race clock - 300 with the race simulation, else since
							   # the last reset
var start: RaceStart           # main.gd's race start (race clock, start lights); null or disabled = own clock
var lap := 1                   # circuits: current lap (car +0x50), counted here from the segment wrap
var lap_start := 0.0           # clock at the start of the current lap
var best_lap := -1.0           # circuits: best lap time of this run (grey clock), -1 = none yet
var _last_seg := -1
var _fresh := true             # first update after a reset
var _lap_valid := false        # the current lap began at the line or at the race start (else no best lap)
var _map: Control              # child with clip_contents: the map's frame, lines and dots
var _map_up := 0.0             # cockpit view: art rows the map is moved up (Cockpit.zoom cuts the rows below)
var _board: ColorRect          # its background outside the cockpit view (hud_map_board.gdshader), behind it
var _road_pts := PackedVector2Array()    # the nodes (x, z) of _road_for; circuits: continued past the line for the wrap
var _road_for: TrackRoad
## Cars on the map (main.gd, per frame): [{car: CarModel, slot: int (race slot, 0 = player), police: bool}].
## Racers are the entries without police; empty = the player alone. Traffic never appears (as in the game).
var map_cars: Array = []
var race: RaceOrder = null     # the race's standings (main.gd): laps, lap times, positions
var _police_blink := 0.0       # [0x4ba04], 0 .. 11
## Tachometer and map size (main.gd's "HUD scale" slider); the bar and the start lights are not scaled.
var element_scale := ELEMENT_SCALE_DEFAULT :
	set(v): element_scale = clampf(v, ELEMENT_SCALE_MIN, ELEMENT_SCALE_MAX); queue_redraw()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = ART_FILTER
	_map = Control.new(); _map.clip_contents = true; _map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_map)
	_map.draw.connect(_draw_map)
	_board = ColorRect.new(); _board.mouse_filter = Control.MOUSE_FILTER_IGNORE; _board.show_behind_parent = true
	var m := ShaderMaterial.new(); m.shader = preload("res://src/ui/hud_map_board.gdshader")
	m.set_shader_parameter("buffer_size", MAP_BUF_SIZE); m.set_shader_parameter("origin", MAP_ORIGIN)
	_board.material = m
	_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map.add_child(_board)
	_font = _bar_font(FONT_PATH, FONT_BOLD); _font_digits = _bar_font(FONT_DIGITS_PATH, 0.0)
	_font_upright = FontVariation.new(); _font_upright.base_font = _font.base_font; _font_upright.variation_embolden = FONT_BOLD
	hint = load_art()
	if "--nomap" in OS.get_cmdline_user_args(): map_on = false
	if "--nohud" in OS.get_cmdline_user_args(): visible = false   # the HUD off at startup, as F8 (screenshots)

static func _bar_font(path: String, bold: float) -> FontVariation:
	var f := FontVariation.new(); f.base_font = load(path); f.variation_embolden = bold
	f.variation_transform = Transform2D(Vector2(1.0, FONT_SLANT), Vector2(0.0, 1.0), Vector2.ZERO)
	return f

## Loads the exported HUD archive. Returns "" or the reason why there is none.
func load_art() -> String:
	info = {}; tex.clear(); _icons.clear(); pause_lang = "en"
	var path := HUD_DIR + "/hud.json"
	if not FileAccess.file_exists(path):
		return "No game HUD (%s missing):\npython3 toolkit/nfsse/maskhi.py <game>/SIMDATA/MISC/MASKHI.FSH gamedata/cars/hud" % \
				ProjectSettings.globalize_path(path)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY: return "Cannot read HUD JSON: " + path
	var shapes: Dictionary = (data as Dictionary).get("shapes", {})
	var art := {}
	for n: String in SHAPES + ["stat", "segt"]:
		var file := str((shapes.get(n, {}) as Dictionary).get("file", ""))
		var img := Image.load_from_file(ProjectSettings.globalize_path("%s/%s" % [HUD_DIR, file])) if file != "" else null
		if img == null or img.is_empty(): return "HUD image missing: " + n
		art[n] = img
	for n: String in SHAPES:
		(art[n] as Image).fix_alpha_edges()
		tex[n] = ImageTexture.create_from_image(art[n])
	for ic: Array in ICONS:          # the picture inside the frame, as its own texture (no neighbours through the filter)
		var at := Vector2i(int(ic[2]) + 1, ICON_Y + 1) - (ic[1] as Vector2i)
		_icons.append(ImageTexture.create_from_image((art[ic[0]] as Image).get_region(Rect2i(at, Vector2i.ONE * (ICON_SIZE - 2)))))
	if str((data as Dictionary).get("source", "")).to_upper().begins_with("MASKHIG"): pause_lang = "de"
	info = shapes
	return ""

## Every glyph the race can draw rendered into the fonts' textures ahead (main.gd _warm_up; once per program start): the bar's
## digits and labels, the pause box and the results table (results.gd, the same font as `_font`). Distance field glyphs cost
## about 4 ms each when first drawn.
func warm_up() -> void:
	var ts := TextServerManager.get_primary_interface()
	var ascii := ""
	for c in range(33, 127): ascii += char(c)
	for e: Array in [[_font_digits, GLYPHS + "/"], [_font, ascii], [_font_upright, "".join(PAUSE_TEXT[pause_lang])]]:
		var rid: RID = (e[0] as Font).get_rids()[0]
		for ch: String in e[1]:       # renders the glyph and uploads its texture
			ts.font_get_glyph_texture_rid(rid, Vector2i(FONT_PX, 0), ts.font_get_glyph_index(rid, FONT_PX, ch.unicode_at(0), 0))

func loaded() -> bool:
	return not info.is_empty()

## Back to the start (car reset, track change): the clock and the lap count start again.
func reset() -> void:
	clock = 0.0; lap = 1; lap_start = 0.0; best_lap = -1.0; _last_seg = -1; _fresh = true

## Per drawn frame from main.gd: the clock runs with the simulated time.
func step(dt: float, c: CarModel, r: TrackRoad, outside: bool) -> void:
	car = c; road = r; exterior = outside
	if start != null and start.enabled: clock = start.race_time()
	else: clock += dt
	var me: RaceOrder.Racer = race.racer(car) if race != null else null
	if me != null:
		# laps, the lap's start and the best lap from the race's standings; in a race the clock stops at the finish
		if me.finished() and start != null and start.enabled: clock = me.finish
		lap = me.lap; lap_start = me.lap_start(); best_lap = me.best_lap()
		if me.finished() and road != null and road.closed:      # the last lap's time stays
			var n := me.splits.size()
			lap_start = me.splits[n - 2] if n >= 2 else 0.0
		_last_seg = car.segment
	elif road != null and road.closed:
		var s := car.segment
		if _fresh: _lap_valid = s <= CarModel.START_NODE + 1    # reset to the start; --seg starts mid-lap
		# a lap: the segment wraps from the last quarter of the circuit into the first one
		if _last_seg >= 0 and _last_seg > road.count * 0.75 and s < road.count * 0.25:
			var t := clock - lap_start
			if _lap_valid and (best_lap < 0.0 or t < best_lap): best_lap = t
			lap += 1; lap_start = clock; _lap_valid = true
		_last_seg = s
	_fresh = false
	_police_blink = fmod(_police_blink + dt * MAP_BLINK_HZ, 11.0)
	if debug_label != null: debug_label.top = bar_bottom()
	if visible:
		queue_redraw(); _map.queue_redraw()

func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo: return
	if k.physical_keycode == KEY_F3 and debug_label != null: debug_label.cycle()
	if k.physical_keycode == KEY_F8: visible = not visible
	if k.physical_keycode == KEY_M: map_on = not map_on        # the game's map key (0x2f76c)

## Screen y of the bar's bottom edge (start lights included), 0 when the HUD is hidden or has no art.
func bar_bottom() -> float:
	if not visible or not loaded(): return 0.0
	var f := _frame()
	return ceilf((f[1] as Vector2).y + BAR_ROWS * float(f[0]))

## The 640x480 frame: scale k, its top-left corner, and D = the extra width beyond 4:3 in 640x480 pixels.
func _frame() -> Array:
	var w := get_viewport_rect().size
	var k := minf(w.x / ART_SIZE.x, w.y / ART_SIZE.y)
	return [k, Vector2(0.0, (w.y - ART_SIZE.y * k) * 0.5), maxf(w.x / k - ART_SIZE.x, 0.0)]

var _shift: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]

func _draw() -> void:
	if not loaded() or car == null:
		_map.visible = false; return
	var f := _frame(); var k: float = f[0]; var o: Vector2 = f[1]; var d: float = f[2]
	for g in 6: _shift[g] = GROUP_SHIFT[g] * d / GROUP_REF_D
	_k = k; _o = o
	if start != null and start.lights_shown():
		draw_set_transform(o, 0.0, Vector2(k, k))
		_lights(d)
	else: _bar(d)
	var es := element_scale
	if exterior and tex.has("tach"):
		var ts: Dictionary = info["tach"]
		var tp := Vector2(float(ts["x"]), float(ts["y"]) + float(ts["h"]))      # pivot: bottom left
		draw_set_transform(o + tp * (1.0 - es) * k, 0.0, Vector2(k, k) * es)
		_tach()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var in_cockpit := not exterior and cockpit != null and cockpit.loaded()
	_map.visible = map_on and road != null and (in_cockpit or exterior)
	_board.visible = exterior
	if _map.visible and in_cockpit:
		# cockpit view: the buffer sits at (518, 304) of the dashboard art and scales with it (cockpit.gd
		# art_rect); no "HUD scale" and no wide-window shift, it covers the dashboard's own pixels. Reloaded: where
		# the window cuts the art's bottom rows (Cockpit.zoom), moved up until it is completely visible
		var a := cockpit.art_rect(); var kc := a.size.x / ART_SIZE.x
		_map_k = kc
		_map_up = maxf(MAP_BUF_AT.y + MAP_BUF_SIZE.y + MAP_COCKPIT_MARGIN - (get_viewport_rect().size.y - a.position.y) / kc, 0.0)
		_map.position = a.position + (MAP_BUF_AT - Vector2(0.0, _map_up)) * kc
		_map.size = MAP_BUF_SIZE * kc
	elif _map.visible:
		# outside the cockpit: the same place, moved with the bar's right group on wide windows (Reloaded) and
		# scaled by "HUD scale" about the buffer's bottom right corner (Reloaded)
		var mp := MAP_BUF_AT + Vector2(_shift[5], 0.0)
		var pv := mp + MAP_BUF_SIZE                                            # pivot: bottom right
		_map_k = k * es
		_map.position = o + (pv * (1.0 - es) + mp * es) * k
		_map.size = MAP_BUF_SIZE * k * es
	if _map.visible:          # whole window pixels: a clean frame
		var a1 := _map.position.round(); var b1 := (_map.position + _map.size).round()
		_map.position = a1; _map.size = b1 - a1

## The pause box onto `ci` (main.gd's pause_box, a sibling drawn after this HUD and shown with F8 off too) over the
## frozen picture; nothing else (the game dims nothing). Scaled with the 640x480 frame like the bar (no "HUD scale");
## on a window wider than 4:3 it moves with the screen's centre (+D / 2: the bar's middle group, the place the patch's
## centring gives it). Drawn whole pixels of the frame on whole window pixels, the granite one texel per frame pixel.
func draw_pause(ci: CanvasItem) -> void:
	var f := _frame(); var k: float = f[0]; var o: Vector2 = f[1]; var d: float = f[2]
	var at := PAUSE_AT + Vector2(d * 0.5, 0.0)
	var px := func(a: Vector2, b: Vector2) -> Rect2:       # box pixels a ... b -> a window rectangle on whole pixels
		var p0 := (o + (at + a) * k).round(); var p1 := (o + (at + b) * k).round()
		return Rect2(p0, p1 - p0)
	ci.draw_rect(px.call(Vector2.ZERO, PAUSE_SIZE), Color.BLACK)
	var fr := PAUSE_FRAME; var fw := maxf(roundf(k), 1.0) / k     # 1 frame pixel, at least 1 window pixel
	ci.draw_rect(px.call(Vector2(fr, fr), Vector2(PAUSE_SIZE.x - fr, fr + fw)), YELLOW)
	ci.draw_rect(px.call(Vector2(fr, PAUSE_SIZE.y - fr - fw), PAUSE_SIZE - Vector2(fr, fr)), YELLOW)
	ci.draw_rect(px.call(Vector2(fr, fr), Vector2(fr + fw, PAUSE_SIZE.y - fr)), YELLOW)
	ci.draw_rect(px.call(Vector2(PAUSE_SIZE.x - fr - fw, fr), PAUSE_SIZE - Vector2(fr, fr)), YELLOW)
	var g := PAUSE_GRANITE
	var gr: Rect2 = px.call(Vector2(g, g), PAUSE_SIZE - Vector2(g, g))
	ci.draw_texture_rect(_granite_tex(Vector2i(gr.size)), gr, false)
	var txt: Array = PAUSE_TEXT[pause_lang]
	_pause_line(ci, str(txt[0]), at, PAUSE_TITLE, 0.0, o, k)
	var lines := _wrap(str(txt[1]))
	var y0 := -PAUSE_LINE_GAP * (lines.size() - 1) * 0.5        # two lines: around the one line's baseline
	for i in lines.size(): _pause_line(ci, lines[i], at, PAUSE_LINE, y0 + PAUSE_LINE_GAP * i, o, k)

## One line of the pause box: centred on spec x, its baseline at spec y + dy, em spec[2], spec[3] between the letters;
## per letter the black drop shadow first (PAUSE_SHADOW), then YELLOW.
func _pause_line(ci: CanvasItem, t: String, at: Vector2, spec: Array, dy: float, o: Vector2, k: float) -> void:
	var em: float = spec[2]; var sp: float = spec[3]
	var x := float(spec[0]) - _line_w(t, em, sp) * 0.5
	var s := Vector2.ONE * em * k / FONT_PX
	for ch in t:
		var p := o + (at + Vector2(x, float(spec[1]) + dy)) * k
		ci.draw_set_transform(p + PAUSE_SHADOW * k, 0.0, s)
		ci.draw_char(_font_upright, Vector2.ZERO, ch, FONT_PX, Color.BLACK)
		ci.draw_set_transform(p, 0.0, s)
		ci.draw_char(_font_upright, Vector2.ZERO, ch, FONT_PX, YELLOW)
		x += _font_upright.get_char_size(ch.unicode_at(0), FONT_PX).x * em / FONT_PX + sp
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Width of a pause box line (640x480 pixels) at em `em` with `sp` between the letters.
func _line_w(t: String, em: float, sp: float) -> float:
	var w := 0.0
	for ch in t: w += _font_upright.get_char_size(ch.unicode_at(0), FONT_PX).x * em / FONT_PX
	return w + sp * maxi(t.length() - 1, 0)

## `t` in lines no wider than PAUSE_TEXT_W at the second line's size (broken at spaces).
func _wrap(t: String) -> PackedStringArray:
	var out := PackedStringArray(); var cur := ""
	for word in t.split(" "):
		var next := word if cur == "" else cur + " " + word
		if cur != "" and _line_w(next, PAUSE_LINE[2], PAUSE_LINE[3]) > PAUSE_TEXT_W:
			out.append(cur); cur = word
		else: cur = next
	out.append(cur)
	return out

## The granite of the pause box: PAUSE_GREY by PAUSE_GREY_SHARE (fixed seed) per 640x480 pixel, scaled to `out` window
## pixels as blocks (nearest; the HUD's linear filter would blur it), built again only when the size changes.
func _granite_tex(out: Vector2i) -> ImageTexture:
	if _granite != null and Vector2i(_granite.get_size()) == out: return _granite
	var sz := Vector2i(PAUSE_SIZE - Vector2.ONE * PAUSE_GRANITE * 2.0)
	var img := Image.create(sz.x, sz.y, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new(); rng.seed = 0x7061
	for y in sz.y:
		for x in sz.x:
			var r := rng.randf(); var v: int = PAUSE_GREY[0]
			for i in range(1, PAUSE_GREY.size()):
				if r < PAUSE_GREY_SHARE[i]: v = PAUSE_GREY[i]; break
				r -= PAUSE_GREY_SHARE[i]
			img.set_pixel(x, y, Color8(v, v, v))
	img.resize(maxi(out.x, 1), maxi(out.y, 1), Image.INTERPOLATE_NEAREST)
	_granite = ImageTexture.create_from_image(img)
	return _granite

# --- the bar ---

## Drawn in window pixels (Reloaded); on a window wider than 4:3 the groups move apart (_shift) on the black bar.
func _bar(d: float) -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_rect(0.0, 0.0, ART_SIZE.x + d, BAR_ROWS, Color.BLACK)
	_rect(0.0, EDGE_Y, ART_SIZE.x + d, BAR_ROWS, GREY)
	for i in ICONS.size(): _icon(i)
	var circuit := road != null and road.closed
	for p: Vector2 in DOTS_GRY: _dot(p, 0, DOT_R_GRY, GREY)
	for p: Vector2 in DOTS_YEL: _dot(p, 1, DOT_R_YEL, YELLOW)
	var dx := _shift[4]
	if circuit:
		for i in 3: _char("LAP"[i], Vector2(LAP_X + dx, LAP_Y[i]), LAP_EM, YELLOW, false)
		_char("/", Vector2(SLASH_LAP_X + dx, SLASH_Y), SLASH_EM, YELLOW)
	else:
		for i in 5: _char("MILES"[i], Vector2(MILES_X[i] + dx, MILES_Y), MILES_EM, YELLOW, false)
		_dot(DOT_MILES, 4, DOT_R_YEL, YELLOW)
	_char("/", Vector2(SLASH_POS_X + _shift[5], SLASH_Y), SLASH_EM, YELLOW)
	_digits("yel", racers(), 1, float(RACERS_AT[0]) + _shift[5], RACERS_AT[1], 0.0)
	# reference time (grey): circuits [0x5c20c] (Reloaded: the best lap of this run), open roads the record
	# of the track section from the records table [0x76ce4] (not in Reloaded: left blank)
	if circuit and best_lap >= 0.0: _clock("gry", best_lap, CLOCK_GRY)
	# race time (yellow): open roads the race clock, circuits the time of the current lap (0x30da8)
	if start == null or not start.enabled or start.clock >= RaceStart.CLOCK_DIGITS:
		_clock("yel", clock - lap_start if circuit else clock, CLOCK_YEL)
	_speed()
	var gx := float(GEAR_AT[0]) + _shift[GEAR_AT[2]]
	_glyph("yel", 10 if car.gear == -2 else (11 if car.gear == -1 else clampi(car.gear + 1, 0, 9)), gx, GEAR_AT[1])
	if circuit: _laps()
	else: _miles()
	_digits("yel", position(), 1, float(POS_AT[0]) + _shift[POS_AT[2]], POS_AT[1], 0.0)

## The player's race position (0x2e368) and the number of racers.
func position() -> int:
	return race.place(car) if race != null and race.racer(car) != null else 1

func racers() -> int:
	return maxi(race.racers.size(), 1) if race != null else 1

## Circuits: the race's laps (RaceOrder.LAPS_DEFAULT without a race or with none set).
func total_laps() -> int:
	return race.laps if race != null and race.laps > 0 else RaceOrder.LAPS_DEFAULT

## Start lights (0x2dbbc, 640x480 branch): a black strip over the bar's 32 rows (fill [0x5d5c8]), five lamps at
## x = 130 i, y = 1. On a window wider than 4:3 the lamps and their step are stretched by the width like the
## Enhanced patch does (hud.py keeps 3 columns at each edge and stretches the middle; exe.py scales the step).
func _lights(d: float) -> void:
	var sx := (ART_SIZE.x + d) / ART_SIZE.x
	draw_rect(Rect2(0.0, 0.0, ART_SIZE.x + d, 32.0), Color.BLACK)
	var step := roundf(RaceStart.LAMP_X_STEP * sx)
	for i in RaceStart.LAMPS:
		var n := start.lamp(i)
		if not tex.has(n): continue
		var t: Texture2D = tex[n]
		var w := float(t.get_width()); var h := float(t.get_height()); var nw := roundf(w * sx)
		var x := step * i; var y := RaceStart.LAMP_Y
		draw_texture_rect_region(t, Rect2(x, y, 3.0, h), Rect2(0.0, 0.0, 3.0, h))
		draw_texture_rect_region(t, Rect2(x + 3.0, y, nw - 6.0, h), Rect2(3.0, 0.0, w - 6.0, h))
		draw_texture_rect_region(t, Rect2(x + nw - 3.0, y, 3.0, h), Rect2(w - 3.0, 0.0, 3.0, h))

## A filled rectangle between two corners of the 640x480 screen, on whole window pixels.
func _rect(x0: float, y0: float, x1: float, y1: float, col: Color) -> void:
	var a := (_o + Vector2(x0, y0) * _k).round(); var b := (_o + Vector2(x1, y1) * _k).round()
	draw_rect(Rect2(a, b - a), col)

## An icon of ICONS: the game's picture in a frame, and the underline from the frame to the right.
func _icon(i: int) -> void:
	var ic: Array = ICONS[i]; var dx := _shift[ic[4]]; var col: Color = ic[5]
	var w := maxf(roundf(_k), 1.0)                   # 1 pixel of the 640x480 screen
	var a := (_o + Vector2(int(ic[2]) + dx, ICON_Y) * _k).round()
	var s := Vector2.ONE * roundf(ICON_SIZE * _k)
	draw_rect(Rect2(a, s), col)
	draw_texture_rect(_icons[i], Rect2(a + Vector2(w, w), s - Vector2(w, w) * 2.0), false)
	var x1 := roundf(_o.x + (int(ic[3]) + dx) * _k)
	draw_rect(Rect2(a.x + s.x, roundf(_o.y + UNDERLINE_Y * _k), x1 - a.x - s.x, w), col)

## A round dot with the highlight, centre p on the 640x480 screen (moved with group g).
func _dot(p: Vector2, g: int, r: float, col: Color) -> void:
	var c := _o + (p + Vector2(_shift[g], 0.0)) * _k
	_disc(self, c + HILITE_DOT * _k, r * _k, Color.WHITE)
	_disc(self, c, r * _k, col)

## An antialiased disc of radius r (window pixels); Godot adds the soft edge outside the radius, hence the - 0.3.
static func _disc(ci: CanvasItem, c: Vector2, r: float, col: Color) -> void:
	ci.draw_circle(c, maxf(r - 0.3, 0.5), col, true, -1.0, true)

## A character of the bar's font with its origin (left end of the baseline) at p on the 640x480 screen; em = its size.
func _char(ch: String, p: Vector2, em: Vector2, col: Color, hilite := true) -> void:
	var o := _o + p * _k
	var s := em * _k / FONT_PX
	if hilite:
		draw_set_transform(o + HILITE * _k, 0.0, s)
		draw_char(_font_digits, Vector2.ZERO, ch, FONT_PX, Color.WHITE)
	draw_set_transform(o, 0.0, s)
	draw_char(_font_digits if hilite else _font, Vector2.ZERO, ch, FONT_PX, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Glyph i of GLYPHS (a digit, 10 = R, 11 = N) in digit font `font`, the cell's top-left corner at (x, y) (0x81214 draws
## at the given point).
func _glyph(font: String, i: int, x: float, y: float) -> void:
	var f: Array = FONTS[font]; var em: float = f[1]
	_char(GLYPHS[i], Vector2(x + float(f[3][i]), y + float(f[2])), Vector2(em * float(GLYPH_W[i]), em), f[0])

## `count` digits of v (the lowest ones, leading zeros drawn: 0x2d47c) from x to the right.
func _digits(font: String, v: int, count: int, x: float, y: float, step: float) -> void:
	for i in range(count - 1, -1, -1):
		_glyph(font, v % 10, x + step * i, y)
		@warning_ignore("integer_division")
		v = v / 10

## mm:ss.t as 0x2d5dc / 0x2d6b4 draw it: minutes 2 digits, gap, seconds 2 digits, gap, tenths.
func _clock(font: String, seconds: float, at: Array) -> void:
	var t := maxi(int(seconds * CLOCK_HZ), 0)
	@warning_ignore("integer_division")
	var mm := t / 3600
	@warning_ignore("integer_division")
	var ss := (t % 3600) / 60
	@warning_ignore("integer_division")
	var tt := (t % 60) / 6
	var step := float(at[2]); var gap := float(at[3])
	var x := float(at[0]) + _shift[at[4]]; var y := float(at[1])
	_digits(font, mm, 2, x, y, step)
	x += 2.0 * step + gap; _digits(font, ss, 2, x, y, step)
	x += 2.0 * step + gap; _digits(font, tt, 1, x, y, step)

## Speed in mph, three red digits, leading zeros blank except the last (0x2ddc0).
func _speed() -> void:
	var v := int(absf(car.v_long) * MPH_PER_MPS)
	var x := float(SPEED_AT[0]) + _shift[SPEED_AT[3]]
	var lead := true
	@warning_ignore("integer_division")
	var dig := [v / 100 % 10, v / 10 % 10, v % 10]
	for i in 3:
		var dv: int = dig[i]
		if dv != 0 or i == 2 or not lead: _glyph("red", dv, x, SPEED_AT[1]); lead = false
		x += float(SPEED_AT[2])

## Open roads: remaining distance in tenths of a mile, one digit, the bar's '.', one digit (0x2df78).
## Counted to the finish line [0x5c164] (race_end.gd), not to the end of the road data.
func _miles() -> void:
	var left := 0
	if road != null:
		var fin := RaceEnd.finish_segment(road)
		@warning_ignore("integer_division")
		left = (fin - car.segment) * MILES_NUM / MILES_DEN + 1 if fin > car.segment else 0
	var x := float(MILES_AT[0]) + _shift[MILES_AT[4]]
	@warning_ignore("integer_division")
	_glyph("yel", mini(left / 10, 9), x, MILES_AT[1])
	_glyph("yel", left % 10, x + float(MILES_AT[2] + MILES_AT[3]), MILES_AT[1])

## Circuits: lap, the label's '/', total laps (0x2e100); one digit right-aligned, two from x.
func _laps() -> void:
	var dx := _shift[LAPS_AT[4]]; var x := float(LAPS_AT[0]) + dx; var y := float(LAPS_AT[1])
	var step := float(LAPS_AT[2])
	var tl := total_laps()
	var l := clampi(lap, 1, tl)
	if l >= 10: _digits("yel", l, 2, x, y, step)
	else: _digits("yel", l, 1, x + step, y, step)
	_digits("yel", tl, 2 if tl >= 10 else 1, float(LAPS_AT[3]) + dx, y, step)

# --- tachometer (exterior views) ---

func _tach() -> void:
	if not tex.has("tach"): return
	var s: Dictionary = info["tach"]
	var x := float(s["x"]); var y := float(s["y"])
	draw_texture(tex["tach"], Vector2(x, y))
	@warning_ignore("integer_division")
	var c := Vector2i(int(s["w"]) / 2 + int(s["x"]), int(s["h"]) / 2 + int(s["y"]))
	@warning_ignore("integer_division")
	var hw := int(s["w"]) / 2
	@warning_ignore("integer_division")
	var r := hw - hw / 4                                  # 3/4 of the half width (0x5f3cf)
	var red := maxi(int(car.p.get("redline", 6000.0)), 1)
	var rpm := mini(car.rpm, red + TACH_OVER)
	@warning_ignore("integer_division")
	var a := TACH_A0 + rpm * TACH_SPAN / red
	var th := float(a) * TAU / 1024.0
	var tip := c + Vector2i(roundi(r * cos(th)), roundi(r * sin(th)))
	@warning_ignore("integer_division")
	var mid := (c + tip) / 2
	@warning_ignore("integer_division")
	var q := (c + mid) / 2
	for off in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1)]:
		draw_line(Vector2(tip) + off + Vector2(0.5, 0.5), Vector2(q) + off + Vector2(0.5, 0.5), NEEDLE_COLOR, 1.0)

# --- map (all views; board outside the cockpit, darkened dashboard in it), drawn by the clipping child _map ---

## Drawn in window pixels (Reloaded): under a scale the antialiased edges would be scaled too.
func _draw_map() -> void:
	if road == null or car == null: return
	var k := _map_k
	if not exterior and cockpit != null and cockpit.loaded():
		# cockpit: the darkened dashboard crop (0x31dd6), a copy of the art under it (also under a moved map: there
		# it can reach the windscreen, where the 3D view is darkened the same way)
		var dash: Texture2D = cockpit.tex.get("dash")
		if dash != null:
			var sh := MAP_COCKPIT_SHADE
			var crop := MAP_COCKPIT_CROP; crop.position.y -= _map_up
			var at := cockpit.art_rect().position + crop.position * k - _map.position
			if _map_up > 0.0: _map.draw_rect(Rect2(at, crop.size * k), Color(0, 0, 0, 1.0 - sh))
			_map.draw_texture_rect_region(dash, Rect2(at, crop.size * k), crop, Color(sh, sh, sh))
	# the player's place: a fractional node; the map turns with the road's direction there and is centred on it
	var f := _road_f(car)
	var i0 := floori(f)
	var h := lerp_angle(road.heading[road.node(i0)], road.heading[road.node(i0 + 1)], f - i0)
	var s := k / MAP_UNITS_PER_PX
	var xf := Transform2D(Vector2(-cos(h), -sin(h)) * s, Vector2(sin(h), -cos(h)) * s, Vector2.ZERO)   # right = +x, ahead = -y
	xf.origin = (MAP_ORIGIN + MAP_CENTRE) * k - xf * _road_at(f)
	var st: Array = MAP_STEPS.get(road.track_name.to_upper(), MAP_STEPS[""])
	var lw := maxf(MAP_LINE_W * k, MAP_LINE_MIN)
	var pts := xf * _road_line(f + int(st[0]) * float(st[2]), f + int(st[1]) * float(st[2]))
	if pts.size() > 1: _map.draw_polyline(pts, MAP_LINE_COLOR, lw, true)
	# finish line across the road at E (circuits: node 0)
	var e := 0 if road.closed else finish_node()
	var ce := xf * _road_at(e)
	var across := (xf * _road_at(e + 8) - ce).normalized().orthogonal() * 2.0 * k
	_map.draw_line(ce - across, ce + across, NEEDLE_COLOR, lw, true)
	# cars: racers from the highest slot down to the player (slot 0) on top
	var racers: Array = []; var police: Dictionary = {}
	for e2: Dictionary in map_cars:
		if e2.get("police", false): police = e2
		else: racers.append(e2)
	if racers.is_empty(): racers = [{"car": car, "slot": 0}]
	racers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.slot) > int(b.slot))
	var mode := 0 if racers.size() == 1 else (1 if racers.size() == 2 else 2)   # [0x4da20]
	var mid := (MAP_ORIGIN + MAP_CENTRE) * k
	for e2: Dictionary in racers:
		var c: CarModel = e2.car; var slot := int(e2.slot)
		var col: Color = MAP_SLOT_COLOURS[slot % MAP_SLOT_COLOURS.size()]
		var d := _node_gap(c.segment, car.segment)
		var p := xf * _road_at(_road_f(c))
		var q := (p - mid).abs() / k
		if absi(d) <= int(st[3]) and q.x < MAP_BOX.x and q.y < MAP_BOX.y: _map_dot(p, col)
		# off the map: arrow at the bottom (car behind the player in the race order) or at the top (ahead)
		else: _map_arrow(0x5b if mode == 1 else 0x60 - 13 * slot, _behind(c, d), col)
	# police: head-to-head only, a blinking dot, no arrow
	if mode == 1 and not police.is_empty():
		var pc: CarModel = police.car
		var p := xf * _road_at(_road_f(pc))
		var q := (p - mid).abs() / k
		if absi(_node_gap(pc.segment, car.segment)) < MAP_POLICE_NODES and q.x < MAP_POLICE_BOX.x and q.y < MAP_POLICE_BOX.y:
			_map_dot(p, MAP_SLOT_COLOURS[0] if _police_blink >= 6.0 else MAP_INDEX_252)
	# the 2-pixel frame (0x31e34, 0x31e7f): outlines (1, 1)-(114, 140) and (0, 0)-(115, 141) of the buffer; drawn last
	# (the game: before the road, whose lines are clipped to the board)
	var w := maxf(roundf(2.0 * k), 1.0); var z := _map.size
	for r: Rect2 in [Rect2(0, 0, z.x, w), Rect2(0, z.y - w, z.x, w), Rect2(0, w, w, z.y - 2.0 * w), Rect2(z.x - w, w, w, z.y - 2.0 * w)]:
		_map.draw_rect(r, MAP_FRAME_COLOR)

## Car `c` behind the player for the map's arrows: its race position after the player's (race_order.gd); without
## the race's standings by the node gap `d` along the road.
func _behind(c: CarModel, d: int) -> bool:
	if race != null and race.racer(c) != null and race.racer(car) != null: return race.place(c) > race.place(car)
	return d < 0

## Open roads: E of the map (EXE table 0xaab4 = finish segment [0x5c164] + 1, see the map notes).
func finish_node() -> int:
	return RaceEnd.finish_segment(road) + 1

## Nodes from `b` to `a` along the road; circuits the shorter way round. Positive = `a` ahead (the map's node range;
## ahead / behind without the race's standings, see the map notes).
func _node_gap(a: int, b: int) -> int:
	var d := a - b
	@warning_ignore("integer_division")
	var half := road.count / 2
	if road.closed: d = posmod(d + half, road.count) - half
	return d

## Place of car `c` along the road as a fractional node, from its drawn position (render_pos: between the last two
## physics ticks). along_f searches from the segment, so a segment change between two ticks makes no step.
func _road_f(c: CarModel) -> float:
	return road.along_f(c.segment, c.render_pos())

## The road (x, z) at a fractional node.
func _road_at(f: float) -> Vector2:
	var i := floori(f)
	var a := road.pos[road.node(i)]; var b := road.pos[road.node(i + 1)]
	return Vector2(a.x, a.z).lerp(Vector2(b.x, b.z), f - i)

## The road (x, z) from fractional node a to b: both ends and every node between them. Open roads: clamped to the
## first node and MAP_PAST_FINISH nodes past E; circuits: wrapped, one lap at most.
func _road_line(a: float, b: float) -> PackedVector2Array:
	if _road_for != road:
		_road_for = road; _road_pts.resize(0)
		for p in road.pos: _road_pts.append(Vector2(p.x, p.z))
		if road.closed: _road_pts.append_array(_road_pts.duplicate())
	if road.closed:
		b = minf(b, a + road.count)
		var lap0 := floorf(a / road.count) * road.count
		a -= lap0; b -= lap0
	else:
		var last := float(mini(finish_node() + MAP_PAST_FINISH, road.count - 1))
		a = clampf(a, 0.0, last); b = clampf(b, 0.0, last)
	var pts := PackedVector2Array()
	if b - a < 0.1: return pts
	pts.append(_road_at(a))
	pts.append_array(_road_pts.slice(floori(a + 0.05) + 1, ceili(b - 0.05)))      # no two points at the same place
	pts.append(_road_at(b))
	return pts

## A car dot at p (window pixels in _map), in the size of the game's (0x32ac0): a disc in a dark ring.
func _map_dot(p: Vector2, col: Color) -> void:
	_disc(_map, p, (MAP_DOT_R + MAP_RIM) * _map_k, MAP_RIM_COLOR)
	_disc(_map, p, MAP_DOT_R * _map_k, col)

## An arrow for a car off the map, in the place and size of 'aro1' (behind: bottom, pointing down) / 'aru1' (top, up).
func _map_arrow(x: float, behind: bool, col: Color) -> void:
	var k := _map_k; var a := MAP_ORIGIN + Vector2(x, MAP_ARROW_Y[0 if behind else 1]); var z := MAP_ARROW
	var base := 0.5 if behind else z.y - 0.5; var tip := z.y - 0.8 if behind else 0.8
	var tri := PackedVector2Array([(a + Vector2(0.9, base)) * k, (a + Vector2(z.x - 0.9, base)) * k, (a + Vector2(z.x * 0.5, tip)) * k])
	_map.draw_colored_polygon(tri, col)
	tri.append(tri[0])
	_map.draw_polyline(tri, MAP_RIM_COLOR, maxf(MAP_RIM * k, 1.0), true)
