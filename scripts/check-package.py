#!/usr/bin/env python3
"""Check actual .deb contents; this does not verify signing or device behavior."""
from pathlib import Path, PurePosixPath
import io, json, plistlib, runpy, struct, sys, tarfile
MODULES = ['MiOSTweak','MiOSSecurityd','MiOSCfPrefsd','MiOSContainermanagerd','MiOSLsd','MiOSAccountsd','MiOSMediaServerd','MiOSSpringBoard']
PROCESSES = dict(zip(MODULES[1:], ['securityd','cfprefsd','containermanagerd','lsd','accountsd','mediaserverd','SpringBoard']))
def ar_members(data):
    if not data.startswith(b'!<arch>\n'): raise ValueError('Not a Debian ar archive')
    pos=8; out={}
    while pos < len(data):
        head=data[pos:pos+60]
        if len(head)!=60 or head[58:]!=b'`\n': raise ValueError('Invalid ar header')
        size=int(head[48:58]); name=head[:16].decode().strip().rstrip('/')
        end=pos+60+size
        if size<0 or end>len(data) or name in out: raise ValueError('Invalid ar member')
        out[name]=data[pos+60:end];pos=end+(size%2)
    return out

def tar_members(data):
    out={}; seen=set()
    with tarfile.open(fileobj=io.BytesIO(data),mode='r:*') as archive:
        for entry in archive:
            path=PurePosixPath(entry.name)
            if path.is_absolute() or '..' in path.parts: raise ValueError('Unsafe package path')
            name=str(path)
            if name in seen: raise ValueError('Duplicate package path: '+name)
            seen.add(name)
            if entry.isdir(): continue
            if not entry.isreg(): raise ValueError('Package link or special file: '+name)
            if name in ('preinst','postinst','var/jb/usr/libexec/mios-injection-control') and (entry.uid or not entry.mode & 0o100 or entry.mode & 0o022):
                raise ValueError('Invalid ownership/mode: '+name)
            out[name]=archive.extractfile(entry).read()
    return out

def ios_deployment(data):
    """Check the device deployment target, independently of SDK and CPU."""
    ncmds, size = struct.unpack_from('<II', data, 16)
    pos, end = 32, 32 + size
    if end > len(data) or ncmds > size // 8:
        raise ValueError('Truncated Mach-O load commands')
    target = None
    for _ in range(ncmds):
        if pos + 8 > end:
            raise ValueError('Missing Mach-O load command')
        cmd, length = struct.unpack_from('<II', data, pos)
        if length < 8 or length % 8 or pos + length > end:
            raise ValueError('Invalid Mach-O load command size')
        if cmd in (0x32, 0x25):  # LC_BUILD_VERSION or LC_VERSION_MIN_IPHONEOS
            if target is not None:
                raise ValueError('Duplicate Mach-O deployment target')
            if cmd == 0x32:
                if length < 24:
                    raise ValueError('Truncated LC_BUILD_VERSION')
                platform, target, sdk, tools = struct.unpack_from('<IIII', data, pos + 8)
                if platform != 2:
                    raise ValueError('Expected iOS device platform')
                if length != 24 + tools * 8:
                    raise ValueError('Invalid build tool count')
            else:
                if length != 16:
                    raise ValueError('Invalid LC_VERSION_MIN_IPHONEOS')
                target, sdk = struct.unpack_from('<II', data, pos + 8)
        pos += length
    if pos != end or not target:
        raise ValueError('Invalid or missing Mach-O iOS deployment target')
    if target > 0x000f0300:
        raise ValueError('Deployment target exceeds iOS 15.3')
    return target, sdk

def check_recovery_slice(data):
    # Fail on registration tables even if the image has been stripped.
    forbidden = (b'__objc_classlist', b'__objc_nlclslist', b'__objc_catlist',
                 b'__objc_nlcatlist', b'__mod_init_func', b'__init_offsets',
                 b'MiOSLocationDelegate', b'MiOSStandaloneEarlyBoot')
    if any(token in data for token in forbidden):
        raise ValueError('Recovery contains Objective-C registration or initializers')
    if b'miOS-recovery-no-app-injection-v1' not in data:
        raise ValueError('Missing recovery marker')
    pos = 32
    for _ in range(struct.unpack_from('<I',data,16)[0]):
        command, size = struct.unpack_from('<II',data,pos)
        if command in (0x11, 0x1a):
            raise ValueError('Unexpected recovery initializer')
        pos += size

