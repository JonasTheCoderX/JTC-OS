# Packs the folder "package" into an unsigned .msix (a zip with a block map). Build.ps1 in settings runs it: pack.py <folder> <file>
import os,sys,zipfile,hashlib,base64
src,out=sys.argv[1:]; files=[]
for d,_,n in os.walk(src):
    for f in n: p=os.path.join(d,f); files.append((os.path.relpath(p,src),open(p,'rb').read()))
files.sort(key=lambda f:f[0]=='AppxManifest.xml')
bm='<?xml version="1.0" encoding="UTF-8" standalone="no"?><BlockMap xmlns="http://schemas.microsoft.com/appx/2010/blockmap" HashMethod="http://www.w3.org/2001/04/xmlenc#sha256">'
for n,d in files:
    bm+=f'<File Name="{n.replace("/",chr(92))}" Size="{len(d)}" LfhSize="{30+len(n)}">'+''.join(f'<Block Hash="{base64.b64encode(hashlib.sha256(d[i:i+65536]).digest()).decode()}"/>' for i in range(0,len(d),65536))+'</File>'
bm+='</BlockMap>'
ct='<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="png" ContentType="image/png"/><Default Extension="xml" ContentType="application/vnd.ms-appx.manifest+xml"/><Override PartName="/AppxBlockMap.xml" ContentType="application/vnd.ms-appx.blockmap+xml"/></Types>'
with zipfile.ZipFile(out,'w',zipfile.ZIP_STORED) as z:
    for n,d in files+[('AppxBlockMap.xml',bm.encode()),('[Content_Types].xml',ct.encode())]:
        i=zipfile.ZipInfo(n.replace('\\','/'),(2027,1,1,0,0,0)); i.create_system=0; z.writestr(i,d)
print(out,os.path.getsize(out))
