#!/usr/bin/env python3
"""Minimal UIApplication bundle runner, adapted from WeChatTextReplace's fixture.
Only Apple's installed Simulator SDK/runtime are used; no Xcode project or downloads.
"""
import hashlib
import json
import os
from pathlib import Path
import platform
import plistlib
import shutil
import signal
import subprocess
import sys
import tempfile
import time

root = Path(sys.argv[1]).resolve()
output = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else root / 'artifacts/KeyboardGlowEffectsUIKit'
name = 'KeyboardGlowEffectsUIKit'
bundle_id = 'com.minis.KeyboardGlowEffectsUIKitTests'
started = time.monotonic()
deadline = started + 600
active = None
log = None
udid = None
compiled = launched = False
report = None
receipt = {'suite': name, 'status': 'NOT_RUN', 'compiled': False, 'launched': False,
           'runtime_executed': False, 'scope': 'Simulator UIKit isolated layers, NOT iOS 16.5 Apple keyboard acceptance',
           'deadline_seconds': 600}

def remaining():
    value = deadline - time.monotonic()
    if value <= 0:
        raise TimeoutError('UIKit total deadline exceeded (600 seconds)')
    return value

def stop_child():
    if active is not None and active.poll() is None:
        try:
            os.killpg(active.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass

def alarm_handler(signum, frame):
    stop_child()
    raise TimeoutError('UIKit total deadline exceeded (600 seconds)')

def run(*args, allow_failure=False):
    global active
    command = list(map(str, args))
    text = '$ ' + ' '.join(command)
    print(text, file=sys.stderr, flush=True)
    log.write(text + '\n'); log.flush()
    active = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, start_new_session=True)
    try:
        text, _ = active.communicate(timeout=remaining())
    except BaseException:
        stop_child()
        raise
    code = active.returncode
    active = None
    log.write(text + '\n'); log.flush()
    if text:
        print(text, file=sys.stderr, end='' if text.endswith('\n') else '\n')
    if code and not allow_failure:
        raise RuntimeError('Command failed (%d): %s\n%s' % (code, ' '.join(command), text))
    return text.strip()