def macho_arches(data, expected_type, recovery=False, daemon=None):
    if data[:4] in (b'\xca\xfe\xba\xbe', b'\xca\xfe\xba\xbf'):
        wide=data[:4]==b'\xca\xfe\xba\xbf';n=struct.unpack_from('>I',data,4)[0]
        stride=32 if wide else 20
        table_end=8+n*stride
        if n<1 or n>16 or table_end>len(data): raise ValueError('Invalid universal Mach-O')
        result=set()
        spans=[]
        for i in range(n):
            pos=8+i*stride
            cpu,subtype,off,size=struct.unpack_from('>IIQQ' if wide else '>IIII',data,pos)
            if off<table_end or size<32 or off+size>len(data): raise ValueError('Truncated Mach-O slice')
            if any(off<end and begin<off+size for begin,end in spans):
                raise ValueError('Overlapping Mach-O slices')
            spans.append((off,off+size))
            if data[off:off+4]!=b'\xcf\xfa\xed\xfe':
                raise ValueError('Expected thin arm64 slice')
            inner_cpu,inner_subtype=struct.unpack_from('<II',data,off+4)
            if cpu!=inner_cpu or (subtype & 0xffffff)!=(inner_subtype & 0xffffff):
                raise ValueError('Universal table and slice architecture differ')
            arch=macho_arches(data[off:off+size],expected_type,recovery,daemon)
            if result & arch: raise ValueError('Duplicate Mach-O architecture')
            result.update(arch)
        return result
    if data[:4]!=b'\xcf\xfa\xed\xfe' or len(data)<32: raise ValueError('Expected 64-bit Mach-O')
    cpu,subtype,kind=struct.unpack_from('<III',data,4)
    if cpu!=0x100000c or kind!=expected_type: raise ValueError('Wrong Mach-O CPU or file type')
    abi=subtype >> 24
    subtype &= 0xffffff
    if subtype not in (0,2): raise ValueError('Unsupported arm64 subtype')
    if subtype==2 and abi!=0x80: raise ValueError('Old arm64e ABI; rebuild with macOS Xcode for iOS 15 system processes')
    ios_deployment(data)
    if recovery: check_recovery_slice(data)
    if daemon:
        marker = b'miOS-daemon-preview-no-interception-v1:' + daemon.encode('ascii') + b'\0'
        if marker not in data:
            raise ValueError('Missing pass-through marker in '+('arm64e' if subtype==2 else 'arm64')+' slice')
    return {'arm64e' if subtype==2 else 'arm64'}

