import sys, time, numpy as np
from PIL import Image
from field import *
from head import Head
import draw
def parts(h, res=.16):
    fl = lambda p: h.skin_field(p); ff = lambda p: h.skin_field(p, True)
    out=[]
    V,T = polygonise(fl,(-9.5,-17,-11.5),(9.5,12.5,12),res)
    out.append((V,T,lambda p:(grad(ff,p,.03),h.skin_colour(p))))
    V,T = polygonise(h.eye_field,(-5,-1.5,4.5),(5,1.5,8.5),.1)
    out.append((V,T,lambda p:(grad(h.eye_field,p,.03),h.eye_colour(p))))
    if h.hair!="none":
        V,T = polygonise(h.hair_field,(-10,-46 if h.hair in("braid","tail") else -10,-16),(10,14,12),res*1.3)
        g=lambda p:h.hair_field(p,True)
        out.append((V,T,lambda p:(grad(g,p,.03),h.hair_colour(p))))
    if h.beard_long>0 or h.moustache>0:
        V,T = polygonise(h.beard_field,(-9,-18,-3),(9,-1,12),res)
        g=lambda p:h.beard_field(p,True)
        out.append((V,T,lambda p:(grad(g,p,.03),h.beard_colour(p))))
    return out
def sheet(heads, name, res=.16, w=400,h=520):
    rows=[]
    for hd in heads:
        t=time.time(); ps=parts(hd,res); 
        row=[draw.picture(ps,np.array([np.sin(a)*e*90,-1.5+dy,np.cos(a)*90]),(0,-1.5,0),(w,h),18) for a,e,dy in ((0,1,0),(.6,1,0),(1.5,1,0))]
        rows.append(np.concatenate(row,1)); print(round(time.time()-t,1), sum(len(p[1]) for p in ps))
    Image.fromarray(np.concatenate(rows,0)).save(name)
if __name__=="__main__":
    sheet([Head(1,age=32,moustache=1.0,stubble=.35), Head(2,woman=True,hair="bun",age=27,kajal=.6,lipstick=.3,nose=.8,nose_wide=.88,jaw=.95,long=.96,eye_open=1.1), Head(3,age=62,grey=.9,beard=1,beard_long=1,hair="thin",weight=.4,skin=(.36,.21,.13)), Head(4,age=20,hair="full",weight=-.6,nose_wide=1.1,skin=(.33,.18,.105))], "/tmp/claude-0/s/295636230570/scratchpad/work/heads.png")
