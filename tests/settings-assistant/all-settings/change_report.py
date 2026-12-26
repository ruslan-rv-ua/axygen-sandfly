# Порівнює записане скриптом (changed_*.tsv) з тим, що й у якому вигляді має лежати в SandFly.
import sys,json,collections,os,re; sys.stdout.reconfigure(encoding='utf-8')
os.chdir(os.path.dirname(os.path.abspath(__file__)))
D=json.load(open('phone.json',encoding='utf-8')); P=D['entries']
SLIDERS={'pref_speech_volume_seekbar_key_int':('pref_speech_volume','string','42'),'pref_speech_rate_seekbar_key_int':('pref_rate_volume','string','0.42'),
  'pref_speech_pitch_seekbar_key_int':('pref_pitch_volume','string','0.42'),'pref_soundback_volume_seekbar_int':('pref_soundback_volume','string','42'),
  'pref_vibration_strength':('pref_vibration_strength','integer','42')}
RADIO={'TypingMethodPrefFragment':('pref_typing_confirmation','string'),'TypingFocusDelayPrefFragment':('pref_typing_focus_time_out_key','string'),
  'TextFormattingAnnouncementModeFragment':('pref_text_formatting_announcement_mode_key','string'),'FocusIndicatorPrefFragment':('pref_border_color_key','integer')}
TYPE={'switch':'boolean','list':'string','text':'string','command':'string','multi':'set','gesture':'string'}
RES={'bool':'boolean','integer':'integer','string':'string'}
UNCHECKED='Це значення скрипт перевірити не може.'
for name in sys.argv[1:] or ('never','opened','gestures'):
    print('=====',name); table=collections.defaultdict(collections.Counter); reasons=collections.defaultdict(list); unchecked=[]
    for line in open(f'changed_{name}.tsv',encoding='utf-8'):
        if not re.match(r'\d+\t',line): print('  НЕПРАВИЛЬНО:',line.strip()[:300]); continue
        n,kind,key,words,now,shown,answer,records=line.rstrip('\r\n').split('\t'); e=P[int(n)-1]; wrong=[]
        if not shown:
            m=re.search(r'бо (.*?)\. Людина може|: ((?:це пункт меню|його названо|значення|value|скрипт не знає|SandFly не приймає).*)$',answer)
            why=(m.group(1) or m.group(2)) if m else answer
            table[kind]['відмова']+=1; reasons[why].append(' > '.join(e['path']+[e['title']])); continue
        if answer!='Людина погодилася, усе змінено.': wrong.append('ШІ почув: '+answer)
        got=[r.split('=',2) for r in records.split(' & ')]
        if key in SLIDERS: want=SLIDERS[key]
        elif kind=='radio': want=RADIO[e['screen']]
        elif kind in ('switch','list','text','command','multi','gesture'): want=(key,TYPE[kind])
        else: want=(key,'integer','425')
        main=[r for r in got if r[0]==want[0]]
        if not main or main[0][1]!=want[1] or len(want)>2 and main[0][2]!=want[2]: wrong.append(f'треба {want}, записано {records}')
        if len(got)>1 and key!='pref_tts_engine': wrong.append('зайві записи: '+records)
        # Вид типового значення в самій SandFly.
        for source,d in (('ресурс',D['defaults'].get(want[0]) and D['defaults'][want[0]][0]),):
            if d and RES[d]!=want[1]: wrong.append(f'{source} каже {d}, а записано {want[1]}')
        d=e['default']
        if main and kind!='radio' and key not in SLIDERS and d is not None:
            t='boolean' if isinstance(d,bool) else 'integer' if isinstance(d,int) else 'set' if isinstance(d,list) else 'string'
            if t!=main[0][1]: wrong.append(f'в описі екрана {t} {d!r}, а записано {main[0][1]}')
        # Записане значення має бути серед варіантів, а запит має показати його назву.
        if e.get('choices') and main:
            names=dict(map(tuple,e['choices']))
            for v in main[0][2].split('|'):
                if v not in names: wrong.append('немає такого варіанта: '+v)
                elif ' '.join(names[v].split()) not in shown: wrong.append('у запиті немає назви '+names[v])
        if UNCHECKED in shown: unchecked.append((kind,key,' > '.join(e['path']+[e['title']]),now,D['defaults'].get(key),d))
        table[kind]['НЕПРАВИЛЬНО' if wrong else 'змінено']+=1
        for w in wrong: print('  НЕПРАВИЛЬНО:',n,kind,key,w[:300])
    for k in table: print(f'  {k}:',', '.join(f'{c} — {g}' for g,c in table[k].most_common()))
    print('  Відмови:')
    for why,items in sorted(reasons.items(),key=lambda x:-len(x[1])): print(f'    {len(items)}: {why[:150]}  | наприклад: {items[0][:90]}')
    if 'list' in os.environ.get('SHOW',''):
        print('  Без перевірки:'); [print('   ',*x,sep=' | ') for x in unchecked]
