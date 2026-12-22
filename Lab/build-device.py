#!/usr/bin/env python3
"""Build a development IPA on macOS, with an opt-in Share extension."""
from pathlib import Path
import argparse, datetime, hashlib, plistlib, subprocess, sys, tempfile, re, shutil

BASE = Path(__file__).resolve().parent

def require(test, message):
    if not test:
        raise ValueError(message)

def identity(profile, cert):
    ent = profile['Entitlements']
    team = ent['com.apple.developer.team-identifier']
    prefix = profile['ApplicationIdentifierPrefix'][0]
    full = ent['application-identifier']
    require(re.fullmatch('[A-Z0-9]{10}', team) and team in profile['TeamIdentifier']
            and full.startswith(prefix+'.'), 'Inconsistent team or prefix')
    require('iOS' in profile['Platform'] and profile['ProvisionedDevices']
            and ent.get('get-task-allow') is True, 'Use an iOS development profile listing your iPhone')
    require(profile['ExpirationDate'] > datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None),
            'Expired profile')
    require(any(hashlib.sha1(c).hexdigest().upper()==cert for c in profile['DeveloperCertificates']),
            'Signing certificate is absent from the profile')
    return full[len(prefix)+1:], {k:ent[k] for k in (
        'application-identifier','com.apple.developer.team-identifier','get-task-allow')}

def configure(host, share, cert):
    bid, ent = identity(host, cert)
    require(re.fullmatch(r'[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+\.MiOSLab', bid)
            and not bid.lower().startswith(('com.apple.','com.mios.')) and len(bid)<240,
            'Use an explicit ID such as net.yourteam.MiOSLab')
    ids = [bid]
    ents = [ent]
    header = f'#define LAB_HOST "{bid}"\n#define LAB_WIDGET "{bid}.Share"\n#define LAB_WIDGET_ENABLED {int(share is not None)}\n'
    if share is not None:
        sid, sent = identity(share, cert)
        require(sid==bid+'.Share' and host['TeamIdentifier']==share['TeamIdentifier']
                and host['ApplicationIdentifierPrefix']==share['ApplicationIdentifierPrefix']
                and set(host['ProvisionedDevices']).intersection(share['ProvisionedDevices']),
                'Share requires the same team, device and an exact .Share ID')
        group = 'group.'+bid
        for profile, e in [(host,ent),(share,sent)]:
            key='com.apple.security.application-groups'
            require(group in profile['Entitlements'].get(key, []), 'Both profiles must include '+group)
            e[key]=[group]
        header += f'#define LAB_GROUP "{group}"\n'
        ids.append(sid)
        ents.append(sent)
    return ids, ents, header

def metadata(bid, extension):
    info=plistlib.loads((BASE/'Info.plist').read_bytes())
    info.update(CFBundleIdentifier=bid, CFBundleSupportedPlatforms=['iPhoneOS'], DTPlatformName='iphoneos')
    if extension:
        del info['UILaunchScreen'], info['LSRequiresIPhoneOS']
        info.update(CFBundleExecutable='MiOSLabShare', CFBundleName='MiOSLabShare',
                    CFBundleDisplayName='miOS Lab Share', CFBundlePackageType='XPC!',
                    NSExtension=dict(NSExtensionPointIdentifier='com.apple.share-services',
                    NSExtensionPrincipalClass='LabView',NSExtensionAttributes=dict(
                    NSExtensionActivationRule=dict(NSExtensionActivationSupportsText=True))))
    return info

def build():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--certificate', required=True, help='40 hex characters from security find-identity -v -p codesigning')
    parser.add_argument('--host', required=True, type=Path)
    parser.add_argument('--share', type=Path, help='Explicitly opt in with a separate development profile')
    args=parser.parse_args()
    require(sys.platform=='darwin','Requires macOS with Xcode')
    cert=args.certificate.upper()
    require(re.fullmatch('[0-9A-F]{40}',cert),'Expected a signing identity fingerprint')
    require(cert in subprocess.check_output(['security','find-identity','-v','-p','codesigning'],text=True),
            'Signing identity unavailable')
    paths=[args.host]+([args.share] if args.share else [])
    profiles=[plistlib.loads(subprocess.check_output(['security','cms','-D','-i',str(p)])) for p in paths]
    ids, ents, header=configure(profiles[0],profiles[1] if args.share else None,cert)
    sdk=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'],text=True).strip()
    with tempfile.TemporaryDirectory() as td:
        tmp=Path(td)
        (tmp/'LabSelectionFilter.h').write_text(header)
        app=tmp/'Payload/MiOSLab.app'
        for i in reversed(range(len(ids))):
            bundle=app/'PlugIns/MiOSLabShare.appex' if i else app
            bundle.mkdir(parents=True,exist_ok=True)
            info=metadata(ids[i],i)
            (bundle/'Info.plist').write_bytes(plistlib.dumps(info,fmt=plistlib.FMT_BINARY))
            shutil.copyfile(paths[i],bundle/'embedded.mobileprovision')
            sign=tmp/'app.entitlements'
            sign.write_bytes(plistlib.dumps(ents[i]))
            flags=['-fapplication-extension','-Wl,-e,_NSExtensionMain'] if i else []
            subprocess.run(['xcrun','--sdk','iphoneos','clang','-target','arm64-apple-ios15.3',
                            '-isysroot',sdk,'-fobjc-arc','-fblocks',f'-DLAB_SHARE={i}','-I',str(tmp),
                            '-framework','UIKit','-framework','Foundation',*flags,str(BASE/'MiOSLab.c'),
                            str(BASE/'main.m'),'-o',str(bundle/info['CFBundleExecutable'])],check=True)
            subprocess.run(['codesign','--force','--sign',cert,'--entitlements',str(sign),
                            '--generate-entitlement-der',str(bundle)],check=True)
            subprocess.run(['codesign','--verify','--strict',str(bundle)],check=True)
        out=Path(tempfile.mkdtemp(prefix='LabBuild.',dir=BASE))/'MiOSLab.ipa'
        subprocess.run(['ditto','-c','-k','--keepParent',str(tmp/'Payload'),str(out)],check=True)
        print(out)

if __name__=='__main__':
    try: build()
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as exc:
        sys.exit('Build stopped: '+str(exc))
