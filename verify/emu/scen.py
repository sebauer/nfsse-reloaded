"""Flat-ground scenarios, EXE (Unicorn) vs car_model.gd (res://verify/scen.gd), tick by tick.
usage: scen.py [name ...] [-rA:B[:step]]   (no name = all; -r prints both traces for ticks A..B)
Prints per scenario the largest difference of each value and the tick where it occurs."""
import sys,subprocess,json
from harness import *
SC={ # name: (kwargs, rpm0, [(ticks, throttle, brake, steer in game units, positive = right)])
 'auto':   (dict(auto=True),None,[(900,255,0,0)]),
 'manual': (dict(auto=False),None,[(400,255,0,0)]),
 'launch': (dict(auto=True),5500,[(400,255,0,0)]),
 'launch_m':(dict(auto=False),5900,[(300,255,0,0)]),
 'brake':  (dict(auto=True),None,[(300,255,0,0),(40,0,0,0),(200,0,255,0)]),
 'brake50':(dict(auto=True),None,[(300,255,0,0),(250,0,128,0)]),
 'brake90':(dict(auto=True),None,[(300,255,0,0),(250,0,230,0)]),
 'coast':  (dict(auto=True),None,[(200,255,0,0),(300,0,0,0),(100,128,0,0)]),
 'part':   (dict(auto=True),None,[(300,100,0,0),(200,200,0,0)]),
 'steer':  (dict(auto=True),None,[(150,255,0,0),(150,255,0,6),(100,128,0,-10),(100,0,0,3)]),
 'steer2': (dict(auto=True),None,[(250,255,0,0),(60,255,0,20),(100,0,128,-20)]),
 'rally':  (dict(auto=True,rally=True),None,[(600,255,0,0),(100,0,255,0)]),
}
def emu_run(name):
    kw,rpm0,sched=SC[name]
    s=Sim(**kw)
    if rpm0: s.p(0x3c1,rpm0)
    out=[]
    for n,th,br,st in sched:
        for i in range(n):
            s.p(0x18,st<<16)
            s.tick(th,br); f=65536.0
            out.append((s.g(0x68)/f,s.g(0x60)/f,s.g(0x74)/f,s.g(0x3c1),s.g(0x3ed),s.g(0x3e5)/f,s.g(0x415)/f,s.g(0x6c)/f,s.g(0x3cd)/f,s.g(0x3d1)/f,s.g(0x10)/f))
    return out
def gd_run(name):
    kw,rpm0,sched=SC[name]
    src=out('scen_in.json'); dst=out('scen_out.txt')
    json.dump(dict(auto=kw.get('auto',True),rally=kw.get('rally',False),rpm0=rpm0 or 0,sched=sched),open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('scen.gd','--in='+src,'--out='+dst,quiet=True)
    return [tuple(float(x) for x in l.split()) for l in open(dst)]
SIGN=-1          # yaw: mirrored in the sandbox (v_lat +0x60 is positive = left in both)
names=['v','vlat','yaw','rpm','gear','drive','ax','veng','limr','limf','head']
if __name__=='__main__':
    RNG=None
    args=[a for a in sys.argv[1:] if not a.startswith('-')]
    for a in sys.argv[1:]:
        if a.startswith('-r'): RNG=[int(x) for x in a[2:].split(':')]
    for name in (args or SC):
        e=emu_run(name); g=gd_run(name)
        assert len(e)==len(g),(len(e),len(g))
        mx=[0]*len(names); at=[0]*len(names)
        for i,(a,b) in enumerate(zip(e,g)):
            for k in range(len(names)):
                x=a[k]; y=b[k]
                if names[k]=='yaw':
                    y=SIGN*y
                if names[k]=='head': continue
                d=abs(x-y)
                if d>mx[k]: mx[k]=d; at[k]=i+1
        print('%-9s'%name,' '.join('%s %.3g@%d'%(names[k],mx[k],at[k]) for k in range(len(names)) if names[k]!='head'), ' end: emu v=%.2f vlat=%.2f yaw=%.2f | gd v=%.2f vlat=%.2f yaw=%.2f'%(e[-1][0],e[-1][1],e[-1][2],g[-1][0],g[-1][1],SIGN*g[-1][2]))
        if RNG:
            print('      ',names[:10])
            for i in range(RNG[0]-1,RNG[1],RNG[2] if len(RNG)>2 else 1): print(i+1,' '.join('%.2f'%x for x in e[i][:10]),'|',' '.join('%.2f'%x for x in g[i][:10]))
