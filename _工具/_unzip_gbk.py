import zipfile, os, sys

src = sys.argv[1]
out = sys.argv[2]
os.makedirs(out, exist_ok=True)
z = zipfile.ZipFile(src)
n = 0
for info in z.infolist():
    raw = info.filename
    try:
        name = raw.encode('cp437').decode('gbk')
    except Exception:
        name = raw
    if info.is_dir():
        continue
    rel = name.replace(chr(92), '/')
    dst = os.path.join(out, rel)
    os.makedirs(os.path.dirname(dst) or out, exist_ok=True)
    with z.open(info) as f, open(dst, 'wb') as g:
        g.write(f.read())
    n += 1
print("解出", n, "个文件")
for root, dirs, files in os.walk(out):
    for f in sorted(files):
        p = os.path.join(root, f)
        print(os.path.relpath(p, out), os.path.getsize(p))
