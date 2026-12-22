#!/usr/bin/env python3
"""Apply installer-only revision 1.5.2-2 to a verified 1.5.2 package.
Does not execute or modify any Mach-O binary.
"""
import copy, hashlib, importlib.util, io, json, math, sys, tarfile
from pathlib import Path
sys.dont_write_bytecode = True
root=Path(__file__).resolve().parents[1]
assert 'Version: 1.5.2-2\n' in (root/'control').read_text(), 'This installer-only repacker cannot build native revisions; use build-rootless.sh'
spec=importlib.util.spec_from_file_location('audit',root/'scripts/check-package.py')
audit=importlib.util.module_from_spec(spec);spec.loader.exec_module(audit)
def rebuild_tar(blob, replacements):
    out=io.BytesIO();pending=dict(replacements)
    with tarfile.open(fileobj=io.BytesIO(blob),mode='r:*') as old, tarfile.open(fileobj=out,mode='w:xz') as new:
        names={str(Path(i.name)) for i in old.getmembers()}
        parents=set()
        for name in pending:
            parents.update(str(p) for p in Path(name).parents if str(p)!='.')
        for name in sorted(parents,key=lambda s:(s.count('/'),s)):
            if name in names:continue
            info=tarfile.TarInfo('./'+name);info.type=tarfile.DIRTYPE;info.mode=0o755;new.addfile(info)
        for info in old.getmembers():
            name=str(Path(info.name));data=old.extractfile(info).read() if info.isfile() else None
            if name in pending:
                data,mode=pending.pop(name);info=copy.copy(info);info.mode=mode;info.size=len(data);info.uid=info.gid=0;info.uname=info.gname='root'
            new.addfile(info,io.BytesIO(data) if data is not None else None)
        for name,(data,mode) in pending.items():
            info=tarfile.TarInfo('./'+name);info.size=len(data);info.mode=mode;info.uname=info.gname='root';new.addfile(info,io.BytesIO(data))
    return out.getvalue()
def ar(members):
    data=b'!<arch>\n'
    for name,value in members:
        data+=f'{name+"/":<16}{0:<12}{0:<6}{0:<6}{100644:<8}{len(value):<10}`\n'.encode()+value
        if len(value)%2:data+=b'\n'
    return data
source=Path(sys.argv[1]);destination=Path(sys.argv[2])
assert source.resolve()!=destination.resolve()
assert not destination.exists(),'Refusing to overwrite an existing artifact'
assert audit.check_package(source)['version']=='1.5.2','Expected original 1.5.2 binary package'
members=audit.ar_members(source.read_bytes())
control_name=next(n for n in members if n.startswith('control.tar'))
data_name=next(n for n in members if n.startswith('data.tar'))
assert set(members)=={'debian-binary',control_name,data_name},'Unexpected extra archive/signature members'
old_control=audit.tar_members(members[control_name]);old_files=audit.tar_members(members[data_name])
metadata=old_control['control'].decode().splitlines();helper=(root/'layout/usr/libexec/mios-reload-services').read_bytes()
metadata=['Version: 1.5.2-2' if line.startswith('Version: ') else 'Installed-Size: '+str(int(line.split(': ',1)[1])+math.ceil(len(helper)/1024)+8) if line.startswith('Installed-Size: ') else line for line in metadata]
control=rebuild_tar(members[control_name],{'control':(('\n'.join(metadata)+'\n').encode(),0o644),'postinst':((root/'layout/DEBIAN/postinst').read_bytes(),0o755)})
data=rebuild_tar(members[data_name],{'var/jb/usr/libexec/mios-reload-services':(helper,0o755)})
destination.parent.mkdir(parents=True,exist_ok=True)
destination.write_bytes(ar([('debian-binary',b'2.0\n'),('control.tar.xz',control),('data.tar.xz',data)]))
new_files=audit.tar_members(data)
assert all(new_files[n]==d for n,d in old_files.items()),'An original payload file changed'
with tarfile.open(fileobj=io.BytesIO(data),mode='r:*') as archive:
    info=next(i for i in archive if str(Path(i.name))=='var/jb/usr/libexec/mios-reload-services')
    assert info.mode==0o755 and info.uid==0 and info.gid==0
report=audit.check_package(destination)
report['original_payload_preserved']=True
report['binary_sha256']={Path(n).name:hashlib.sha256(d).hexdigest() for n,d in old_files.items() if n.endswith('.dylib') or n.endswith('/MiOS.app/MiOS')}
report['sha256']=hashlib.sha256(destination.read_bytes()).hexdigest()
print(json.dumps(report,indent=2))
