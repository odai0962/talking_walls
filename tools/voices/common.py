"""Shared by the voice tools. TW_VOICES is a folder outside the project with `models/` in it and room for takes (`work/`)."""
import json, os, re, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(os.path.dirname(HERE))
HOME = os.environ.get('TW_VOICES', os.path.join(APP, 'build', 'voices'))
MODELS, WORK = os.path.join(HOME, 'models'), os.path.join(HOME, 'work')
SAMPLES, SAID = os.path.join(HERE, 'samples'), os.path.join(APP, 'assets', 'voice', 'said')
PRIVATE = os.path.join(APP, 'assets', 'voice', 'real')
VOICES = ['husam', 'bedu', 'lady', 'taybeh', 'basata', 'ata', 'qanaa']
REAL = {'husam'}  # a real person who agreed: sample and sentences stay off GitHub
sys.stdout.reconfigure(encoding='utf-8')

# How the model should read a word. It already says qaf as a hamza (Amman), except in "قصة".
# The Bedouin voice says it as g: spelled with the Persian gaf.
NAMES = {'Snarf': 'سنارف', 'Colectivo Tlatoa': 'كوليكتيفو تلاتوا'}
AMMAN = {'قصة': 'أصّة', 'قصتي': 'أصتي', 'قويت': 'گويت', 'المدرقة': 'المدرگة', 'خلقة': 'خلگة', **NAMES}  # a greeting and two dresses keep their g
BEDOUIN = {'بيت الشعر من شعر الماعز': 'بيت الشَعَر من شَعَر الماعز', 'القهوة': 'الگَهوَة', 'والقهوة': 'والگَهوَة', 'قهوة': 'گَهوَة', 'وش': 'وِش', 'هسّع': 'هَسَّع'}
KEEP_QAF = {'التطبيق', 'والتطبيق'}
WORD = '[\u0621-\u0652]'


def spell(text, voice, soft=False):
    """[soft]: the qaf written as the hamza it is in Amman, for a sentence where the model still said q."""
    for a, b in (BEDOUIN if voice == 'bedu' else AMMAN).items():
        text = re.sub(f'(?<!{WORD}){a}(?!{WORD})', b, text)
    if soft and voice != 'bedu':
        text = re.sub(WORD + '+', lambda m: m[0] if re.search('تطبيق|رقام|قناعة', m[0]) else re.sub('ق', 'أ', m[0]), text)
    if voice == 'bedu':
        text = re.sub(WORD + '+', lambda m: m[0] if m[0] in KEEP_QAF else m[0].replace('ق', 'گ'), text)
        text = re.sub('ض(?=يف|يوف)', 'ظ', text)  # Bedouins say it so, and "يا ضيفنا" is in nearly every sentence
    return text


def sample(voice):
    """Where the few seconds that give the voice are. Of a real person: outside the project."""
    return os.path.join(HOME, 'private') if voice in REAL else SAMPLES


def said():
    """{file name: {voice, text, wall}} for every sentence, from `flutter test tools/voices/list.dart`."""
    with open(os.path.join(APP, 'build', 'said.json'), encoding='utf-8') as f:
        return json.load(f)


def recorded(key, voice):
    """The app's file for a sentence."""
    return os.path.join(PRIVATE if voice in REAL else SAID, key + '.wav')


def load(path):
    if not os.path.exists(path):
        return {}
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def save(path, data):
    with open(path + '.part', 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False)
    for wait in (.1, .5, 2, None):
        try:
            return os.replace(path + '.part', path)
        except PermissionError:  # Windows: somebody is reading it right now
            if wait is None:
                raise
            time.sleep(wait)


def cool(top=90, rest=75):
    """Full speed, unless the graphics card gets as hot as it may ever be: then it waits until it has cooled down."""
    def now():
        try:
            return int(subprocess.run(['nvidia-smi', '--query-gpu=temperature.gpu', '--format=csv,noheader'], capture_output=True, text=True, timeout=10).stdout.split()[0])
        except (OSError, ValueError, IndexError, subprocess.SubprocessError):
            return 0
    hot = now()
    if hot >= top:
        print('resting at', hot, 'degrees', flush=True)
        while now() > rest:
            time.sleep(5)


def takes(folder):
    """Finished takes, oldest first."""
    names = [n for n in os.listdir(folder) if n.endswith('.wav') and '.part.' not in n]
    return sorted((n[:-4] for n in names), key=lambda n: os.path.getmtime(os.path.join(folder, n + '.wav')))
