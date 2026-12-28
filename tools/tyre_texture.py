"""The tyre pictures of the own car models (assets/tyre/, docs/GRAPHICS.md "Own car models (GLB)"): python tools/tyre_texture.py
Own work, drawn here as height fields; no real maker's design or name. Lettering: Russo One (SIL OFL, assets/fonts), slanted here.
side.png: the sidewall once around, u = clockwise seen from outside, v = 0 (top row) at the shoulder ... 1 at the rim. tread.png: TILES repeats around the
tyre, v across it. *_blur.png: the same averaged around the tyre (a fast wheel). R, G = 0.5 + 0.5 x the height's slope along u and towards the shoulder
(tread: along u and along v), metres per metre, clamped at 1; B = brightness (cavities darker). Linear values, not sRGB."""
import os
import numpy as np
from PIL import Image,ImageDraw,ImageFont
R=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); OUT=os.path.join(R,'assets','tyre'); FONT=os.path.join(R,'assets','fonts','RussoOne-Regular.ttf'); SLANT=.24
SS=2; ROUND=2.0; WALL=.085; WIDTH=.24; TILES=36                     # nominal metres: circumference at the lettering, height of the wall, tread width
def smooth(a,n,axis):                                               # box blur, wrapping along u
    k=np.ones(n)/n; f=lambda x:np.convolve(np.r_[x[-n:],x,x[:n]] if axis==1 else np.r_[[x[0]]*n,x,[x[-1]]*n],k,'same')[n:-n]; return np.apply_along_axis(f,axis,a)
def bump(v,a,b,e): return np.clip((v-a)/e,0,1)*np.clip((b-v)/e,0,1)   # 1 between a and b with ramps of width e
def save(name,h,du,dv,cav,sign_v):
    gu=(np.roll(h,-1,1)-np.roll(h,1,1))/(2*du); gv=np.gradient(h,dv,axis=0)*sign_v; im=np.stack([.5+.5*np.clip(gu,-1,1),.5+.5*np.clip(gv,-1,1),np.clip(cav,0,1)],2)
    H,W=h.shape; im=im.reshape(H//SS,SS,W//SS,SS,3).mean((1,3)); px=lambda a:Image.fromarray(np.round(a*255).astype(np.uint8)); px(im).save(os.path.join(OUT,name+'.png'),optimize=True)
    px(np.repeat(im.mean(1,keepdims=True),8,1)).save(os.path.join(OUT,name+'_blur.png'),optimize=True)
def side(W=2048,H=256):
    W*=SS; H*=SS; v=((np.arange(H)+.5)/H)[:,None]; r=1-v; u=((np.arange(W)+.5)/W)[None,:]; mm=.001; h=np.zeros((H,W))      # r: 0 rim ... 1 shoulder
    h+=1.6*mm*bump(r,.03,.13,.03)                                                                       # rim protector
    for c,w,a in((.165,.012,.5),(.20,.010,.4),(.735,.010,.4),(.77,.012,.6)): h+=a*mm*bump(r,c-w,c+w,.008)   # rings; the lettering sits between them, in the middle of the wall
    ribs=np.clip(1.6*np.abs(((u*320)%1)*2-1)-.3,0,1); h+=.55*mm*ribs*bump(r,.785,.865,.010)                   # serrated band towards the tread
    q=(ROUND/W)/(WALL/H); X=int(W*q)                                                                     # a texel is q times longer than high: the text is drawn X wide, then squeezed
    im=Image.new('L',(X,H),0); d=ImageDraw.Draw(im); f=ImageFont.truetype(FONT,int(H*.50)); g=ImageFont.truetype(FONT,int(H*.27)); mid=H*(1-.468)
    def put(s,font,cx,track):                                                                           # v runs down from the shoulder: tops of the letters point outwards
        w=sum(d.textlength(c,font=font)+track for c in s)-track; x=cx-w/2; b=font.getbbox('E'); y=mid-(b[1]+b[3])/2
        for c in s: d.text((x,y),c,font=font,fill=255); x+=d.textlength(c,font=font)+track
    for k in(0,.5): put('RELOADED',f,X*(k+.125),14*SS); put('SPORT RADIAL',g,X*(k+.375),10*SS)
    im=im.transform((X,H),Image.AFFINE,(1,SLANT,-SLANT*mid,0,1,0),Image.BICUBIC)
    im=im.resize((W,H),Image.LANCZOS)
    t=smooth(smooth(np.asarray(im,float)/255,3,1),7,0); h+=.8*mm*t
    h+=.7*mm*bump(r,.88,1.2,.02)*np.clip(1.8*np.abs(((u*96)%1)*2-1)-.4,0,1)                                    # shoulder blocks run out into the wall
    cav=.80+.20*np.clip(h/(.6*mm),0,1)+.12*t; save('side',h,ROUND/W,WALL/H,cav,-1)
def tread(W=256,H=512):
    W*=SS; H*=SS; x=((np.arange(H)+.5)/H-.5)[:,None]; u=((np.arange(W)+.5)/W)[None,:]; mm=.001; g=np.zeros((H,W)); ax=np.abs(x)
    for c,w in((0.,.018),(.17,.020),(.33,.014)): g=np.maximum(g,np.clip((w-np.abs(ax-c))/.006+.5,0,1))            # grooves around the tyre
    def cut(phase,slope,w,a,b): q=(u+phase+slope*x)%1; q=np.minimum(q,1-q); return np.clip((w-q)/.03+.5,0,1)*((ax>a)&(ax<b))
    g=np.maximum(g,cut(0,2.2,.055,.35,.6)); g=np.maximum(g,.8*cut(.5,-1.6,.04,.19,.32)); g=np.maximum(g,.45*cut(.25,1.8,.03,.02,.155))      # cross grooves of the ribs
    g=smooth(smooth(g,5,1),5,0); h=-5*mm*g*.35; cav=1-.72*g; save('tread',h,ROUND/TILES/W,WIDTH/H,cav,1)
os.makedirs(OUT,exist_ok=True); side(); tread()
for n in sorted(os.listdir(OUT)):
    if n.endswith('.png'): print(n,Image.open(os.path.join(OUT,n)).size,os.path.getsize(os.path.join(OUT,n)))
