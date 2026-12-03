"""Heading pull of a rolled car (0x41565): one EXE tick on AL1 with and without roll, the heading change
against the formula -sin(floor(roll x 4) x 2pi/1024) x v x (orientation step of the node) / 128."""
import sys,math
from trk import *
# heading pull 0x41565: one tick with and without roll, difference vs formula
for seg in (60,120,230,300):
    res=[]
    for roll in (0,10.0,-6.0):
        s=TSim(walls=False); s.place(seg,offset=1.0,v=30.0)
        s.p(0x14,int(roll*65536))
        h0=s.g(0x10)
        s.p(0x3b1,0); s.p(0x3b9,0)
        emu.call(s.mu,0x408e0,{UC_X86_REG_EAX:CAR})
        res.append(((s.g(0x10)-h0+2**23)%2**24-2**23)/65536)
    n0=s.node(seg); n1=s.node(seg+1)
    norm=lambda o:((o&0x3fff)<<10)-(0x1000000 if ((o&0x3fff)<<10)>0x800000 else 0)
    d=(norm(n1['ori'])-norm(n0['ori']))/65536
    for roll,r in zip((10.0,-6.0),res[1:]):
        pred=-math.sin(math.floor(roll*4)*2*math.pi/1024)*30.0*d/128
        print(seg,'roll',roll,'emu dh',round(r-res[0],5),'formula',round(pred,5))
