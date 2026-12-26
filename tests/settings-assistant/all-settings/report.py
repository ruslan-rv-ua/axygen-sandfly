# Порівнює відповіді скрипту (said_never.tsv, said_opened.tsv) з тим, що показує екран SandFly.
# python report.py        підсумок
# python report.py list   ще й кожен пункт, значення якого скрипт не назвав
import sys,json,collections,os; sys.stdout.reconfigure(encoding='utf-8')
os.chdir(os.path.dirname(os.path.abspath(__file__)))
DATA=json.load(open('phone.json',encoding='utf-8')); P=DATA['entries']
LIST='list' in sys.argv[1:]
STATES=(('never','екранів ще не відкривали'),('opened','кожен екран відкривали хоч раз'))
KINDS=(('gesture','жести'),('command','команди на клавішах гучності'),('switch','перемикачі'),('list','списки'),('multi','списки, де вибирають кілька'),
  ('slider','повзунки'),('text','текстові поля'),('radio','вибір одного з кількох'),('button','кнопки'),('link','посилання на екрани'))
ORDINARY=('switch','list','multi','slider','text','radio','command')
# Чесні відповіді «не знаю»: значення не названо, але сказано чому.
UNKNOWN='не змінювали, типове визначає сама SandFly'
UNSEEN='помічник цього не бачить, подивитися можна '
SECRET='ключ доступу або пароль, помічник його не читає'
BUTTON='це кнопка. Якщо за нею щось вибирають, помічник цього не бачить'
HONEST=(UNKNOWN,UNSEEN,SECRET,BUTTON)
SLIDERS={'pref_speech_volume_seekbar_key_int':'100%','pref_speech_rate_seekbar_key_int':'100%','pref_speech_pitch_seekbar_key_int':'100%',
  'pref_soundback_volume_seekbar_int':'50%','pref_vibration_strength':'100%'}
TIMES=('pref_notification_quiet_start','pref_notification_quiet_end','pref_notification_summary_time','pref_notification_clock_quiet_start','pref_notification_clock_quiet_end')
SECRETS=('pref_gemini_api_key','pref_nvda_remote_channel_key_entry')
ONE_OF={'TypingMethodPrefFragment':1,'FocusDelayPrefFragment':150,'TypingFocusDelayPrefFragment':300,'FocusIndicatorPrefFragment':None,'TextFormattingAnnouncementModeFragment':'SPEECH_SOUND'}
SCREENS={e['screen'] for e in P}
def string(ref): return DATA['resources']['string'][ref.split('/')[1]]
CHOSEN={}
for name,rows in DATA['options'].items():
    screen=name.split('.')[-1].split('$')[0]
    for row in rows:
        value=next(v for k,v in row.items() if k!='getTitleId')
        if isinstance(value,str) and value.startswith('@string/'): value=string(value)
        if ONE_OF[screen] in (None,value): CHOSEN.setdefault(screen,string(row['getTitleId']))
def where(e): return 'на екрані «'+'», «'.join(e['path'])+'»' if e['path'] else 'на головному екрані налаштувань'
def right(e):
    # Що має сказати скрипт, коли людина нічого не міняла.
    k,key,d=e['kind'],e['key'],e['default']; names=dict(map(tuple,e.get('choices') or []))
    if k=='radio': return 'вибрано' if e['title']==CHOSEN[e['screen']] else 'не вибрано'
    if key in SECRETS: return SECRET
    if k=='gesture':
        c=DATA['gestures'][key]; return 'не призначено' if c=='UNASSIGNED' else 'Команда '+c
    if k=='link':
        s=e['opens'].split('.')[-1]
        if s in ONE_OF: return f'це екран, на ньому вибрано «{CHOSEN[s]}»'
        text='це екран' if s in SCREENS else 'це екран, його вмісту в переліку немає'
        return text+'. Зараз жоден профіль не діє' if s in('GestureProfilesFragment','VoiceProfilesFragment') else text
    if key in TIMES: return UNKNOWN
    if k=='button': return BUTTON
    if key in SLIDERS: return SLIDERS[key]+', типово'
    if not e['persistent']: return UNSEEN+where(e)
    if d is None and key in DATA['defaults']: d=DATA['defaults'][key][1]
    if d is None: return UNKNOWN
    if k=='command': return 'не призначено, типово' if d=='UNASSIGNED' else 'Команда '+d+', типово'
    if k=='switch': return ('увімкнено' if d else 'вимкнено')+', типово'
    if k=='multi': return '; '.join(sorted(names.get(x,x) for x in d))+', типово'
    if d in names: return ' '.join(names[d].split())+', типово'
    if k=='list': return ('нічого окремого не вибрано' if d=='' else d+' (так записано в SandFly)')+', типово'
    return ('порожньо' if d=='' else d)+', типово'
for state,name in STATES:
    print('=====',name); table=collections.defaultdict(collections.Counter); total=collections.Counter(); honest=[]
    for line in open(f'said_{state}.tsv',encoding='utf-8'):
        i,kind,key,title,text=line.rstrip('\r\n').split('\t'); e=P[int(i)-1]
        same=text==right(e) or kind=='multi' and sorted(text.split('; '))==sorted(right(e).split('; '))
        result='неправильно' if not same else 'чесно каже, що не знає' if text.startswith(HONEST) else 'правильно'
        table[kind][result]+=1
        if kind in ORDINARY: total[result]+=1
        if not same: print('  НЕПРАВИЛЬНО:',' > '.join(e['path']+[e['title']]),'|',kind,key,'| каже:',text[:120],'| треба:',str(right(e))[:120])
        elif result.startswith('чесно'): honest.append((e,kind,key,text))
    for k,n in KINDS: print(f'  {n}:',', '.join(f'{c} — {g}' for g,c in table[k].most_common()))
    print(f'  Звичайних налаштувань {sum(total.values())}:',', '.join(f'{g} {c}' for g,c in total.most_common()))
    if LIST and state=='never':
        for e,kind,key,text in honest: print('   ',' > '.join(e['path']+[e['title']]),'|',kind,'|',key,'| каже:',text[:90])
