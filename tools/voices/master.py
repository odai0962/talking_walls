# last touch, same rule as lib/voice/studio.dart: silence trimmed, -15 LUFS, peaks held at .89, soft ends
import numpy as np
from scipy.signal import lfilter
from scipy.ndimage import minimum_filter1d,uniform_filter1d
def hp(f,sr,q=.7071): k=np.tan(np.pi*f/sr); a=1+k/q+k*k; return [1/a,-2/a,1/a],[1,2*(k*k-1)/a,(1-k/q+k*k)/a]
def shelf(f,db,q,sr): k=np.tan(np.pi*f/sr); v=10**(db/20); vb=v**.4996667741545416; a=1+k/q+k*k; return [(v+vb*k/q+k*k)/a,2*(k*k-v)/a,(v-vb*k/q+k*k)/a],[1,2*(k*k-1)/a,(1-k/q+k*k)/a]
def lufs(x,sr):
    y=lfilter(*hp(38.13547087602444,sr,.5003270373238773),lfilter(*shelf(1681.974450955533,3.999843853973347,.7071752369554196,sr),x)); B,S=sr*2//5,sr//10; p=np.array([(y[a:a+B]**2).mean() for a in range(0,max(1,len(y)-B+1),S)]); L=lambda v:-.691+10*np.log10(np.maximum(v,1e-12)); h=p[L(p)>-70]
    return -99 if not len(h) else float(L(h[L(h)>L(h.mean())-10].mean()))
def trim(x,sr,pre=.06,post=.14):
    h=sr//100; e=np.array([np.sqrt((x[i:i+h]**2).mean()) for i in range(0,max(1,len(x)-h),h)]); w=np.where(e>.03*np.percentile(e,95))[0]
    return x if not len(w) else x[max(0,int(w[0]*h-pre*sr)):int((w[-1]+1)*h+post*sr)]
def outside(x,sr):
    """A voice with nothing around it sounds made. Three faint, dull echoes of a wall across a narrow street."""
    a=np.exp(-2*np.pi*3200/sr); d=lfilter([1-a],[1,-a],x); y=np.concatenate([x,np.zeros(sr//20)])
    for ms,g in((9.1,.10),(17.3,.075),(31.7,.05)): k=int(ms*sr/1000); y[k:k+len(x)]+=g*d
    return y
def master(x,sr,studio=True):
    x=np.asarray(x,float); x=lfilter(*hp(65,sr),trim(outside(x,sr) if studio else x,sr)); x=x*10**((-15-lufs(x,sr))/20); a=np.abs(x); w=sr*4//1000
    if a.max()>.89: x=x*uniform_filter1d(minimum_filter1d(np.minimum(1,.89/np.maximum(a,1e-9)),2*w+1),2*w+1)
    r,f=sr*5//1000,sr*15//1000; x[:r]*=np.arange(r)/r; x[-f:]*=np.arange(f)[::-1]/f; return x
