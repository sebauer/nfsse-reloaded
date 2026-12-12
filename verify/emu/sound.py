"""The landing sound, EXE (Unicorn) vs NFSSE Reloaded: the calls of 0x52ea8 (from 0x38b44) on AL1 jumps, both sides
driving with drive.py's controller on their own state (jumps.py --cases): ticks and |vy| of the EXE's calls vs
CarModel.landed / landing.
usage: sound.py [landing | landing-full]   (landing-full: the whole AL1 drive)

Retired 2026-12-09 (Reloaded's new sound system, docs/SOUND.md): the tick-by-tick comparisons of the sound pass
0x53338 + 0x7fcbc with a model of the game's 16 mixer channels (scenarios accel / launch / corner / brake / slalom,
oneshots, ambient, with verify/sound_cmp.gd as the Reloaded side). Reloaded no longer has those channels; the sound
logic they had confirmed is frozen in verify/sound_logic.gd's reference (recorded from the EXE-compared port). The
retired code is in git history (this file and verify/sound_cmp.gd at commit e97f5aa)."""
import sys
LAND_CASES=((340,67.0),(295,66.0),(160,60.0),(340,50.0),(340,40.0))
def landing(full=False):
    import cmp_trk
    runs=[(18,0.0,6600)] if full else [(s_,v,150) for s_,v in LAND_CASES]
    for seg,v0,n in runs:
        o,g=cmp_trk.run(n,seg=seg,v0=v0,every=0,closed=True,verbose=False)
        e=[(t+1,round(ecx/65536.0,2)) for t,a,_,ecx in cmp_trk.LAST.calls if a==0x52ea8]
        gl=[(i+1,round(r[16],2)) for i,r in enumerate(g) if r[15]]
        print('landing seg %4d v0 %4.1f: EXE (tick, |vy|) %s | Reloaded %s'%(seg,v0,e,gl))
if __name__=='__main__':
    args=sys.argv[1:]
    if not args or 'landing' in args: landing()
    if 'landing-full' in args: landing(True)
