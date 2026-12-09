#!/usr/bin/env python3
"""Aggregate bench/ab.sh output. For every *_min_ms metric take the minimum over rounds per
variant (A=baseline, B=new) and print B/A (below 1.0 means faster). Other numeric metrics
(heap, bytes) are reported as the minimum non-negative value per variant."""
import glob, os, re, sys
d = sys.argv[1]
agg = {'A': {}, 'B': {}}
for f in sorted(glob.glob(os.path.join(d, '*.txt'))):
    v = os.path.basename(f)[0]
    for line in open(f):
        p = line.strip().split('|')
        if len(p) != 5 or p[0] != 'RESULT': continue
        try: x = float(p[4])
        except ValueError: continue
        key = (p[1], p[2], p[3])
        if p[3] in ('median_ms', 'p90_ms') or x < 0: continue
        agg[v][key] = min(x, agg[v].get(key, x))
print(f"{'group|name|metric':58}{'A(base)':>12}{'B(new)':>12}{'B/A':>7}")
for key in agg['A']:
    if key not in agg['B']: continue
    a, b = agg['A'][key], agg['B'][key]
    if key[2] in ('min_ms',) or 'bytes' in key[2] or '_kb' in key[2] or key[2].endswith('_ms'):
        ratio = f"{b / a:7.2f}" if a > 0 else "    n/a"
        print(f"{'|'.join(key):58}{a:12.4g}{b:12.4g}{ratio}")
