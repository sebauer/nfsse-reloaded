"""Vertical speed on the ground: the EXE's +0x58 over an AL1 drive against
vy = -(sin(atan(-dy_front / L)) x v +- sin(atan(-dy_side / W)) x v_lat), with the game's quantised atan / sin.
Prints the worst error for both signs of the lateral term (the right one is ~0)."""
import sys,math
from drive import *
def atq(y,x):
    if x==0 and y==0: return 128
    ay,ax=abs(y),abs(x)
    if ay==ax: a=128
    else:
        mn,mx=min(ay,ax),max(ay,ax); idx=int(mn/mx*256+0.5)
        a=round(math.atan(idx/256)*512/math.pi)
        if ay>ax: a=256-a
    if x<0: a=512-a
    return -a if y<0 else a
def sq(a):
    s=round(math.sin(a*2*math.pi/1024)*65536)
    return (s>>8)/256
s,out=drive(n=870)
e1=e2=0
for o in out[5:]:
    if o['air']!=0 or o['ground']!=1: continue
    tp=atq(-o['dyf'],o['L']); tr=atq(-o['dyl'],o['W'])
    a=-(sq(tp)*o['v']+sq(tr)*o['vlat']); b=-(sq(tp)*o['v']-sq(tr)*o['vlat'])
    e1=max(e1,abs(a-o['vy'])); e2=max(e2,abs(b-o['vy']))
print('plus',e1,'minus',e2)
e1=e2=0;n=0;big=[]
for o in out[5:]:
    if o['air']!=0 or abs(o['y']-o['road'])>1e-6: continue
    n+=1
    tp=atq(-o['dyf'],o['L']); tr=atq(-o['dyl'],o['W'])
    a=-(sq(tp)*o['v']+sq(tr)*o['vlat']); b=-(sq(tp)*o['v']-sq(tr)*o['vlat'])
    e1=max(e1,abs(a-o['vy'])); e2=max(e2,abs(b-o['vy']))
    if abs(a-o['vy'])>0.05: big.append((o['t'],a,o['vy'],o['vlat']))
print(n,'plus',e1,'minus',e2,big[:5])
