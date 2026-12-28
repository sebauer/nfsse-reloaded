"""The brake disc pictures of the own car models (assets/disc/, docs/GRAPHICS.md "Own car models (GLB)"): python tools/disc_texture.py
Own work, drawn here. Polar: u runs around the disc, v = 0 (top row) at the outer edge ... 1 at the inner edge. plain: once around; drilled: HOLES_U repeats.
*_col.png: the disc's color, sRGB; *_dat.png, linear: R, G = 0.5 + 0.5 x the height's slope outwards and along u (metres per
metre, clamped at 1), B = bare turned steel (1) or rust, dirt, hole (0)."""
import os
import numpy as np
from PIL import Image
OUT=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),'assets','disc'); BAND=.070; HOLES_U=12; RMID=.125      # metres: width of the ring, mean radius
rng=np.random.default_rng(7); srgb=lambda l:np.where(l<=.0031308,l*12.92,1.055*np.maximum(l,1e-9)**(1/2.4)-.055); st=lambda a,b,x:(lambda t:t*t*(3-2*t))(np.clip((x-a)/(b-a),0,1))
def blur(a,s): k=np.exp(-.5*(np.arange(-4*s,4*s+1)/s)**2); k/=k.sum(); return np.convolve(np.pad(a,4*s,'edge'),k,'valid')
def around(W,n,seed):                                                # smooth, periodic noise along u, -1 ... 1
    r=np.random.default_rng(seed); u=np.arange(W)/W; s=sum(r.normal()/k**.6*np.sin(2*np.pi*(k*u+r.random())) for k in range(1,n+1)); return s/np.abs(s).max()
def disc(name,W,H,holes):
    v=(np.arange(H)+.5)/H; mm=.001; dv=BAND/H
    fine=blur(rng.normal(size=H),1); fine/=np.abs(fine).max(); wide=blur(rng.normal(size=H),7); wide/=np.abs(wide).max()     # turning marks; broad waves of wear
    h=.030*mm*fine+.05*mm*wide
    for c,w,d in((.21,.008,.10),(.235,.005,.07),(.39,.006,.09),(.58,.010,.12),(.605,.005,.08),(.71,.006,.08)): h-=d*mm*np.exp(-.5*((v-c)/w)**2)      # single deeper tracks
    lip=st(.030,.055,v)*(1-st(.900,.925,v)); h+=.5*mm*(1-lip)                                                      # the pads do not reach the rims: raised, rusty
    slope=np.clip(-np.gradient(h,dv),-1,1)                           # v runs inwards, the slope is given outwards
    tone=1+.10*wide+.09*fine; tone-=.25*sum(np.exp(-.5*((v-c)/w)**2) for c,w in((.21,.008),(.39,.006),(.58,.010),(.71,.006)))
    L=np.repeat(lip[:,None],W,1); T=np.repeat(tone[:,None],W,1); S=np.repeat(slope[:,None],W,1); G=np.zeros((H,W))
    if not holes: L=np.clip(L-.10*(around(W,9,3)[None,:]*.5+.5)*st(.70,.92,v)[:,None],0,1); T=T*(1+.045*around(W,5,5)[None,:])
    steel=np.array([.30,.295,.285]); heat=np.array([.27,.235,.20]); rust=np.array([.070,.040,.026]); warm=(.35*st(.30,.65,v)*(1-st(.65,.88,v)))[:,None,None]
    C=(steel*(1-warm)+heat*warm)*T[:,:,None]*L[:,:,None]+rust*(1-L[:,:,None])*(1+.25*fine[:,None,None])
    if holes:
        seg=2*np.pi*RMID/HOLES_U; x=(np.arange(W)+.5)/W*seg; y=v*BAND; X,Y=np.meshgrid(x,y)
        for k,(hu,hv) in enumerate(((.10,.17),(.27,.36),(.44,.55),(.61,.74),(.60,.17),(.77,.36),(.94,.55),(.11,.74))):
            dx=(X-hu*seg+seg/2)%seg-seg/2; dy=Y-hv*BAND; d=np.hypot(dx,dy); R0=2.6*mm; inside=1-st(R0-.25*mm,R0+.05*mm,d); ring=np.exp(-.5*((d-R0-.35*mm)/(.35*mm))**2)
            S-=.7*ring*(-dy/np.maximum(d,1e-6)); G-=.7*ring*(dx/np.maximum(d,1e-6)); C=C*(1-inside[:,:,None])+np.array([.006,.006,.006])*inside[:,:,None]; L=L*(1-inside)
    col=np.round(255*np.clip(srgb(C),0,1)).astype(np.uint8); dat=np.round(255*np.stack([.5+.5*np.clip(S,-1,1),.5+.5*np.clip(G,-1,1),L],2)).astype(np.uint8)
    Image.fromarray(col).save(os.path.join(OUT,name+'_col.png'),optimize=True); Image.fromarray(dat).save(os.path.join(OUT,name+'_dat.png'),optimize=True)
disc('plain',512,256,False); disc('drilled',256,256,True)
for n in sorted(os.listdir(OUT)):
    if n.endswith('.png'): print(n,Image.open(os.path.join(OUT,n)).size,os.path.getsize(os.path.join(OUT,n)))
