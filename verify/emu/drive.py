"""Drive the EXE car along AL1 with a simple steering controller (writes +0x18 directly); log per tick.
usage: drive.py [ticks]   (prints every second and every airborne tick)"""
import sys,json,math
from trk import *
U=2**24
def wrap(a): return (a+U//2)%U-U//2
def lateral(s):
    n=s.node(s.g(0x48)); a=(n['ori']&0x3fff)*2*math.pi/0x4000
    dx=s.g(0)/65536-n['x']/65536; dz=s.g(8)/65536-n['z']/65536
    return dx*math.cos(a)-dz*math.sin(a)
def ahead_ori(s,k):
    n=s.node(min(s.g(0x48)+k,s.count-1)); return (n['ori']&0x3fff)<<10
def drive(seg0=18,n=1800,throttle=lambda s:255,off=2.0,v0=0.0,lane=2.0,walls=True,steer_log=None,track='AL1',car='DVIPER'):
    s=TSim(track=track,car=car,walls=walls); s.place(seg0,offset=off,v=v0)
    out=[]; st_hist=[]
    for i in range(n):
        v=s.g(0x68)/65536
        look=3+int(v/4)
        he=wrap(ahead_ori(s,look)-(s.g(0x10)&0xffffff))/65536.0   # units 1/256 circle, positive = right
        lat=lateral(s)-lane
        st=max(-27.0,min(27.0,he*1.0-lat*1.5))
        s.p(0x18,int(st*65536)); st_hist.append(s.g(0x18))
        th=throttle(s)
        s.tick(th)
        o=s.vstate(); o['th']=th
        out.append(o)
    if steer_log: json.dump(st_hist,open(steer_log,'w'))
    return s,out
if __name__=='__main__':
    s,out=drive(n=int(sys.argv[1]) if len(sys.argv)>1 else 1800)
    for o in out:
        if o['t']%30==0 or o['air']!=0:
            print('%4d seg %4d v %6.2f y %7.2f road %7.2f vy %6.2f p %6.2f r %6.2f gnd %d air %3d sf %6.3f g %d'%(o['t'],o['seg'],o['v'],o['y'],o['road'],o['vy'],o['pitch'],o['roll'],o['ground'],o['air'],o['slopef'],o['gear']))
    print('stub calls (tick, address, eax, ecx):',s.calls)
