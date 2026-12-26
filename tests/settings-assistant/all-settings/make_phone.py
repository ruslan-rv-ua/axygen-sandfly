# Робить «телефон» для перевірки: усі пункти налаштувань SandFly, типові значення і правильні відповіді.
import sys; sys.stdout.reconfigure(encoding='utf-8'); import os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from walk import *
items,_=walk()
def typed(i):
    d=i['default']; t=i['tag']
    if d is None: return None
    if re.search('Switch|CheckBox',t): return str(d).lower()=='true'
    if re.search('SeekBar|SpeechRate',t): return int(d)
    if isinstance(d,list): return d
    return str(d)
def kind(i):
    t=i['tag']
    if t=='GestureListPreference': return 'gesture' if i['xml']=='gesture_preferences' else 'command'
    if re.search('Switch|CheckBox',t): return 'switch'
    if 'MultiSelect' in t: return 'multi'
    if 'List' in t: return 'list'
    if re.search('SeekBar|SpeechRate',t): return 'slider'
    if 'EditText' in t: return 'text'
    if 'RadioButton' in t: return 'radio'
    return 'link' if i['fragment'] else 'button'
out=[]; res_defaults={}; gestures={}
for i in items:
    k=kind(i)
    e=dict(title=i['title'],key=i['key'],path=i['path'],screen=i['screen'],opens=i['fragment'],kind=k,xml=i['xml'],default=typed(i),persistent=i['persistent']!='false',summary=i['summary'] if i['summary'] and '%' not in i['summary'] else None)
    if isinstance(i['entries'],list) and isinstance(i['values'],list) and i['values'] and k in('list','multi'): e['choices']=[[v,(i['entries'][n] if n<len(i['entries']) else v)] for n,v in enumerate(i['values'])]
    if k=='gesture': gestures[i['key']]=i['default'] or 'UNASSIGNED'
    out.append(e)
    if i['key']:
        sd=script_default(i['key'])
        if sd: res_defaults[i['key']]=[sd[0],(sd[1]=='true') if sd[0]=='bool' else int(sd[1]) if sd[0]=='integer' else sd[1]]

# Справжні описи екранів для підставного getXml: теги, поля й ресурси, на які вони посилаються.
FIELDS=('key','defaultValue','persistent','fragment'); resources=collections.defaultdict(dict); screens=[]
def typed_resource(kind,value):
    if kind=='bool': return value=='true'
    if kind=='integer': return int(value,0)
    return value
def color(name):
    v=colors['color',name]
    while v.startswith('@color/'): v=colors['color',v[7:]]
    n=int(v[1:].rjust(8,'f') if len(v)==7 else v[1:],16)
    return n-(1<<32) if n>>31 else n
def refer(value,xml):
    m=re.match(r'@(?:\*?[\w.]+:)?(\w+)/(.+)$',value or '')
    if not m: return value
    kind,name=m.groups(); found=get(value)
    if found==value: print('НЕМАЄ РЕСУРСУ',xml,value); return None
    resources[kind][name]=typed_resource(kind,found)
    return f'@{kind}/{name}'
colors={}
for m in MODS+['material/src/main']:
    for f in sorted(glob.glob(f'{ROOT}/{m}/res/values/*.xml')):
        for e in ET.parse(f).getroot():
            if e.tag=='color': colors.setdefault(('color',e.get('name')),''.join(e.itertext()).strip())
for x in sorted(xmls):
    items=[]
    for e in ET.parse(xmls[x]).getroot().iter():
        if not isinstance(e.tag,str): continue
        fields={n:refer(e.get(A+n),x) for n in FIELDS if e.get(A+n) is not None}
        items.append([e.tag,{n:v for n,v in fields.items() if v is not None}])
    screens.append(dict(name=x,items=items))

# Вибір одного варіанта з кількох: перелік варіантів у коді SandFly.
options={}
for c,method in (('TypingMethodPrefFragment','getMethod'),('FocusDelayPrefFragment','getDelay'),('TypingFocusDelayPrefFragment','getDelay'),
                 ('FocusIndicatorPrefFragment','getColorId'),('TextFormattingAnnouncementModeFragment','getModeId')):
    s=src(c); m=re.search(r'public enum (\w+) \{(.*?);',re.sub(r'//.*','',s),re.S); rows=[]
    for title,value in re.findall(r'\w+\(\s*R\.string\.(\w+),\s*([\w.]+)\)',m.group(2)):
        resources['string'][title]=get('@string/'+title,'uk')
        if value.startswith('R.color.'): resources['color'][value[8:]]=color(value[8:]); value='@color/'+value[8:]
        elif value.startswith('R.string.'): resources['string'][value[9:]]=get('@string/'+value[9:]); value='@string/'+value[9:]
        elif value.isdigit(): value=int(value)
        else: value=int(re.search(r'\b'+value+r'\s*=\s*(\d+)',''.join(src(n) for n in ('TouchInteractionMonitor','TypingMethodPrefFragment','ProcessorAccessibilityHints','TypingMethod','FocusProcessorForTapAndTouchExploration'))).group(1))
        rows.append({'getTitleId':'@string/'+title,method:value})
    options[f'io.github.aaron_gh.sandfly.screenreader.preference.base.{c}${m.group(1)}']=rows
print('описів',len(screens),'варіантів',{k.split('$')[1]:len(v) for k,v in options.items()})
json.dump(dict(entries=out,defaults=res_defaults,gestures=gestures,screens=screens,resources=resources,options=options),open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'phone.json'),'w',encoding='utf-8',newline='\n'),ensure_ascii=False)
print(len(out),'пунктів',collections.Counter(e['kind'] for e in out).most_common(),'типових, які бачить скрипт:',len(res_defaults))
