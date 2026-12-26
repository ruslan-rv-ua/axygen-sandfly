import sys; sys.stdout.reconfigure(encoding="utf-8")
# Читає ресурси й код SandFly: написи, типові значення, описи екранів.
# Папку з кодом SandFly дає get_sandfly.sh, а сюди її передають у змінній SANDFLY.
import re,os,glob,json,sys,collections
import xml.etree.ElementTree as ET
ROOT=os.environ.get('SANDFLY','').replace('\\','/').rstrip('/')
if not os.path.isdir(ROOT+'/screenreader'): sys.exit('Немає коду SandFly. Спершу get_sandfly.sh <папка>, потім SANDFLY=<папка>')
A='{http://schemas.android.com/apk/res/android}'
P='{http://schemas.android.com/apk/res-auto}'
MODS=['screenreader/src/phone','screenreader/src/main']+sorted(set(
  d[len(ROOT)+1:].replace('\\','/') for d in glob.glob(ROOT+'/braille/*/src/*')+glob.glob(ROOT+'/braille/*/*/src/*') if os.path.isdir(d) and not d.replace('\\','/').endswith(('/test','/wear'))))+['utils/src/main']
res={}      # (type,name)->text (values)
uk={}
variants=collections.defaultdict(dict)
def load(folder,into):
    for f in sorted(glob.glob(folder+'/*.xml')):
        try: r=ET.parse(f).getroot()
        except ET.ParseError as e: print('ПОМИЛКА XML',f,e,file=sys.stderr); continue
        for e in r:
            n=e.get('name'); t=e.tag
            if t=='item': t=e.get('type')
            if t in('string','bool','integer','fraction','dimen'): into.setdefault((t,n),''.join(e.itertext()).strip().strip('"').replace("\\'","'").replace('\\n','\n'))
            elif t in('string-array','integer-array','array'): into.setdefault(('array',n),[''.join(i.itertext()).strip().strip('"').replace("\\'","'") for i in e])
for m in MODS:
    load(f'{ROOT}/{m}/res/values',res); load(f'{ROOT}/{m}/res/values-uk',uk)
    for d in glob.glob(f'{ROOT}/{m}/res/values-*'):
        q=os.path.basename(d)[7:]
        if re.match(r'^(v\d+|sw\d+dp|night|television|watch|land|large|xlarge)',q): load(d,variants[q])
def get(v,lang=None,depth=0):
    if v is None or not isinstance(v,str) or not v.startswith('@') or depth>8: return v
    m=re.match(r'@(?:\*?[\w.]+:)?(\w+)/(.+)$',v)
    if not m: return v
    k=(m.group(1),m.group(2))
    r=None
    if lang=='uk': r=uk.get(k)
    if r is None: r=res.get(k)
    if r is None: return v
    return get(r,lang,depth+1) if isinstance(r,str) else [get(x,lang,depth+1) for x in r]
xmls={}
for m in MODS:
    for f in glob.glob(f'{ROOT}/{m}/res/xml/*.xml'): xmls.setdefault(os.path.basename(f)[:-4],f)
code={}
for f in glob.glob(ROOT+'/**/*.java',recursive=True)+glob.glob(ROOT+'/**/*.kt',recursive=True):
    code[os.path.basename(f).rsplit('.',1)[0]]=f
src=lambda c: open(code[c],encoding='utf-8').read() if c in code else ''
def xml_of(fragment):
    c=fragment.split('.')[-1].split('$')[-1]
    s=src(c)
    m=re.search(r'super\s*\(\s*R\.xml\.(\w+)',s) or re.search(r':\s*SandFlyBaseFragment\(\s*R\.xml\.(\w+)',s) or re.search(r'\(R\.xml\.(\w+)\)',s)
    return m.group(1) if m else None
if __name__=='__main__':
    print('модулів',len(MODS),MODS); print('рядків',len(res),'укр',len(uk),'xml',len(xmls),'коду',len(code)); print('варіанти',{k:len(v) for k,v in variants.items()})
    for q,v in variants.items():
        print(q,[k for k in v if k[0] in('bool','integer','string')][:12])
