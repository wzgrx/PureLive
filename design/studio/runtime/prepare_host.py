"""Set up a disposable Flutter preview workspace with only the Studio sample assets."""
import argparse,shutil,subprocess
from pathlib import Path

runtime=Path(__file__).resolve().parent
design=runtime.parents[1]
ui=design.parent/'native/astra_ui'
args=argparse.ArgumentParser()
args.add_argument('folder',type=Path,help='New, empty workspace for the preview runner')
args.add_argument('--platform',choices=['windows','linux','android','macos','ios'],required=True)
args.add_argument('--evidence',type=Path,help='Original local design folder containing the saved brand marks')
opt=args.parse_args()
marks=(opt.evidence or design)/'assets'
if not (marks/'mark_app.webp').is_file():
 raise SystemExit('Flutter proof capture requires the original marks in --evidence <design folder>. The offline editor runs without them.')
base=opt.folder.resolve()
if base.exists()and any(base.iterdir()):raise SystemExit('Choose a new folder, the workspace already contains files')
base.mkdir(exist_ok=True,parents=True)
target=base/'preview_host'
flutter=shutil.which('flutter')
if not flutter:raise SystemExit('Flutter SDK missing from PATH')
subprocess.run([flutter,'--no-version-check','create','--platforms',opt.platform,'--org','dev.purelive.studio','--no-pub','preview_host'],cwd=base,check=True)
shutil.copytree(ui/'lib',base/'ui/lib')
shutil.copyfile(ui/'pubspec.yaml',base/'ui/pubspec.yaml')
shutil.copyfile(runtime/'pubspec.yaml',target/'pubspec.yaml')
for file in ('main.dart','fixtures.dart'):shutil.copyfile(runtime/file,target/'lib'/file)
assets=target/'samples';assets.mkdir()
for file in (design/'assets').glob('*.jpg'):shutil.copyfile(file,assets/file.name)
(target/'fonts').mkdir()
shutil.copyfile(design/'assets/NotoSansSC.ttf',target/'fonts/NotoSansSC.ttf')
for file in marks.glob('mark_*.webp'):shutil.copyfile(file,assets/file.name)
shutil.copyfile(runtime/'releases.json',assets/'releases.json')
for name in ('boards.json','options_catalog.json'):shutil.copyfile(ui/'test'/name,assets/name)
print('Prepared preview_host. Use the desktop STUDIO_OUTPUT directory or the separate Android emulator workflow.')
