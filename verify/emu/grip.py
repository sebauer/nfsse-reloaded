"""Steady-state cornering grip on flat ground, EXE (Unicorn) vs car_model.gd (res://verify/steer_keys.gd with a
fixed steering angle): full throttle straight up to the speed, then the steering angle +0x18 held for 4 s at the
given throttle. Prints per case the mean over the last second of v, v_lat, yaw rate, lateral acceleration
v x yaw (m/s^2) and the speed lost, on both sides.
usage: grip.py [car=F512TR] [speed_kmh:steer_units:throttle ...]   (default 150:4:255 150:8:255 250:2:255 250:4:255)"""
import sys,json,math
from harness import *
from drive_keys import ticks_to
def exe_run(car,sched):
    s=Sim(car=car,auto=True); o=[]
    for th,br,key,st in sched:
        s.p(0x18,int(st*65536)); s.tick(th,br); f=65536.0
        o.append((s.g(0x68)/f,s.g(0x60)/f,s.g(0x74)/f))
    return o
def gd_run(car,sched):
    src=out('grip_in.json'); dst=out('grip_out.txt')
    json.dump(dict(car=car,sched=sched),open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('steer_keys.gd','--in='+src,'--out='+dst,quiet=True)
    return [tuple(float(x) for x in l.split()[:3]) for l in open(dst)]
def n_to(car,kmh):
    s=Sim(car=car,auto=True); n=0
    while s.g(0x68)/65536.0<kmh/3.6: s.tick(255); n+=1
    return n
def stats(rows,v0):
    last=rows[-30:]
    v=sum(r[0] for r in last)/30; vl=sum(r[1] for r in last)/30; yw=sum(r[2] for r in last)/30
    return v,vl,yw,v*math.radians(yw*360/256),v0-v
if __name__=='__main__':
    args=[a for a in sys.argv[1:]]
    car=args.pop(0) if args and ':' not in args[0] else 'F512TR'
    cases=[tuple(float(x) for x in a.split(':')) for a in args] or [(150,4,255),(150,8,255),(250,2,255),(250,4,255)]
    for kmh,st,th in cases:
        n=n_to(car,kmh)
        sched=[(255,0,0,0.0)]*n+[(int(th),0,0,st)]*120
        e=exe_run(car,sched); g=gd_run(car,sched)
        v0=e[n-1][0]
        a=stats(e,v0); b=stats(g,v0)
        print('%s %3d km/h steer %4.1f thr %3d | EXE v %6.2f vlat %6.2f yaw %7.2f a_lat %6.2f dv %6.2f | gd v %6.2f vlat %6.2f yaw %7.2f a_lat %6.2f dv %6.2f'%(car,kmh,st,th,*a,*b))
