#!/usr/bin/env python3
"""Offline review of a proposed app selection. No loader files are written."""
from pathlib import Path
import json
import plistlib
import re
import sys

def valid_id(value):
    if not isinstance(value,str) or len(value)>255 or not re.fullmatch(
            r'[A-Za-z0-9][A-Za-z0-9-]*(?:\.[A-Za-z0-9][A-Za-z0-9-]*)+', value):
        raise ValueError('Expected an exact reverse-DNS bundle identifier')
    if value.lower().split('.')[:2] in (['com','apple'],['com','mios']):
        raise ValueError('System, framework and recovery identifiers are excluded')
    return value

def select(selection, app_paths):
    if not isinstance(selection,list) or not selection:
        raise ValueError('Explicit selection required')
    opted={valid_id(value) for value in selection}
    if len(opted)!=len(selection):
        raise ValueError('Repeated selections')
    available={}
    def add(bundle,kind,parent=None):
        info=bundle/'Info.plist'
        if bundle.is_symlink() or info.is_symlink() or not info.is_file():
            raise ValueError('Expected local bundle metadata')
        meta=plistlib.loads(info.read_bytes())
        if not isinstance(meta,dict) or meta.get('CFBundlePackageType')!=kind:
            raise ValueError('Expected an app or extension, not a framework')
        value=valid_id(meta.get('CFBundleIdentifier'))
        if value in available or (parent and not value.startswith(parent+'.')):
            raise ValueError('Ambiguous or unrelated bundle')
        available[value]=parent
        return value
    for app in app_paths:
        if app.suffix!='.app':
            raise ValueError('Expected local .app directory')
        owner=add(app,'APPL')
        if (app/'PlugIns').is_symlink():
            raise ValueError('Unexpected linked extension directory')
        for extension in (app/'PlugIns').glob('*.appex'):
            add(extension,'XPC!',owner)
    if opted-available.keys():
        raise ValueError('Selection contains an unknown app or extension')
    for value in opted:
        if available[value] and available[value] not in opted:
            raise ValueError('Extension requires explicit parent selection')
    return {'mode':'offline-review','selected':sorted(opted),
            'excluded':sorted(available.keys()-opted),'activation':False}

if __name__=='__main__':
    if len(sys.argv)<3:
        sys.exit('Usage: check-opt-in.py selection.json Example.app [Other.app ...]')
    try:
        print(json.dumps(select(json.loads(Path(sys.argv[1]).read_text()),
                                list(map(Path,sys.argv[2:]))), indent=2))
    except (ValueError,OSError,plistlib.InvalidFileException) as error:
        sys.exit('Selection rejected: '+str(error))