def check_package(path, active_daemons=False):
    members=ar_members(Path(path).read_bytes())
    def member(prefix):
        names=[n for n in members if n.startswith(prefix)]
        if len(names)!=1: raise ValueError('Missing/duplicate '+prefix)
        return tar_members(members[names[0]])
    control=member('control.tar'); files=member('data.tar')
    metadata=dict(line.split(': ',1) for line in control['control'].decode().splitlines() if ': ' in line)
    if metadata.get('Package')!='com.mios.tweak' or metadata.get('Architecture')!='iphoneos-arm64': raise ValueError('Wrong package identity/architecture')
    expected_version = '1.5.19-4' if active_daemons else '1.5.19'
    if metadata.get('Version') != expected_version: raise ValueError('Unexpected package version')
    expected_name = 'MiOS Service Preview' if active_daemons else 'MiOS Recovery'
    if metadata.get('Name')!=expected_name: raise ValueError('Unexpected package name')
    if 'com.opa334.libsandy (>= 1.1.6)' not in metadata.get('Depends',''): raise ValueError('Missing current libSandy dependency')
    if 'com.opa334.libundirect (>= 1.1.5)' not in metadata.get('Depends',''): raise ValueError('Missing libundirect runtime dependency')
    project=Path(__file__).resolve().parents[1]
    for script in ('preinst','postinst'):
        expected = (project/'layout/DEBIAN'/script).read_bytes()
        if script == 'postinst' and active_daemons and b'mios-injection-control disable' in expected:
            transform = runpy.run_path(str(project/'scripts/prepare-active-daemons.py'))['preview_postinst']
            expected = transform(expected.decode()).encode()
        if control.get(script) != expected:
            raise ValueError('Unexpected or missing installer: '+script)
    for script in ('prerm','postrm','config','triggers'):
        if script in control: raise ValueError('Unexpected recovery script: '+script)
    if files.get('var/jb/usr/libexec/mios-injection-control') != (project/'layout/usr/libexec/mios-injection-control').read_bytes():
        raise ValueError('Unexpected recovery controller')
    postinst=control.get('postinst',b'')
    if b'kickstart' in postinst or b'mios-reload-services' in postinst: raise ValueError('Installer must not restart services')
    if not files.get('var/jb/usr/libexec/mios-injection-control'): raise ValueError('Missing recovery switch')
    if (b'mios-injection-control disable' in postinst) == active_daemons:
        raise ValueError('Incorrect installer activation mode')
    prefix='var/jb/Library/MobileSubstrate/DynamicLibraries/'
    if not active_daemons and any(name.startswith(prefix) and name.endswith('.plist') for name in files):
        raise ValueError('Recovery must not ship active filters')
    allowed = {prefix + module + suffix for module in MODULES for suffix in (
        '.dylib', '.plist' if active_daemons and module != 'MiOSTweak' else '.plist.mios-disabled')}
    for name in files:
        if ('/LaunchDaemons/' in name or '/LaunchAgents/' in name or
            name.startswith(('var/jb/usr/lib/TweakInject/', prefix)) and name not in allowed or
            name.endswith('.dylib') and name not in allowed):
            raise ValueError('Unexpected loader or service file: '+name)
    inventory=[]
    for module in MODULES:
        data=files.get(prefix+module+'.dylib')
        if not data: raise ValueError('Missing library: '+module)
        try:
            arch=macho_arches(data,6,recovery=(module=='MiOSTweak'),daemon=PROCESSES.get(module))
        except ValueError as error:
            raise ValueError(module+': '+str(error)) from error
        if arch!={'arm64','arm64e'}: raise ValueError(module+' requires arm64 AND arm64e')
        active = active_daemons and module != 'MiOSTweak'
        expected_path = prefix+module+'.plist'+('' if active else '.mios-disabled')
        unwanted_path = prefix+module+'.plist'+('.mios-disabled' if active else '')
        if unwanted_path in files: raise ValueError('Conflicting filter: '+module)
        filter_bytes=files.get(expected_path)
        if not filter_bytes: raise ValueError('Missing filter: '+module)
        filt=plistlib.loads(filter_bytes)
        expected={'Filter':{'Bundles':['com.mios.recovery.inactive']}} if module=='MiOSTweak' else {'Filter':{'Executables':[PROCESSES[module]]}}
        if filt!=expected: raise ValueError('Unexpected filter: '+module)
        inventory.append({'module':module,'bytes':len(data),'architectures':sorted(arch)})
    app='var/jb/Applications/MiOS.app/'
    macho_arches(files[app+'MiOS'],2)
    info=plistlib.loads(files[app+'Info.plist'])
    minimum=info.get('MinimumOSVersion')
    if minimum is not None:
        parts=minimum.split('.') if isinstance(minimum,str) else []
        if not 1<=len(parts)<=3 or not all(p.isascii() and p.isdecimal() for p in parts):
            raise ValueError('Invalid UI MinimumOSVersion')
        if tuple(map(int,parts+['0']*(3-len(parts)))) > (15,3,0):
            raise ValueError('UI MinimumOSVersion exceeds iOS 15.3')
    if info.get('CFBundleVersion')!=metadata.get('Version','').split('-',1)[0]: raise ValueError('UI/package versions differ')
    for name in ['MiOS-Profile','MiOS-SettingsWriter','MiOS-Daemons']:
        plistlib.loads(files['var/jb/Library/libSandy/'+name+'.plist'])
    return {'package':Path(path).name,'version':metadata['Version'],'compressed_bytes':Path(path).stat().st_size,'modules':inventory,
            'mode':'pass-through-preview' if active_daemons else 'recovery',
            'active_service_filters':7 if active_daemons else 0,
            'daemon_pass_through_markers':True,'service_hooks_enabled':False,'app_isolation':False,'device_tested':False}
if __name__=='__main__':
    try:
        active_daemons = sys.argv[1] == '--active-daemons'
        if active_daemons:
            target=Path(sys.argv[2])
        elif sys.argv[1] == '--latest':
            packages=list(Path(sys.argv[2]).glob('com.mios.tweak_*.deb'))
            if not packages: raise ValueError('No built miOS package found')
            target=max(packages,key=lambda p:p.stat().st_mtime_ns)
        else: target=Path(sys.argv[1])
        report=check_package(target, active_daemons=active_daemons)
        print(json.dumps(report,indent=2))
    except (ValueError, KeyError, OSError, tarfile.TarError, struct.error, IndexError) as error:
        sys.exit('PACKAGE CHECK FAILED: '+str(error))
