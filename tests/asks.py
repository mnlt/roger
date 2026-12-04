#!/usr/bin/env python3
"""What people say, against what Claude answers (tests/asks.json), in the test build of Roger, in a home of its own.
Each case on a fresh copy of the take. tests/asks.py [text to pick cases by]"""
import json, os, re, shutil, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); root = os.path.dirname(here)
spec = json.load(open(os.path.join(here, 'asks.json')))
pick = sys.argv[1] if len(sys.argv) > 1 else ''
def fits(want, got):
    if want == '*': return got not in (None, '', [], {})
    if isinstance(want, str) and want.startswith('re:'): return isinstance(got, str) and re.fullmatch(want[3:], got, re.I) is not None
    # Either of these ways (both come out the same in the video)
    if isinstance(want, dict) and 'anyof' in want: return any(fits(w, got) for w in want['anyof'])
    if isinstance(want, dict): return isinstance(got, dict) and all(fits(v, got.get(k)) for k, v in want.items())
    return want == got
bad = 0; n = 0
for case in spec['cases']:
    if pick and pick not in case['say']: continue
    n += 1
    take = case.get('take', spec['take'])   # a case on another take: one that has what it's about (a list…)
    home = tempfile.mkdtemp(prefix='roger-asks-'); os.makedirs(home + '/takes')
    if take: shutil.copytree(os.path.join(root, 'tests/takes', take), os.path.join(home, 'takes', take))   # none: before recording
    k = json.load(open(os.path.join(here, 'home.json'))); k.update(case.get('home', {})); k['take'] = take; json.dump(k, open(home + '/roger.json', 'w'))
    out = subprocess.run([os.path.join(here, 'drive.sh'), home, 'ROGER_X=1'], input=f"wait 1\nsay {case['say']}\nwait 1\n", capture_output=True, text=True).stdout
    line = next((l for l in out.splitlines() if l.startswith('say ')), '')
    log = open(home + '/log.txt').read() if os.path.exists(home + '/log.txt') else ''
    said = [json.loads(m) for m in re.findall(r'fixer said: (\{.*\})', log)]
    # Every answer counts: one asked again (it looked off) can reuse what the first one found
    ops = [o for a in said for o in a.get('ops', [])]
    why = ''
    if case.get('no'):
        if ops: why = f'should say it can\'t, did {json.dumps(ops, ensure_ascii=False)[:200]}'
    for want in case.get('expect', []):
        if not any(fits(want, o) for o in ops): why = f'missing {json.dumps(want, ensure_ascii=False)} in {json.dumps(ops, ensure_ascii=False)[:300]}'; break
    # At most so many of an op ("one search for an image used many times")
    for most in case.get('most', []):
        got = sum(1 for o in ops if o.get('op') == most['op'])
        if got > most['n']: why = f'{got} × {most["op"]}, at most {most["n"]}: {json.dumps(ops, ensure_ascii=False)[:300]}'
    if 'line' in case and not re.search(case['line'], line): why = f'line was: {line[:160]}'
    if why: why += '\n     line: ' + line[:200] + '\n     said: ' + ' / '.join(m[:400] for m in re.findall(r'fixer said: (.*)', log))
    print(('ok   ' if not why else 'FAIL ') + case['say'] + ('' if not why else '\n     ' + why), flush=True)
    bad += bool(why)
    shutil.rmtree(home, ignore_errors=True)
print(f"asks: {n - bad}/{n}" + (" ok" if not bad else " FAILED")); sys.exit(1 if bad else 0)
