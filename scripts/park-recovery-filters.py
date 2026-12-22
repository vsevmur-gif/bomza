"""Disable every miOS filter in the private Theos staging tree before packaging."""
import runpy
import sys
from pathlib import Path

def park(stage):
    if not stage.is_absolute() or stage.is_symlink() or stage.resolve() in (Path('/'), Path('/var/jb').resolve()):
        raise ValueError('Expected an absolute Theos staging directory')
    directory = stage/'Library/MobileSubstrate/DynamicLibraries'
    if not directory.is_dir() or directory.resolve() != stage.resolve()/'Library/MobileSubstrate/DynamicLibraries':
        raise ValueError('Invalid staging filter directory')
    modules = runpy.run_path(str(Path(__file__).with_name('check-package.py')))['MODULES']
    filters = [directory/(module+'.plist') for module in modules]
    for path in filters:
        parked = Path(str(path)+'.mios-disabled')
        if not path.is_file() or path.is_symlink() or parked.exists() or parked.is_symlink():
            raise ValueError('Expected one staged filter: '+path.name)
    for path in filters:
        path.rename(str(path)+'.mios-disabled')

if __name__ == '__main__':
    park(Path(sys.argv[1]))
