#!/usr/bin/env python3
"""Compile actual wrappers to LLVM IR and check argument counts for both ABIs.
This verifies compiler lowering, not private Apple method signatures or live hooks.
"""
import argparse, json, re, subprocess, tempfile
from pathlib import Path

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', nargs='+', help='Compiler command, e.g. /path/to/zig clang')
    parser.add_argument('--sdk')
    parser.add_argument('--resource-include')
    args = parser.parse_args()
    compiler = args.compiler or [subprocess.check_output(['xcrun','--sdk','iphoneos','--find','clang'],text=True).strip()]
    sdk = args.sdk or subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'],text=True).strip()
    root = Path(__file__).resolve().parents[1]
    expected = {
        'MiOSCfPrefsd.m': {'direct0_0':11, 'message0_0':12, 'direct1_0':10, 'message1_0':11},
        'MiOSContainermanagerd.m': {'direct_0':1, 'message_0':2},
        'MiOSLsd.m': {'basic':3, 'messageBasic':4, 'full':5, 'messageFull':6},
    }
    rows = []
    with tempfile.TemporaryDirectory() as temp:
        fixture = Path(temp)/'fixture.m'
        fixture.write_text('''__attribute__((objc_root_class))
@interface MiOSABIProbe
- (id)probe:(id)value flag:(_Bool)flag __attribute__((objc_direct));
@end
@implementation MiOSABIProbe
- (id)probe:(id)value flag:(_Bool)flag { return flag ? value : (id)0; }
@end
id MiOSABICall(MiOSABIProbe *obj, id value) { return [obj probe:value flag:1]; }
''')
        for arch in ['arm64','arm64e']:
            for source in [fixture]+[root/'DaemonHooks'/name for name in expected]:
                output = Path(temp)/'output.ll'
                command = compiler+['-target',arch+'-apple-ios15.3','-isysroot',sdk,'-fobjc-arc','-fblocks','-O0','-S','-emit-llvm',str(source),'-o',str(output)]
                if args.resource_include: command += ['-isystem',args.resource_include]
                subprocess.run(command,check=True,capture_output=True,text=True)
                ir = output.read_text()
                counts = {}
                for name, params in re.findall(r'^define [^\n]*?@("[^"\n]+"|[^\s(]+)\(([^\n]*?)\)', ir, re.M):
                    counts[name] = len(params.split(',')) if params else 0
                checks = expected.get(source.name)
                if checks is None:
                    names = [name for name in counts if 'MiOSABIProbe probe:flag:' in name]
                    if len(names) != 1: raise RuntimeError('objc_direct fixture symbol missing/ambiguous')
                    checks = {names[0]:3}
                for name, required in checks.items():
                    actual = counts.get(name)
                    if actual != required: raise RuntimeError(f'{arch} {source.name}:{name}: {actual} arguments, expected {required}')
                    rows.append({'architecture':arch,'source':source.name,'function':name,'arguments':actual})
    print(json.dumps({'checks_passed':len(rows),'device_tested':False,'checks':rows},indent=2))
if __name__ == '__main__':
    main()
