import struct,glob,re,os
def parse(p):
    d=open(p,'rb').read()
    h=struct.unpack_from('<4si3f3ff3f8if',d)
    ident,ver=h[0],h[1]; sc=h[2:5]; tr=h[5:8]; ns,w,hh,nv,nt,nf=h[12:18]
    o=84; skins=[]
    for _ in range(ns):
        g,=struct.unpack_from('<i',d,o); o+=4
        if g:
            n,=struct.unpack_from('<i',d,o); o+=4+4*n; skins.append(d[o:o+w*hh]); o+=w*hh*n
        else: skins.append(d[o:o+w*hh]); o+=w*hh
    st=[struct.unpack_from('<3i',d,o+i*12) for i in range(nv)]; o+=12*nv
    tris=[struct.unpack_from('<4i',d,o+i*16) for i in range(nt)]; o+=16*nt
    frames=[]
    for _ in range(nf):
        g,=struct.unpack_from('<i',d,o); o+=4
        cnt=1
        if g:
            cnt,=struct.unpack_from('<i',d,o); o+=12+4*cnt
        for k in range(cnt):
            o+=8; name=d[o:o+16].split(b'\0')[0].decode('latin1'); o+=16
            frames.append((name,d[o:o+4*nv])); o+=4*nv
    assert ident==b'IDPO' and ver==6 and o==len(d),(p,o,len(d))
    return dict(scale=sc,origin=tr,w=w,h=hh,skins=skins,st=st,tris=tris,frames=frames,nv=nv)
