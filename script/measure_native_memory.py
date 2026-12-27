#!/usr/bin/env python3
"""macOS Release benchmark. Instrument only an isolated copy of tracked sources."""
import argparse
import ctypes
import hashlib
import json
import os
import pathlib
import platform
import shutil
import statistics
import subprocess
import tempfile
import time

from native_qa_fixture import generate, document_bytes

# Exercise the active workspace independently of window restoration or focus.
DRIVER = r'''
        Task { @MainActor [model = activeModel] in
            guard AppRuntimeOptions.isUIQAMode, ProcessInfo.processInfo.environment["RELAY_MEMORY_RUN"] == "1" else { return }
            let dir = AppRuntimeOptions.uiQADirectory
            func phase(_ value: String) {
                try! Data(value.utf8).write(to: dir.appending(path: "phase"), options: .atomic)
            }
            try? await Task.sleep(for: .seconds(2))
            guard model.modules.count == 100 else { phase("invalid-count"); return }
            phase("idle")
            try? await Task.sleep(for: .seconds(2))
            phase("metadata")
            await model.refreshModuleMetadataFromCache()
            phase("search")
            let query = "domain,fixture.invalid,direct"
            let modules = model.modules
            let plan = ModuleSearchIndex.contentLoadPlan(modules: modules, query: query, state: .empty)
            // SEARCH_LOOP
            let matches = ModuleSearchIndex.filterPlan(modules: modules, query: query, contentState: nextState, metadataState: .empty)
            guard matches.matches.count == 100, nextState.contentIndexCacheKeys.count == 100 else { phase("invalid-search"); return }
            phase("holding")
            try? await Task.sleep(for: .seconds(1))
            withExtendedLifetime(nextState) {}
            try? await Task.sleep(for: .milliseconds(400))
            phase("preview")
            guard let big = model.modules.first(where: { $0.name == "QA Editor 5MiB" }),
                  let preview = try? await model.previewContent(for: big), preview.utf8.count >= 5_000_000 else { phase("invalid-preview"); return }
            try! Data(preview.utf8).write(to: dir.appending(path: "preview"))
            phase("update")
            let ids = Set(model.modules.prefix(8).map(\.id))
            await model.updateAll(only: ids, refreshesScriptHubEngine: false)
            guard model.batchResult.completed == 8 && model.batchResult.failed.isEmpty else {
                phase("invalid-update-" + String(model.batchResult.completed) + "-" + model.statusMessage); return
            }
            phase("settle")
            try? await Task.sleep(for: .seconds(2))
            phase("after")
            try? await Task.sleep(for: .seconds(2))
            phase("done")
        }
'''

def build(folder):
    src = folder / 'source'
    src.mkdir(parents=True)
    files = subprocess.check_output([
        'git', 'ls-files', '-z', '--', 'SurgeRelay', 'SurgeRelayScriptWorker',
        'Surge Relay.xcodeproj', 'project.yml', 'Deployment', 'SurgeRelayTests', 'SurgeRelayUITests',
    ])
    for name in files.decode().split('\0'):
        if name and pathlib.Path(name).is_file():
            dest = src / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(name, dest)
    view = src / 'SurgeRelay/Views/ModulesView.swift'
    code = view.read_text()
    # Reuse the actual sidebar loop so the same benchmark can measure 3.8.3.
    loop = code[code.index('var nextState = plan.retainedState'):code.index('contentIndexState = nextState')]
    controller = src / 'SurgeRelay/WorkspaceController.swift'
    marker = 'if let errorMessage { activeModel.presentedError = errorMessage }'
    assert controller.read_text().count(marker) == 1
    controller.write_text(controller.read_text().replace(marker, marker + DRIVER.replace('// SEARCH_LOOP', loop)))
    with (folder / 'build.log').open('w') as log:
        subprocess.run([
            'xcodebuild', 'build', '-scheme', 'Surge Relay', '-project', 'Surge Relay.xcodeproj',
            '-configuration', 'Release', '-derivedDataPath', str(folder / 'dd'),
            '-destination', 'platform=macOS,arch=' + platform.machine(), 'CODE_SIGN_IDENTITY=-',
            'CODE_SIGN_STYLE=Manual', 'DEVELOPMENT_TEAM=', 'SWIFT_OPTIMIZATION_LEVEL=-O',
            'ENABLE_DEBUG_DYLIB=NO',
        ], cwd=src, stdout=log, stderr=subprocess.STDOUT, check=True)


