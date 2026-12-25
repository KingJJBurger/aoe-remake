"""Export local Godot packages on Linux after running build_local.sh."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
CLIENT = ROOT / 'godot-client'
DEST = ROOT / 'dist/gefecht'
HOME = Path.home()
SDK = Path(os.environ.get('ANDROID_HOME', HOME / 'Android/Sdk'))
JAVA = Path(os.environ.get('JAVA_HOME', '/usr/lib/jvm/java-17-openjdk-amd64'))


def environment(temp):
    env = dict(os.environ, JAVA_HOME=str(JAVA), ANDROID_HOME=str(SDK))
    for k in ('DATA', 'CONFIG', 'CACHE'):
        path = temp / k.lower()
        (path / 'godot').mkdir(parents=True)
        env[f'XDG_{k}_HOME'] = str(path)
    templates = Path(os.environ.get('XDG_DATA_HOME', HOME/'.local/share')) / 'godot/export_templates'
    (temp/'data/godot/export_templates').symlink_to(templates, target_is_directory=True)
    (temp/'config/godot/editor_settings-4.4.tres').write_text(f'''[gd_resource type="EditorSettings" format=3]

[resource]
export/android/java_sdk_path = "{JAVA}"
export/android/android_sdk_path = "{SDK}"
export/android/debug_keystore = "{HOME}/.android/debug.keystore"
''')
    return env


def export(temp, output, local):
    env = environment(temp)
    (temp/'target').symlink_to(ROOT/'target', target_is_directory=True)
    for platform in ('linux', 'windows', 'android'):
        (output/platform).mkdir(parents=True)
    for cd in ([False, True] if local else [False]):
        project = temp/('cd_client' if cd else 'client')
        ignored = ['.git', 'export_credentials.cfg']
        if not cd:
            ignored += ['original', 'intro_original*']
        shutil.copytree(CLIENT, project, ignore=shutil.ignore_patterns(*ignored))
        if cd:
            presets = project/'export_presets.cfg'
            presets.write_text(re.sub('^exclude_filter=.*', 'exclude_filter=""',
                                      presets.read_text(), flags=re.M))

        def godot(*args):
            subprocess.run(['godot', '--headless', *args], cwd=project, env=env, check=True)

        godot('--import')
        if not cd:
            godot('--export-release', 'Linux', output/'linux/AoE-Test.x86_64')
            godot('--export-release', 'Windows Desktop', output/'windows/AoE-Test.exe')
            shutil.copy2(ROOT/'target/release/aoe-server', output/'linux')
            shutil.copy2(CLIENT/'assets/fonts/windows/DejaVu-LICENSE.txt', output/'windows')
            for platform, lib in [('linux', 'libaoe_godot.so'), ('windows', 'aoe_godot.dll')]:
                if (output/platform/lib).read_bytes() != (ROOT/'target/release'/lib).read_bytes():
                    raise ValueError(f'Stale library: {lib}')
        apk = output/'android'/('AoE-Lokal-1997.apk' if cd else 'AoE-Test.apk')
        godot('--export-debug', 'Android', apk)
        signer = sorted((SDK/'build-tools').glob('*/apksigner'))[-1]
        subprocess.run([signer, 'verify', apk], env=env, check=True)
        with zipfile.ZipFile(apk) as archive:
            for abi in ('arm64-v8a', 'x86_64'):
                if archive.read(f'lib/{abi}/libaoe_godot.so') != (CLIENT/'bin/android'/abi/'libaoe_godot.so').read_bytes():
                    raise ValueError(f'Stale Android library: {abi}')
            for name in ('index', 'orders', 'personalities'):
                asset = f'assets/themes/original/classic/{name}.json'
                if cd:
                    if archive.read('assets/'+asset) != (CLIENT/asset).read_bytes():
                        raise ValueError(f'Stale {name}')
                elif 'assets/'+asset in archive.namelist():
                    raise ValueError(f'Unexpected CD asset {name}')
        print(f'Verified {apk.name}', flush=True)


def archives(output, local):
    assets = output/'original_assets'
    if local:
        shutil.copytree(CLIENT/'assets/themes/original', assets,
                        ignore=shutil.ignore_patterns('*.import', '*.uid'))
        (assets/'video').mkdir(exist_ok=True)
        shutil.copy2(CLIENT/'assets/video/intro_original.ogv', assets/'video')
    def make_zip(filename, files):
        with zipfile.ZipFile(output/filename, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=2) as archive:
            for path, name in files:
                archive.write(path, name)
    originals = [(p, p.relative_to(output)) for p in sorted(assets.rglob('*')) if p.is_file()]
    if local:
        make_zip('original_assets.zip', originals)
    for cd in ([False, True] if local else [False]):
        name = 'AoE-Lokal-1997' if cd else 'AoE'
        windows = [(p, p.name) for p in sorted((output/'windows').iterdir()) if p.is_file()]
        make_zip(name+'-Windows-x64.zip', windows + (originals if cd else []))
        with tarfile.open(output/(name+'-Linux-x64.tar.gz'), 'w:gz', compresslevel=2) as archive:
            for p in sorted((output/'linux').iterdir()):
                archive.add(p, arcname=p.name)
            if cd:
                archive.add(assets, arcname=assets.name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--include-local-cd', action='store_true',
                        help='Also create private packages with the locally extracted CD assets')
    local = parser.parse_args().include_local_cd
    DEST.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DEST) as temp:
        output = Path(temp)/'output'
        export(Path(temp), output, local)
        archives(output, local)
        # Keep previous playable packages in place until the new exports pass checks.
        for file in output.rglob('*'):
            if file.is_file():
                dest = DEST/file.relative_to(output)
                dest.parent.mkdir(parents=True, exist_ok=True)
                file.replace(dest)
        link = DEST/'linux/original_assets'
        if local and not link.exists() and not link.is_symlink():
            link.symlink_to('../original_assets', target_is_directory=True)
    print('Packages in', DEST)


if __name__ == '__main__':
    main()
