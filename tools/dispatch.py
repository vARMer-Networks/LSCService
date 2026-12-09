#!/usr/bin/env python3
"""Tools for the Luau² interpreter's opcode dispatch chain (LuauSquared.luau, Runtime:_run).

  dispatch.py check    parse the if/elseif chain, verify every branch condition is made only of
                       `op == O.X` / `op >= O.X and op <= O.Y` terms and that the branches are
                       pairwise DISJOINT (so their order cannot change behaviour).
  dispatch.py reorder  reorder the branches by expected comparison cost using
                       bench/results/opcode-histogram.txt (share / comparisons-needed, descending),
                       rewriting the file in place after the same disjointness check.
"""
import re, sys, os
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'src/MainModule/_vLuau/LuauSquared.luau')
OPS = os.path.join(ROOT, 'src/MainModule/_vLuau/generated/Opcodes.luau')
HIST = os.path.join(ROOT, 'bench/results/opcode-histogram.txt')
END_MARK = '            local customHandler = if customHandlers then customHandlers[op] else nil'

def opcode_numbers():
    return {k: int(v) for k, v in re.findall(r'^O\.([A-Z0-9_]+) = (\d+)$', open(OPS).read(), re.M)}

def load_chain(lines):
    after_hooks = next(i for i, l in enumerate(lines) if l.strip() == 'local afterOpHook')
    start = next(i for i in range(after_hooks, len(lines)) if re.match(r'^        if \(?op ', lines[i]))
    end_marker = next(i for i in range(start, len(lines)) if lines[i].rstrip('\n') == END_MARK)
    final_else = end_marker - 1
    assert lines[final_else].rstrip('\n') == '        else', 'final else not where expected'
    starts = [i for i in range(start, final_else) if re.match(r'^        (if|elseif) ', lines[i])]
    blocks = []
    for n, s in enumerate(starts):
        e = starts[n + 1] if n + 1 < len(starts) else final_else
        blocks.append(lines[s:e])
    return start, final_else, blocks

def header_of(block):
    text = ''
    for line in block:
        text += line.strip() + ' '
        if ' then' in text:
            return text[:text.index(' then')]
    raise SystemExit('no then in block starting ' + block[0])

def analyse(blocks, nums):
    infos = []
    for b in blocks:
        h = header_of(b)
        body = re.sub(r'^(if|elseif)\s+', '', h)
        opset, terms = set(), 0
        for lo, hi in re.findall(r'op >= O\.([A-Z0-9_]+) and op <= O\.([A-Z0-9_]+)', body):
            opset |= set(range(nums[lo], nums[hi] + 1)); terms += 2
        body = re.sub(r'op >= O\.[A-Z0-9_]+ and op <= O\.[A-Z0-9_]+', '', body)
        for name in re.findall(r'op == O\.([A-Z0-9_]+)', body):
            opset.add(nums[name]); terms += 1
        body = re.sub(r'op == O\.[A-Z0-9_]+', '', body)
        leftover = re.sub(r'[\s()]|\bor\b', '', body)
        if leftover:
            raise SystemExit(f'unparsed condition text {leftover!r} in: {h}')
        infos.append({'header': h, 'ops': opset, 'terms': terms})
    return infos

def check(infos, nums):
    names = {v: k for k, v in nums.items()}
    seen = {}
    for i, inf in enumerate(infos):
        for op in inf['ops']:
            if op in seen:
                raise SystemExit(f'NOT DISJOINT: {names[op]} in branch {seen[op]} and {i}')
            seen[op] = i
    return seen

def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else 'check'
    nums = opcode_numbers()
    lines = open(SRC).read().splitlines(keepends=True)
    start, final_else, blocks = load_chain(lines)
    infos = analyse(blocks, nums)
    seen = check(infos, nums)
    print(f'{len(blocks)} branches, {len(seen)} distinct opcodes handled, pairwise disjoint: OK')
    if mode == 'check':
        return
    share = {}
    for line in open(HIST):
        p = line.strip().split('|')
        if p[0] == 'OPFREQ': share[int(p[2])] = float(p[3])
    def score(i):
        return sum(share.get(op, 0.0) for op in infos[i]['ops']) / infos[i]['terms']
    order = sorted(range(len(blocks)), key=lambda i: (-score(i), i))
    new_blocks = []
    for rank, i in enumerate(order):
        b = list(blocks[i])
        b[0] = re.sub(r'^        (if|elseif) ', '        if ' if rank == 0 else '        elseif ', b[0])
        new_blocks.append(b)
        print(f'{rank:2d} score={score(i):6.3f}  {infos[i]["header"][:90]}')
    out = lines[:start] + [l for b in new_blocks for l in b] + lines[final_else:]
    open(SRC, 'w').write(''.join(out))
    print('rewrote', SRC)

main()
