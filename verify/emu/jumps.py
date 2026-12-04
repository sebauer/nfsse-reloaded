"""Jumps on AL1, EXE vs Reloaded, both with drive.py's controller on their own state (closed loop).
usage: jumps.py [ticks]   full run from node 18 (default 6600 ticks = the whole road)
       jumps.py --cases   short runs from fixed starts in front of the big jumps
Per jump: tick of take-off, segment, ticks in the air, max height above the road, v at take-off, vy before landing."""
import sys
import cmp_trk
def jumps(rows,air,seg,y,road,v,vy):
    res=[];cur=None
    for i,r in enumerate(rows):
        a=air(r)
        if a>0 and cur is None: cur=[i+1,seg(r),0,0.0,v(r),0]
        if cur is not None:
            if a>0: cur[2]=a; cur[3]=max(cur[3],y(r)-road(r))
            else: cur[5]=vy(rows[i-1]); res.append(cur); cur=None
    return res
def exe_jumps(o): return jumps(o,lambda r:r['air'],lambda r:r['seg'],lambda r:r['y'],lambda r:r['road'],lambda r:r['v'],lambda r:r['vy'])
def gd_jumps(g): return jumps(g,lambda r:r[12],lambda r:int(r[8]),lambda r:r[4],lambda r:r[14],lambda r:r[0],lambda r:r[5])
def fmt(j): return (j[0],j[1],int(j[2]),round(j[3],2),round(j[4],1),round(j[5],2))
if __name__=='__main__':
    if '--cases' in sys.argv:
        for seg,v0 in ((340,67.0),(295,66.0),(160,60.0),(340,50.0),(340,40.0)):
            print('== seg',seg,'v0',v0)
            o,g=cmp_trk.run(150,seg=seg,v0=v0,every=0,closed=True,verbose=False)
            print(' EXE',[fmt(j) for j in exe_jumps(o)])
            print(' GD ',[fmt(j) for j in gd_jumps(g)])
    else:
        n=int(sys.argv[1]) if len(sys.argv)>1 else 6600
        o,g=cmp_trk.run(n,every=0,closed=True)
        print('EXE jumps (tick, seg, air ticks, max height, v at takeoff, vy before landing)')
        for j in exe_jumps(o): print('  ',*fmt(j))
        print('GD jumps')
        for j in gd_jumps(g): print('  ',*fmt(j))
