"""Shoulder (gravel) on AL1 node 208 in the EXE: road (3 m right) vs shoulder (12.5 m right), 100 / 180 km/h,
throttle off / full. The car is held on its start spot for 90 ticks (gear settles), then runs 5 s; prints
(second, km/h, surface +0x4a2, lateral m, gear) per second. Same scenario as res://verify/shoulder.gd.
usage: shoulder.py [--free]   (--free: no hold, the car rolls from the start spot at once)
       shoulder.py --drive       driven: from node 150 at 3 m right, from node 210 on steered onto the
                                 shoulder (12.5 m), 10 s; same scenario as res://verify/shoulder_drive.gd"""
import sys,math,struct
from trk import *
def mk(track_no=2,stage=0):
    s=TSim()
    w32(s.mu,D+0x4da12,track_no); w32(s.mu,D+0x4da0e,stage)
    emu.call(s.mu,0x3f364,{})
    return s
def lat(s):
    n=s.node(s.g(0x48)); a=(n['ori']&0x3fff)*2*math.pi/0x4000
    return (s.g(0)/65536-n['x']/65536)*math.cos(a)+(s.g(8)/65536-n['z']/65536)*(-math.sin(a))
def run(v0,thr,off,secs=5,seg=208,verbose=False,**kw):
    s=mk(**kw); s.place(seg,offset=off,v=v0/3.6)
    # put the car in a fitting gear: let the box pick by speed
    out=[]
    for i in range(secs*30+1):
        if i%30==0: out.append((i//30,round(s.g(0x68)/65536*3.6,1),s.g(0x4a2),round(lat(s),2),s.g(0x3ed)))
        if verbose: print(i,s.g(0x68)/65536*3.6,s.g(0x4a2),lat(s),s.g(0x3ed),s.g(0x3c1))
        s.tick(thr)
    return out,s
def free_main():
    s=mk(); print('surf table',[hex(r32(s.mu,D+0x4cc00+4*i)) for i in range(12)])
    for v0 in (100,180):
        for thr in (0,255):
            for off,name in ((3.0,'road'),(12.5,'shoulder')):
                o,_=run(v0,thr,off)
                print(v0,'thr',thr,name,o)
def run2(v0,thr,off,secs=5,seg=208):
    s=mk()
    for w in range(91):
        s.place(seg,offset=off,v=v0/3.6); s.p(0x4a2,0)
        if w<90: s.tick(thr)
    out=[]
    for i in range(secs*30+1):
        if i%30==0: out.append((i//30,round(s.g(0x68)/65536*3.6,1),s.g(0x4a2),round(lat(s),2),s.g(0x3ed)))
        s.tick(thr)
    return out
def drive(v0,thr,lat_t,seg0=150,switch=210,secs=10):
    s=mk()
    for w in range(91):
        s.place(seg0,offset=3.0,v=v0/3.6); s.p(0x4a2,0)
        if w<90: s.tick(thr)
    out=[]
    for i in range(secs*30+1):
        seg=s.g(0x48); vl=s.g(0x68)/65536
        look=3+int(vl/4.0)
        n=s.node(seg+look)
        he=((((s.g(0x10)&0xffffff)>>10)-(n['ori']&0x3fff)+0x2000)%0x4000-0x2000)/-64.0   # road minus car, 1/256 circle, positive = right
        lt=lat_t if seg>=switch else 3.0
        st=max(-27,min(27,he-(lat(s)-lt)*1.5))
        s.p(0x18,int(st*65536))
        if i%30==0: out.append((i//30,round(vl*3.6,1),s.g(0x4a2),round(lat(s),2),s.g(0x3ed)))
        s.tick(thr)
    return out
if __name__=='__main__':
    if '--free' in sys.argv: free_main()
    elif '--drive' in sys.argv:
        for v0 in (100,180):
            for thr in (0,128,255): print(v0,thr,drive(v0,thr,12.5))
    else:
        for v0 in (100,180):
            for thr in (0,255):
                for off,name in ((3.0,'road'),(12.5,'shoulder')):
                    print(v0,'thr',thr,name,run2(v0,thr,off))
