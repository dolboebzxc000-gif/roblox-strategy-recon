#!/usr/bin/env python
"""Служебные обёртки вокруг mcp.py: безопасный парсинг GAME-DATA, поиск вызовов ремоутов."""
import json, sys
sys.path.insert(0, '.')
from mcp import Mcp, text_of

m = Mcp()


def raw(tool, args=None):
    t = text_of(m.call(tool, args or {}))
    # отрезать шапку-предупреждение до первой строки, начинающейся с '{' или '['
    i = min([x for x in (t.find('{'), t.find('[')) if x >= 0] or [0])
    t = t[i:]
    j = max(t.rfind('}'), t.rfind(']'))
    if j >= 0:
        t = t[:j+1]
    try:
        return json.loads(t)
    except Exception:
        return {'_text': t[:5000]}


def grep(query, maxres=300, ctx=0, per=80, offset=0):
    r = raw('script-grep', {'query': query, 'literal': True, 'maxResults': maxres,
                            'maxMatchesPerScript': per, 'contextLines': ctx, 'offset': offset})
    return r


if __name__ == '__main__':
    q = sys.argv[1]
    r = grep(q)
    ms = r.get('matches', [])
    print('query=%r total=%s page=%d next=%s' % (q, r.get('total'), len(ms), r.get('nextOffset')))
    by = {}
    for mt in ms:
        by.setdefault(mt.get('path'), []).append(mt)
    for p, ls in by.items():
        print('\n## %s  (%d, doc %s)' % (p, len(ls), ls[0].get('docId')))
        for mt in ls:
            for c in mt.get('context', []):
                if c.get('match'):
                    print('  %5s: %s' % (mt.get('line'), c.get('text', '').strip()[:170]))