def summarize(samples):
    result = {}
    for key in ['all'] + list(dict.fromkeys(row[1] for row in samples)):
        rows = [r for r in samples if key == 'all' or r[1] == key]
        metrics = (statistics.mean(r[2] for r in rows), max(r[2] for r in rows),
                   statistics.mean(r[3] for r in rows), max(r[3] for r in rows), max(r[4] for r in rows))
        result[key] = [round(x / 1048576, 2) for x in metrics] + [round(rows[-1][0] - rows[0][0] + .02, 3)]
    return result


def run(exe, root, drive, count):
    generate(root, [count])
    scenario = root / f'modules-{count}'
    modules = json.loads((scenario / 'Configuration/modules.json').read_text())
    for item in modules[3:16]:
        data = document_bytes(256 * 1024, item['name'])
        (scenario / 'Modules' / item['outputFileName']).write_bytes(data)
        (scenario / 'Cache/Components' / (item['id'] + '.cache')).write_bytes(data)
    env = dict(os.environ, SURGE_RELAY_UI_QA='1', SURGE_RELAY_UI_QA_ROOT=str(scenario), RELAY_MEMORY_RUN='1')
    lib = ctypes.CDLL('/usr/lib/libSystem.B.dylib')
    usage = (ctypes.c_uint64 * 64)()
    samples = []
    phase = scenario / 'phase'
    start = time.monotonic()
    proc = subprocess.Popen([str(exe), '--surge-relay-ui-qa', '-ApplePersistenceIgnoreState', 'YES'],
                            env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        while proc.poll() is None and time.monotonic() - start < 240:
            now = time.monotonic() - start
            stage = phase.read_text() if phase.exists() else 'launch'
            if drive and now > 15 and stage == 'launch':
                raise RuntimeError('benchmark driver did not start')
            if not drive:
                stage = 'launch' if now < 5 else ('idle' if now < 8 else 'done')
            if not samples or stage != samples[-1][1]:
                print(round(now, 2), stage, flush=True)
            if stage == 'done':
                break
            if stage.startswith('invalid'):
                raise RuntimeError(stage)
            # rusage_info_v4 starts with a 16-byte UUID. Indices 9, 8, 30 are
            # physical footprint, resident bytes and lifetime peak footprint.
            if lib.proc_pid_rusage(proc.pid, 4, ctypes.byref(usage)) == 0 and usage[9] > 0:
                samples.append((now, stage, usage[9], usage[8], usage[30]))
            time.sleep(.02)
        else:
            raise RuntimeError(('timeout or unexpected exit', proc.poll()))
    finally:
        if proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=10)
    result = summarize(samples)
    if 'idle' not in result or (drive and 'after' not in result):
        raise RuntimeError('incomplete samples')
    if drive:
        result['previewSHA256'] = hashlib.sha256((scenario / 'preview').read_bytes()).hexdigest()
    print(json.dumps(result), flush=True)
    return dict(summary=result, samples=samples, moduleCount=count)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('name', help='new result folder under build/memory')
    parser.add_argument('--runs', type=int, default=3)
    parser.add_argument('--app', type=pathlib.Path, help='startup and idle only on an unmodified QA-capable build')
    parser.add_argument('--count', type=int, choices=(100, 1000, 5000), default=100)
    args = parser.parse_args()
    if args.runs < 1 or pathlib.Path(args.name).name != args.name or args.name in ('', '.', '..'):
        parser.error('provide a new folder name and a positive run count')
    if args.count != 100 and not args.app:
        parser.error('the full workload requires 100 modules')
    folder = pathlib.Path('build/memory', args.name).resolve()
    folder.mkdir(parents=True, exist_ok=False)
    if args.app:
        app = args.app.resolve()
    else:
        build(folder)
        app = folder / 'dd/Build/Products/Release/Surge Relay.app'
    for i in range(args.runs):
        with tempfile.TemporaryDirectory(dir='/tmp', prefix='relay-memory-') as tmp:
            data = run(app / 'Contents/MacOS/Surge Relay', pathlib.Path(tmp) / 'fixture', not args.app, args.count)
            (folder / f'run-{i + 1}.json').write_text(json.dumps(data))
