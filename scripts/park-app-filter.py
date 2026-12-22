#!/usr/bin/env python3
"""Park only the inert application filter in a private Theos staging tree."""
from pathlib import Path
import sys

if len(sys.argv) != 2:
    raise SystemExit('Expected one staging directory')
stage = Path(sys.argv[1])
if not stage.is_absolute() or stage.is_symlink() or stage.resolve() in (Path('/'), Path('/var/jb').resolve()):
    raise SystemExit('Invalid staging directory')
directory = stage / 'Library/MobileSubstrate/DynamicLibraries'
if not directory.is_dir() or directory.resolve() != stage.resolve() / 'Library/MobileSubstrate/DynamicLibraries':
    raise SystemExit('Invalid staging filter directory')
modules = ['MiOSTweak', 'MiOSSecurityd', 'MiOSCfPrefsd', 'MiOSContainermanagerd',
           'MiOSLsd', 'MiOSAccountsd', 'MiOSMediaServerd', 'MiOSSpringBoard']
for module in modules:
    path = directory / (module + '.plist')
    parked = Path(str(path) + '.mios-disabled')
    if not path.is_file() or path.is_symlink() or parked.exists() or parked.is_symlink():
        raise SystemExit('Invalid staged filter: ' + module)
(directory / 'MiOSTweak.plist').rename(directory / 'MiOSTweak.plist.mios-disabled')
