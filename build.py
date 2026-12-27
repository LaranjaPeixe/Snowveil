import base64, hashlib, json, re, zipfile
from pathlib import Path

root = Path('module')
web = root / 'webroot'
dest = Path('dist')
version = re.search(r'^version=(.+)$', (root/'module.prop').read_text(), re.M)[1]
name = 'Snowveil-' + version
timer = Path('.work/snowveil-timer')

def archive(path, files):
    with zipfile.ZipFile(path, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for entry, data in sorted(files.items()):
            info = zipfile.ZipInfo(str(entry), (2026, 1, 1, 0, 0, 0))
            mode = 0o755 if str(entry).endswith(('.sh','snowveil-timer')) else 0o644
            info.external_attr = (0o100000 | mode) << 16
            z.writestr(info, data, zipfile.ZIP_DEFLATED, compresslevel=9)
    with zipfile.ZipFile(path) as z:
        assert z.testzip() is None
    print(path, path.stat().st_size, hashlib.sha256(path.read_bytes()).hexdigest())

files = {p.relative_to(root):p.read_bytes() for p in root.rglob('*') if p.is_file()}
files[Path('snowveil-timer')] = timer.read_bytes()
files[Path("source/timer.c")] = Path("native/timer.c").read_bytes()
files[Path("source/build-timer.sh")] = Path("native/build-timer.sh").read_bytes()
archive(dest/(name+'-arm64.zip'),files)

rules={}
for key, suffix in {'ads':'-Only.Ads','privacy':'-No.Unwelcome','push':'-No.Privacy','full':''}.items():
    text=(root / 'rules' / ('AWAvenue-Ads-Rule-hosts'+suffix+'.txt')).read_text()
    domains=re.findall(r'^0\.0\.0\.0 ([\w.-]+)$',text,re.M)
    assert domains == re.findall(r'^:: ([\w.-]+)$',text,re.M)
    assert len(domains)*2 == int(re.search(r'!Total lines: (\d+)',text)[1])
    rules[key]=dict(domains=domains,version=re.search(r'!Version: ([\w.-]+)',text)[1],
                    date=re.search(r'!Update time: ([0-9-]+)',text)[1])
css=(web/'style.css').read_text().replace('winter.svg','data:image/svg+xml;base64,' + base64.b64encode((web/'winter.svg').read_bytes()).decode())
page=(web/'index.html').read_text().replace('<link rel="stylesheet" href="style.css">','<style>'+css+'</style>')
page=page.replace('<script src="snow.js"></script>', '<script>'+(web/'snow.js').read_text()+'</script>')
script='const demoRules='+json.dumps(rules,separators=(',',':'))+';\n'+Path('tests/preview.js').read_text()+'\n'+(web/'app.js').read_text()
page=page.replace('<script src="app.js"></script>', '<script>'+script+'</script>')
(dest/'Snowveil-preview.html').write_text(page)
sources = {}
for p in [Path(f) for f in ('.gitignore', 'LICENSE', 'README.md', 'build.sh', 'build.py')] + [
    f for d in ('docs','module','native','tests') for f in Path(d).rglob('*')
]:
    if p.is_file() and '__pycache__' not in p.parts:
        sources[Path('Snowveil')/p]=p.read_bytes()
archive(dest/(name+'-source.zip'),sources)
