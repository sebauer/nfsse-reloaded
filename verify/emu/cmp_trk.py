"""EXE (Unicorn) vs car_model.gd (res://verify/trk_replay.gd) on a track (default AL1, Viper; run(track=, car=)): the EXE drives with drive.py's controller,
Reloaded replays the EXE's steering angle and throttle per tick (open loop), or with closed=True runs the same
controller on its own state.
usage: cmp_trk.py [ticks=850] [track=AL1] [car=DVIPER] [seg=18] [closed]   (prints both states every 30 ticks and the largest difference per value)"""
import sys,json
from drive import *
# columns of trk_replay.gd's output
GD_COLS=['v','vlat','x','z','y','vy','pitch','roll','seg','slopef','gear','rpm','air','head','road','landed','landing','surf','lat']
LAST=None    # the EXE's TSim of the last run (its stub calls: 0x52ea8 = landing sound)
def run(n=850,seg=18,off=2.0,v0=0.0,thr=None,rng=None,every=30,walls=True,closed=False,verbose=True,track='AL1',car='DVIPER'):
    s=TSim(track=track,car=car,walls=walls); s.place(seg,offset=off,v=v0)
    st0=s.vstate()
    thf=thr or (lambda s:255)
    steer_log=out('trk_steer.json'); src=out('trk_in.json'); dst=out('trk_out.txt')
    global LAST
    s2,o_=drive(seg0=seg,n=n,off=off,v0=v0,throttle=thf,steer_log=steer_log,walls=walls,track=track,car=car); LAST=s2
    steer=[x/65536 for x in json.load(open(steer_log))]
    cfg=dict(track=track,car=car,x=st0['x'],z=st0['z'],head=(s.g(0x10)&0xffffff)/65536,seg=st0['seg'],v=v0,steer=steer,th=[o['th'] for o in o_],closed=closed)
    json.dump(cfg,open(src,'w'))
    if os.path.exists(dst): os.remove(dst)
    godot('trk_replay.gd','--in='+src,'--out='+dst,quiet=True)
    g=[[float(x) for x in l.split()] for l in open(dst)]
    assert len(g)==len(o_),(len(g),len(o_))
    keys=['v','vlat','x','z','y','vy','pitch','roll','seg','slopef','gear','rpm']
    mx={k:(0,0) for k in keys}
    for i,(o,r_) in enumerate(zip(o_,g)):
        for j,k in enumerate(keys):
            e=o[k]; gv=r_[j]
            if k in ('pitch','roll'): e=e*256/360
            d=abs(e-gv)
            if d>mx[k][0]: mx[k]=(d,i+1)
        if verbose and (rng and rng[0]<=i+1<=rng[1] or (every and (i+1)%every==0)):
            print('%4d emu v %6.2f x %8.2f z %8.2f y %7.2f vy %6.2f p %6.2f r %6.2f seg %4d sf %6.3f g %d | gd v %6.2f x %8.2f z %8.2f y %7.2f vy %6.2f p %6.2f r %6.2f seg %4d sf %6.3f g %d'%(
                i+1,o['v'],o['x'],o['z'],o['y'],o['vy'],o['pitch']*256/360,o['roll']*256/360,o['seg'],o['slopef'],o['gear'],r_[0],r_[2],r_[3],r_[4],r_[5],r_[6],r_[7],int(r_[8]),r_[9],int(r_[10])))
    if verbose: print('max diff (value, tick)',{k:(round(a,3),b) for k,(a,b) in mx.items()})
    return o_,g
if __name__=='__main__':
    a=[x for x in sys.argv[1:] if x!='closed']
    n=int(a[0]) if len(a)>0 else 850
    run(n,track=a[1] if len(a)>1 else 'AL1',car=a[2] if len(a)>2 else 'DVIPER',seg=int(a[3]) if len(a)>3 else 18,closed='closed' in sys.argv)
