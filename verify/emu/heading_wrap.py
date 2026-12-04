"""Heading pull 0x41565 where the node orientation wraps (phantom collision, TODO.md): one EXE tick with the car
rolled 10 units on nodes whose orientation crosses 180 degrees (the wrap of the -180..180 headings in the road
JSON) or 0/360 degrees (the wrap of the raw 14-bit TRI value), against neighbours without a wrap.
The EXE gives the small pull of the real step at every one of them: it never sees a step of a full turn.
CarModel._roll_pull takes the JSON headings unwrapped, so there the same tick turns the car by tens of degrees.
    python heading_wrap.py        (venv per verify/README.md; NFSSE_GAME with SIMDATA/MISC/<track>.TRI)"""
import math
from trk import *
CASES = (('TR1', 328), ('TR2', 411), ('TR2', 412), ('TR2', 479), ('TR2', 646), ('TR3', 655), ('TR4', 713),
         ('AL1', 2028), ('TR2', 194), ('TR4', 175), ('AL1', 44))
ROLL = 10.0
V = 30.0
for track, seg in CASES:
    res = []
    for roll in (0.0, ROLL):
        s = TSim(track=track, walls=False); s.place(seg, offset=0.0, ahead=1.0, v=V)
        s.p(0x14, int(roll * 65536))
        h0 = s.g(0x10)
        s.p(0x3b1, 0); s.p(0x3b9, 0)
        emu.call(s.mu, 0x408e0, {UC_X86_REG_EAX: CAR})
        res.append(((s.g(0x10) - h0 + 2**23) % 2**24 - 2**23) / 65536)
    o0 = s.node(seg)['ori'] * 360 / 16384; o1 = s.node(seg + 1)['ori'] * 360 / 16384
    step = (o1 - o0 + 180) % 360 - 180
    sgn = lambda a: a - 360 if a > 180 else a           # the JSON's -180..180
    unwrapped = sgn(o1) - sgn(o0)
    k = math.sin(math.floor(ROLL * 4) * 2 * math.pi / 1024) * V / 128
    print('%s seg %4d ori %6.2f -> %6.2f: EXE pull %+.4f units; formula with the wrapped step %+.4f, '
          'unwrapped as CarModel (%+.1f deg) %+.2f units' % (
              track, seg, o0, o1, res[1] - res[0], -k * step * 256 / 360, unwrapped, -k * unwrapped * 256 / 360))
