# Обходить екрани налаштувань SandFly так, як їх показує пошук у налаштуваннях, і віддає всі пункти.
import sys; sys.stdout.reconfigure(encoding='utf-8'); sys.stderr.reconfigure(encoding='utf-8')
import re,collections,json
import xml.etree.ElementTree as ET
import os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from model import *
cls={}
for c,f in code.items():
    s=open(f,encoding='utf-8').read()
    if 'R.xml.' not in s: continue
    for m in re.finditer(r'class\s+(\w+)[^{;]*?\(\s*R\.xml\.(\w+)',s): cls.setdefault(m.group(1),m.group(2))
    m=re.search(r'(?:super|this)\s*\(\s*R\.xml\.(\w+)',s)
    if m: cls.setdefault(c,m.group(1))
cls['CommandMenuFragment']='context_menu_preferences'
SEC=['api_key','password','passwd','passphrase','token','secret','licen']
def walk():
    out=[]; seen={'SandFlyPreferenceFragment'}; q=[('SandFlyPreferenceFragment','preferences',[])]; nox=[]
    while q:
        name,x,path=q.pop(0)
        if x not in xmls: nox.append((name,x)); continue
        root=ET.parse(xmls[x]).getroot()
        def add(g,path):
            for e in g:
                tag=e.tag.split('.')[-1]
                if tag in('intent','extra','Extra') or not isinstance(e.tag,str): continue
                a=lambda n: e.get(A+n) if e.get(A+n) is not None else e.get(P+n)
                title=get(a('title'),'uk'); title=title if title and not re.search(r'%(\d+\$)?[sd]',title) else None
                if tag.endswith('PreferenceCategory'):
                    add(e,path if not title else path+[title]); continue
                if title:
                    out.append(dict(tag=tag,screen=name,xml=x,path=path,title=title,key=get(a('key')),default_raw=a('defaultValue'),default=get(a('defaultValue')),
                      persistent=a('persistent'),selectable=a('selectable'),entries=get(a('entries'),'uk'),values=get(a('entryValues')),fragment=a('fragment'),dep=get(a('dependency')),visible=a('isPreferenceVisible'),summary=get(a('summary'),'uk'),
                      min=get(a('min') or a('minValue')),max=get(a('max')),inc=get(a('seekBarIncrement'))))
                    if len(e) and tag!='intent': add(e,path+[title])
                fr=a('fragment')
                if fr and title:
                    c=fr.split('.')[-1]
                    if c in seen: continue
                    seen.add(c)
                    y=cls.get(c)
                    if y: q.append((c,y,q_path(path0,title)))
                    else: nox.append((c,None))
        path0=path
        def q_path(p,t): return p+[t]
        add(root,path)
    return out,nox
def script_default(key):
    for t in('bool','integer','string'):
        if (t,key+'_default') in res: return t,get('@%s/%s_default'%(t,key))
    return None
if __name__=='__main__':
    items,nox=walk()
    print('екранів',len(set(i['screen'] for i in items)),'пунктів',len(items)); print('екрани, зроблені кодом (скрипт їх не бачить):',[n for n,_ in nox])
    c=collections.Counter(i['tag'] for i in items); print(c.most_common())
