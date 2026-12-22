#!/usr/bin/env python3
"""Turn an isolated Recovery source copy into a seven-daemon build input."""
from pathlib import Path
import sys

RECOVERY = '''# The package ships parked filters. Also disable any remaining active legacy
# filters. The inert app library cannot enforce profile isolation or block
# ordinary application launches. No system service is restarted here.
/var/jb/usr/libexec/mios-injection-control disable

# The package manager must never restart securityd, cfprefsd or another
# critical service while installing an unverified dylib. A userspace reboot
# during installation could otherwise strand the device before the package
# manager has returned. Activation is handled separately after validation.
'''
PREVIEW = '''# Seven exact service filters are active after unpack. Do not restart
# system processes in the package manager; new processes see the filters.
# The application filter stays parked. Keep the controller for recovery.
'''

def preview_postinst(text):
    if text.count(RECOVERY) != 1:
        raise ValueError('Unexpected postinst activation block')
    return text.replace(RECOVERY, PREVIEW)


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('Usage: prepare-active-daemons.py <fresh source copy>')
    root = Path(sys.argv[1]).resolve(strict=True)
    make = root / 'Makefile'
    text = make.read_text()
    old = ('# Ship no active filters. A postinst-only switch is too late during unpack.\n'
           'after-stage::\n\tpython3 scripts/park-recovery-filters.py "$(THEOS_STAGING_DIR)"\n')
    new = ('# Keep the app library inert; ship only the seven exact executable filters.\n'
           'after-stage::\n\tpython3 scripts/park-app-filter.py "$(THEOS_STAGING_DIR)"\n')
    if text.count(old) != 1:
        raise SystemExit('Unexpected Makefile staging rule')
    make.write_text(text.replace(old, new))
    postinst = root / 'layout/DEBIAN/postinst'
    text = postinst.read_text()
    postinst.write_text(preview_postinst(text))
    control = root / 'control'
    text = control.read_text()
    for old, new in (
        ('Name: MiOS Recovery', 'Name: MiOS Service Preview'),
        ('Version: 1.5.19', 'Version: 1.5.19-4'),
        ('Description: Recovery only. No application injection or profile isolation. All filters parked before packaging.',
         'Description: Seven service filters active in pass-through mode. No request interception or application isolation.'),
    ):
        if text.count(old) != 1:
            raise SystemExit('Unexpected control metadata: ' + old)
        text = text.replace(old, new)
    control.write_text(text)
    print('Prepared seven active pass-through filters; application filter remains parked.')
