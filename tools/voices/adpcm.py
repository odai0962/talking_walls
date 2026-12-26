# IMA ADPCM WAV writer (mono) with a small look-ahead search, same decoder as lib/audio/pcm.dart
import numpy as np,struct
try:
    from numba import njit
except ImportError:
    njit=None
S=np.array([7,8,9,10,11,12,13,14,16,17,19,21,23,25,28,31,34,37,41,45,50,55,60,66,73,80,88,97,107,118,130,143,157,173,190,209,230,253,279,307,337,371,408,449,494,544,598,658,724,796,876,963,1060,1166,1282,1411,1552,1707,1878,2066,2272,2499,2749,3024,3327,3660,4026,4428,4871,5358,5894,6484,7132,7845,8630,9493,10442,11487,12635,13899,15289,16818,18500,20350,22385,24623,27086,29794,32767]); M=np.array([-1,-1,-1,-1,2,4,6,8])
def step(v,i,n):
    s=S[i]; d=(s>>3)+((n&1)!=0)*(s>>2)+((n&2)!=0)*(s>>1)+((n&4)!=0)*s; v=np.where(n&8,v-d,v+d); return np.clip(v,-32768,32767),np.clip(i+M[n&7],0,88)
def encode(x,sr,block=512,beam=6):
    """x float -1..1 -> bytes of a WAV file (format 0x11). beam search over (value,index) states, vectorised over blocks"""
    x=np.clip(np.round(np.asarray(x)*32767),-32768,32767).astype(np.int64); n=len(x); per=(block-4)*2+1; B=int(np.ceil(n/per)); X=np.concatenate([x,np.full(B*per-n,0)]).reshape(B,per)
    v=np.repeat(X[:,:1],beam,1); d=np.abs(np.diff(X[:,:17],axis=1)).mean(1); i0=np.clip(np.searchsorted(S,d*.7),0,88); i=np.clip(i0[:,None]+np.array([0,-6,6,-12,12,3])[:beam],0,88); start=i.copy(); c=np.zeros((B,beam)); N=np.arange(16); back=np.zeros((per-1,B,beam),np.int16); code=np.zeros((per-1,B,beam),np.uint8); s0=np.repeat(np.arange(beam)[None],B,0); r=np.arange(B)[:,None]
    for t in range(1,per):
        vv,ii=step(v[...,None],i[...,None],N); cc=c[...,None]+(vv-X[:,t,None,None])**2.0; q=cc.reshape(B,-1); k=np.argpartition(q,beam*2,1)[:,:beam*2]; o=np.argsort(np.take_along_axis(q,k,1),1); k=np.take_along_axis(k,o,1); key=np.take_along_axis((vv*100+ii).reshape(B,-1),k,1); dup=np.zeros_like(key,bool)
        for a in range(1,key.shape[1]): dup[:,a]=(key[:,a:a+1]==key[:,:a]).any(1)
        k=np.take_along_axis(k,np.argsort(dup,1,kind='stable'),1)[:,:beam]; v=np.take_along_axis(vv.reshape(B,-1),k,1); i=np.take_along_axis(ii.reshape(B,-1),k,1); c=np.take_along_axis(q,k,1); back[t-1]=k//16; code[t-1]=k%16
    b=c.argmin(1); out=np.zeros((B,per-1),np.uint8); a=np.arange(B)
    for t in range(per-2,-1,-1): out[:,t]=code[t,a,b]; b=back[t,a,b]
    st=start[a,b]; body=b''.join(struct.pack('<hBB',int(X[j,0]),int(st[j]),0)+(out[j,::2]|(out[j,1::2]<<4)).tobytes() for j in range(B))
    f=struct.pack('<HHIIHHHH',17,1,sr,sr*block//per,block,4,2,per); return b'RIFF'+struct.pack('<I',4+8+len(f)+12+8+len(body))+b'WAVEfmt '+struct.pack('<I',len(f))+f+b'fact'+struct.pack('<II',4,n)+b'data'+struct.pack('<I',len(body))+body
def decode(b):
    block=struct.unpack('<H',b[32:34])[0]; n=struct.unpack('<I',b[48:52])[0]; d=np.frombuffer(b[60:],np.uint8).reshape(-1,block); v=d[:,:2].copy().view('<i2')[:,0].astype(np.int64); i=d[:,2].astype(np.int64); o=[v]
    for k in range(4,block):
        for nn in (d[:,k]&15,d[:,k]>>4):
            s=S[i]; dl=(s>>3)+((nn&1)!=0)*(s>>2)+((nn&2)!=0)*(s>>1)+((nn&4)!=0)*s; v=np.clip(np.where(nn&8,v-dl,v+dl),-32768,32767); i=np.clip(i+M[nn&7],0,88); o.append(v)
    return np.stack(o,1).ravel()[:n]/32767
if __name__=='__main__':
    import soundfile as sf,sys,time
    x,sr=sf.read(sys.argv[1]); t=time.time(); b=encode(x,sr); y=decode(b); e=x-y; print(len(x)/sr,'s ->',len(b)//1024,'KB SNR %.1f dB'%(10*np.log10((x**2).sum()/(e**2).sum())),round(time.time()-t,1),'s'); b=encode(x,sr,beam=1); print('beam1 %.1f dB'%(10*np.log10((x**2).sum()/((x-decode(b))**2).sum())))
