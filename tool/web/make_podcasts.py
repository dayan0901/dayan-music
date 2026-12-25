# Writes web/data/podcasts.json: the podcasts of the browser version, which
# cannot search YouTube by itself. One line for each episode, separated by tabs:
# id, title, show, seconds in base 36, topic.
#
#   python3 tool/web/make_podcasts.py
import concurrent.futures as cf, json, os, re, time, urllib.error, urllib.parse, urllib.request

TOPICS = {
    'stories': ['storytelling podcast full episode', 'true life stories podcast', 'the moth story podcast'],
    'motivation': ['motivation self improvement podcast', 'mel robbins podcast full episode', 'habits discipline podcast'],
    'urduHindi': ['urdu podcast full episode', 'hindi podcast full episode', 'pakistani podcast interview', 'raj shamani podcast hindi'],
    'science': ['science explained podcast', 'startalk podcast full episode', 'space physics podcast'],
    'trueCrime': ['true crime podcast full episode', 'crime story podcast mystery'],
    'history': ['history podcast full episode', 'ancient history podcast', 'islamic history podcast'],
    'technology': ['technology ai podcast', 'lex fridman ai podcast', 'tech news podcast full episode'],
    'business': ['business startup podcast interview', 'diary of a ceo business full episode', 'money investing podcast'],
    'faith': ['islamic podcast full episode', 'islamic reminder podcast english', 'urdu islamic podcast'],
    'health': ['health mind podcast', 'huberman lab podcast full episode', 'mental health podcast full episode'],
    'comedy': ['funny comedy podcast full episode', 'comedians podcast full episode'],
    'sport': ['sports podcast full episode', 'cricket podcast full episode', 'football podcast full episode'],
    # Read aloud, for the page of books.
    'urduBooks': ['urdu audiobook full', 'hindi audiobook full kahani', 'urdu novel audio complete', 'hindi story audiobook'],
}
# The list is for everybody, so nothing for adults only and nothing against a faith.
UNWANTED = re.compile(
    r'\b(sex\w*|wife swap\w*|porn\w*|18\+|nude|onlyfans|affairs?|forced marriage|rape\w*|escort\w*|jack hibbs|'
    r'exposing|exposed|debunk\w*)\b', re.I)
CLIENT = {'context': {'client': {'clientName': 'WEB', 'clientVersion': '2.20241201.00.00', 'hl': 'en', 'gl': 'US'}}}


def search(words):
    request = urllib.request.Request(
        'https://www.youtube.com/youtubei/v1/search?prettyPrint=false',
        json.dumps({**CLIENT, 'query': words, 'params': 'EgQQARgC'}).encode(),  # videos over 20 minutes
        {'Content-Type': 'application/json'},
    )
    with urllib.request.urlopen(request, timeout=30) as answer:
        return json.load(answer)


def videos(node):
    if isinstance(node, dict):
        if 'videoRenderer' in node:
            yield node['videoRenderer']
        for value in node.values():
            yield from videos(value)
    elif isinstance(node, list):
        for value in node:
            yield from videos(value)


def text(node):
    return re.sub(r'\s+', ' ', ''.join(run['text'] for run in (node or {}).get('runs', []))).strip()


def seconds(node):
    total = 0
    for part in (node or {}).get('simpleText', '0').split(':'):
        total = total * 60 + int(part)
    return total


def can_embed(video):
    """Only videos that may be shown on other websites can be played."""
    link = urllib.parse.quote('https://www.youtube.com/watch?v=' + video)
    for attempt in range(3):
        try:
            with urllib.request.urlopen(f'https://www.youtube.com/oembed?format=json&url={link}', timeout=20):
                return True
        except urllib.error.HTTPError as error:
            if error.code in (400, 401, 403, 404):
                return False
        except OSError:
            pass
        time.sleep(1 + attempt)
    return False


def base36(number):
    digits, result = '0123456789abcdefghijklmnopqrstuvwxyz', ''
    while True:
        number, rest = divmod(number, 36)
        result = digits[rest] + result
        if not number:
            return result


episodes, shows = {}, {}
for topic, queries in TOPICS.items():
    found = [list(videos(search(words))) for words in queries]
    # The best of every search first.
    for row in range(max(map(len, found))):
        for results in found:
            if row >= len(results):
                continue
            video = results[row]
            show, length = re.sub(r' and \d+ more$', '', text(video.get('ownerText'))), seconds(video.get('lengthText'))
            if video['videoId'] in episodes or not 480 <= length <= 5 * 3600:
                continue
            if UNWANTED.search(text(video['title']) + ' ' + show):
                continue
            if shows.get((topic, show), 0) >= 5:
                continue
            shows[topic, show] = shows.get((topic, show), 0) + 1
            episodes[video['videoId']] = [video['videoId'], text(video['title']), show, base36(length), topic]

with cf.ThreadPoolExecutor(6) as pool:
    playable = dict(zip(episodes, pool.map(can_embed, episodes)))
lines = ['\t'.join(field.replace('\t', ' ') for field in episode) for id, episode in episodes.items() if playable[id]]
target = os.path.join(os.path.dirname(__file__), '../../web/data/podcasts.json')
with open(target, 'w', encoding='utf-8') as file:
    json.dump({'episodes': '\n'.join(lines)}, file, ensure_ascii=False)
print(len(episodes), 'found,', len(lines), 'can be played')
for topic in TOPICS:
    print(topic, sum(line.endswith('\t' + topic) for line in lines))
