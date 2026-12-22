"""Generate an internal C allowlist for our sample, never a tweak-loader plist."""
from pathlib import Path
import runpy
import json
import sys
HOST='org.example.MiOSLab'
WIDGET=HOST+'.Widget'
def header(app, selection):
    select=runpy.run_path(str(Path(__file__).resolve().parents[1]/'scripts/check-opt-in.py'))['select']
    allowed=select(selection,[app])['selected']
    if HOST not in allowed or set(allowed)-{HOST,WIDGET}:
        raise ValueError('Only the local MiOSLab sample is supported')
    import plistlib
    if plistlib.loads((app/'Info.plist').read_bytes())['CFBundleIdentifier'] != HOST:
        raise ValueError('Unexpected host')
    return f'#define LAB_HOST "{HOST}"\n#define LAB_WIDGET "{WIDGET}"\n#define LAB_WIDGET_ENABLED {int(WIDGET in allowed)}\n'
if __name__=='__main__':
    if len(sys.argv)!=3:sys.exit('Usage: select_lab.py selection.json Sample.app')
    print(header(Path(sys.argv[2]),json.loads(Path(sys.argv[1]).read_text())),end='')
