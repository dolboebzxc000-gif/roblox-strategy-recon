#!/usr/bin/env python
"""Скачать исходник игрового скрипта кусками (startLine/maxLines) и склеить.
   python fetch_script.py <scriptPath> <out.luau> [chunk=300] [maxChunks=200]"""
import sys, json, time, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import probe

def grab(tool, args):
    t = probe.text_of(probe.m.call(tool, args))
    i = t.find('{'); j = t.rfind('}')
    if i < 0 or j < 0:
        return None
    try:
        return json.loads(t[i:j+1], strict=False)
    except Exception:
        return None

def fetch(path, chunk=300, max_chunks=200, verbose=False):
    out = []; start = 1; total = None; prev_end = None
    for k in range(max_chunks):
        r = None
        raw_txt = None
        for attempt in range(3):
            raw_txt = probe.text_of(probe.m.call('get-script-content', {'scriptPath': path, 'maxLines': chunk, 'startLine': start}))
            i = raw_txt.find('{')
            j = raw_txt.rfind('}')
            if i >= 0 and j > i:
                try:
                    r = json.loads(raw_txt[i:j+1], strict=False)
                    break
                except Exception as e:
                    r = None
            if verbose: print('  parse retry at', start, len(raw_txt))
            time.sleep(0.6)
        if not r:
            if verbose: print('stop at', start, (raw_txt or '')[:100])
            break
        print('DEBUG start',start,'ok',r.get('ok'),'tl',r.get('totalLines'),'srclen',len(r.get('source') or ''))
        src = r.get('source') or ''
        tl = r.get('totalLines') or 0
        total = max(total or 0, tl)
        out.append(src)
        end = start + chunk - 1
        if verbose: print('got lines', start, '-', min(end, tl), 'of', tl, 'bytes', len(src))
        if end >= tl:
            break
        start = end + 1
        prev_end = end
        time.sleep(0.15)
    return '\n'.join(out), total

if __name__ == '__main__':
    path = sys.argv[1]; out = sys.argv[2]
    chunk = int(sys.argv[3]) if len(sys.argv) > 3 else 300
    mc = int(sys.argv[4]) if len(sys.argv) > 4 else 200
    txt, total = fetch(path, chunk, mc, verbose=True)
    open(out, 'w', encoding='utf-8').write(txt)
    print(out, 'total', total, 'bytes', len(txt))
