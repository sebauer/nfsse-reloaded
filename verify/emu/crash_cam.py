"""Attitude check of the crash camera 0x14de8(car) (called by 0x6324c and 0x14b00) against CrashCamera.attitude_ok
(crash_camera.gd, through verify/crash_camera.gd --in / --out): 24 attitudes on AL1 nodes, heading around the node
orientation's ±0x1e0000 limit (both wraps), pitch and roll around ±0x240000. Prints the cases and PASS / FAIL.
    python crash_cam.py        (venv per verify/README.md; NFSSE_GAME with SIMDATA/MISC/AL1.TRI)"""
import json,random
from trk import *
random.seed(7)
s=TSim(track='AL1',walls=False)
L=0x1e0000; T=0x240000
cases=[]
for i in range(24):
    seg=random.choice((5,300,1000,1500,2000))
    ng=s.node(seg)['ori']<<10
    dh=random.choice((L-1,L,-L+1,-L,0x100000,0x7fffff,-0x900000,random.randint(-L-0x10000,L+0x10000)))
    pit=random.choice((0,T,T+1,-T,-T-1,random.randint(-T-0x8000,T+0x8000)))
    rol=random.choice((0,T,-T-1,T+0x10000,random.randint(-T-0x8000,T+0x8000)))
    hg=(ng+dh)&0xffffff
    s.p(0x48,seg); s.p(0x10,hg); s.p(0xc,pit&0xffffffff); s.p(0x14,rol&0xffffffff)
    exe=emu.call(s.mu,0x14de8,{UC_X86_REG_EAX:CAR})&0xff
    cases.append(dict(seg=seg,hg=hg,ng=ng,pitch=pit,roll=rol,exe=exe))
json.dump([[c['hg'],c['ng'],c['pitch'],c['roll']] for c in cases],open(out('crash_cam_in.json'),'w'))
godot('crash_camera.gd','--in='+out('crash_cam_in.json'),'--out='+out('crash_cam_out.txt'),quiet=True)
port=[int(l) for l in open(out('crash_cam_out.txt')).read().split()]
same=0
for c,p in zip(cases,port):
    same+=c['exe']==p
    print('seg %4d heading %08x node %08x pitch %+9x roll %+9x: EXE %d port %d' % (c['seg'],c['hg'],c['ng'],c['pitch'],c['roll'],c['exe'],p))
ok=same==len(cases)==len(port)
print('crash_cam (0x14de8): %d/%d equal, ok %d: %s' % (same,len(cases),sum(c['exe'] for c in cases),'PASS' if ok else 'FAIL'))
