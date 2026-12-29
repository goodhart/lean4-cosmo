import struct,sys,os,re
P=16384
def rules(L,entry):
    err=[];X=False;prev=[]
    for ty,pf,off,va,pa,fs,ms,al in L:
        if ty!=1: continue
        if fs>ms: err.append('filesz>memsz')
        if pf&3==3: err.append('RWX')
        if va%P!=off%P: err.append('incongruent')
        if pf&1:
            if va%P: err.append('exec segment not page aligned (loader would drop %d bytes)'%(va%P))
            if va<=entry<va+ms: X=True
        a,b=va//P*P,(va+ms+P-1)//P*P
        if any(max(a,c)<min(b,d) for c,d in prev): err.append('overlap')
        prev.append((a,b))
    if not X: err.append('entry not in exec segment')
    return err
bad=False
for root,_,fs in os.walk(sys.argv[1]):
    for n in fs:
        p=os.path.join(root,n)
        if os.path.islink(p): continue
        f=open(p,'rb').read(8192)
        if f[:8] not in (b"MZqFpD='",b"jartsr='",b"APEDBG='"):
            if f[:4]==b'\x7fELF': print('ELF ',p, struct.unpack_from('<HH',f,16))
            elif f[:4]==b'\xcf\xfa\xed\xfe': print('MachO',p)
            continue
        got=False
        for m in re.finditer(rb"printf '((?:[^'])*)'",f):
            s=re.sub(rb'\\([0-7]{1,3})',lambda k:bytes([int(k[1],8)&255]),m[1])
            if len(s)<64 or s[:4]!=b'\x7fELF' or struct.unpack_from('<H',s,18)[0]!=183: continue
            t,mm,v,entry,phoff,sh,fl,eh,phs,phn=struct.unpack_from('<HHIQQQIHHH',s,16)
            with open(p,'rb') as g: g.seek(phoff); d=g.read(phs*phn)
            L=[struct.unpack_from('<IIQQQQQQ',d,k*56) for k in range(phn)]
            got=True; err=rules(L,entry); bad=bad or bool(err); print('APE ',p[len(sys.argv[1]):],err or 'OK')
        if not got: bad=True; print('APE ',p,'NO arm64 image found')
sys.exit(bad)