exit_code = 1
try:
    output.mkdir(parents=True, exist_ok=True)
    # Never accept a stale PASS, including when the current host cannot run UIKit.
    for suffix in ('.json', '-runner.json'):
        (output / (name + suffix)).unlink(missing_ok=True)
    log = (output / (name + '-build.log')).open('w', encoding='utf-8')
    if len(sys.argv) > 3:
        raise RuntimeError('Usage: tests/run_effects_uikit_tests.sh [report-directory]')
    if platform.system() != 'Darwin':
        raise RuntimeError('Requires macOS + installed Xcode iOS Simulator. Linux/iSH cannot compile or execute UIKit.')
    receipt['status'] = 'FAIL'
    signal.signal(signal.SIGALRM, alarm_handler)
    signal.setitimer(signal.ITIMER_REAL, remaining())
    receipt['xcode'] = run('xcodebuild', '-version')
    sdk_version = tuple(map(int, run('xcrun', '--sdk', 'iphonesimulator', '--show-sdk-version').split('.')))
    devices = json.loads(run('xcrun', 'simctl', 'list', 'devices', 'available', '--json'))['devices']
    candidates = []
    for runtime, entries in devices.items():
        if '.iOS-' not in runtime:
            continue
        version = tuple(map(int, runtime.split('.iOS-', 1)[1].split('-')))
        if version > sdk_version:
            continue
        for device in entries:
            if device.get('isAvailable', True):
                candidates.append((version, runtime, device))
    chosen = os.environ.get('KEYBOARDGLOW_SIMULATOR_UDID')
    if chosen:
        candidates = [item for item in candidates if item[2]['udid'] == chosen]
    if not candidates:
        raise RuntimeError('No available installed iOS Simulator device/runtime compatible with SDK; nothing downloaded. Optional KEYBOARDGLOW_SIMULATOR_UDID must select an installed device.')
    candidates.sort(key=lambda item: (item[2]['state'] == 'Booted', 'iPhone' in item[2]['name'], item[0]), reverse=True)
    _, runtime, device = candidates[0]
    udid = device['udid']
    # Boot as soon as the simulator is selected so first-run data migration
    # overlaps with compilation instead of consuming the runtime test budget.
    if device['state'] != 'Booted':
        run('xcrun', 'simctl', 'boot', udid)
    sdk = run('xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path')
    arch = platform.machine()
    if arch not in ('arm64', 'x86_64'):
        raise RuntimeError('Unsupported Simulator architecture: ' + arch)
    receipt.update(simulator_udid=udid, runtime=runtime, architecture=arch, sdk_path=sdk,
                   source_sha256={str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest() for p in
                       [root/'Sources/KeyboardGlowEffects.m', root/'Sources/KeyboardGlowStyle.m', root/'Sources/KeyboardGlowNative.m', root/'Sources/KeyboardGlowEffects.h', root/'Hooks/KeyboardGlowMain.xm', root/'tests/ui/KeyboardGlowUIKitTests.m', root/'tests/ui/PlainDisplayFixtures.inc', root/'tests/ui/KeyboardGlowNativeTests.inc', root/'tests/ui/KeyboardGlowRecoveryTests.inc']})
    with tempfile.TemporaryDirectory(prefix='KeyboardGlowUIKit-') as temporary:
        app = Path(temporary) / (name + '.app')
        app.mkdir()
        info = dict(CFBundleIdentifier=bundle_id, CFBundleExecutable=name,
                    CFBundleName=name, CFBundlePackageType='APPL', CFBundleVersion='1',
                    CFBundleShortVersionString='1.0', MinimumOSVersion='15.0',
                    UIDeviceFamily=[1, 2], LSRequiresIPhoneOS=True, UILaunchScreen={})
        (app / 'Info.plist').write_bytes(plistlib.dumps(info))
        run('xcrun', '--sdk', 'iphonesimulator', 'clang',
            '-target', arch + '-apple-ios15.0-simulator', '-isysroot', sdk,
            '-fobjc-arc', '-fblocks', '-fmodules', '-Wall', '-Wextra',
            '-framework', 'Foundation', '-framework', 'UIKit', '-framework', 'CoreGraphics', '-framework', 'QuartzCore',
            '-I', root/'Sources', '-I', root/'Headers', root/'tests/ui/KeyboardGlowUIKitTests.m',
            root/'Sources/KeyboardGlowEffects.m', root/'Sources/KeyboardGlowStyle.m',
            '-o', app/name)
        compiled = True
        run('/usr/bin/codesign', '--force', '--sign', '-', app)
        run('xcrun', 'simctl', 'bootstatus', udid, '-b')
        run('xcrun', 'simctl', 'install', udid, app)
        container = Path(run('xcrun', 'simctl', 'get_app_container', udid, bundle_id, 'data'))
        source = container / 'Documents' / (name + '.json')
        progress_source = container / 'Documents' / (name + '-progress.json')
        source.unlink(missing_ok=True)
        progress_source.unlink(missing_ok=True)
        run('xcrun', 'simctl', 'launch', '--terminate-running-process', udid, bundle_id)
        launched = True
        while not source.is_file():
            if progress_source.is_file():
                shutil.copy2(progress_source,output/(name+'-progress.json'))
            time.sleep(min(0.2, remaining()))
        report = json.loads(source.read_text(encoding='utf-8'))
        shutil.copy2(source, output/source.name)
        (output/(name+'-progress.json')).unlink(missing_ok=True)
        receipt['runtime_executed'] = True
        cases = report.get('cases', [])
        if (report.get('suite') != name or report.get('completed') is not True or
                report.get('main_thread') is not True or len(cases) < 20 or
                len({c['name'] for c in cases}) != len(cases) or
                report.get('total') != len(cases) or report.get('failed') != 0 or
                report.get('passed') != len(cases) or any(c.get('passed') is not True for c in cases)):
            raise RuntimeError('UIKit cases failed or report incomplete; inspect cases JSON')
        run('xcrun', 'simctl', 'terminate', udid, bundle_id)
    receipt['status'] = 'PASS'
    exit_code = 0
except Exception as error:
    stop_child()
    receipt['error'] = str(error)
    print('KeyboardGlow UIKit: ' + str(error), file=sys.stderr)
finally:
    receipt.update(compiled=compiled, launched=launched, seconds=round(time.monotonic()-started, 3))
    # Report is always generated, including unsupported hosts, compiler errors, and timeouts.
    output.mkdir(parents=True, exist_ok=True)
    (output/(name+'-runner.json')).write_text(json.dumps(receipt, indent=2)+'\n', encoding='utf-8')
    print(json.dumps({'runner': receipt, 'test_report': report}, indent=2), flush=True)
    if platform.system() == 'Darwin':
        signal.setitimer(signal.ITIMER_REAL, 0)
    if log:
        log.close()
sys.exit(exit_code)
