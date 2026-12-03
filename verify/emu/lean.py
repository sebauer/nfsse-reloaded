"""Body lean (cockpit camera input), EXE (Unicorn, car +0x365 / +0x369) vs car_model.gd lean_roll / lean_pitch
(res://verify/lean.gd) on flat ground: accelerate, steer, brake, coast, counter-steer.
usage: lean.py [-p]   (-p prints both rows every 15 ticks)
Prints the largest difference per value: v, v_lat, lean_roll, lean_pitch (1/256 circle), accel_lat, accel_long."""
import sys,json
from harness import *
SCHED=[[45,255,0,0],[60,255,0,10],[45,0,255,-6],[40,0,0,0],[30,255,0,-20],[20,0,0,0]]
NAMES=['v','vlat','lean_roll','lean_pitch','acc_lat','acc_long']
def emu_run():
    s=Sim(); rows=[]
    for n,thr,br,st in SCHED:
        for i in range(n):
            s.p(0x18,int(st*65536)); s.tick(thr,br)
            rows.append((s.g(0x68)/65536,s.g(0x60)/65536,s.g(0x365)/65536,s.g(0x369)/65536,s.g(0x411)/65536,s.g(0x415)/65536))
    return rows
def gd_run():
    src=out('lean_in.json'); dst=out('lean_out.txt')
    json.dump(SCHED,open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('lean.gd','--in='+src,'--out='+dst,quiet=True)
    return [tuple(float(x) for x in l.split()) for l in open(dst)]
if __name__=='__main__':
    e=emu_run(); g=gd_run()
    assert len(e)==len(g),(len(e),len(g))
    mx=[(0,0)]*6
    for i,(a,b) in enumerate(zip(e,g)):
        for k in range(6):
            d=abs(a[k]-b[k])
            if d>mx[k][0]: mx[k]=(d,i+1)
        if '-p' in sys.argv and (i+1)%15==0: print(i+1,' '.join('%8.3f'%x for x in a),'|',' '.join('%8.3f'%x for x in b))
    print('lean: max diff (value, tick)',{NAMES[k]:(round(mx[k][0],3),mx[k][1]) for k in range(6)})
