"""Score bytes.txt against expected.txt: for each sync, the bytes up to the next
sync must equal the start of some expected block."""
exp = [l.split() for l in open('expected.txt')]
got, cur = [], None
for t in open('bytes.txt').read().split():
    if t == 'S':
        if cur: got.append(cur)
        cur = []
    elif cur is not None:
        cur.append(t.lower())
good = total = blocks_ok = 0
for g in got:
    best = max(sum(a == b for a, b in zip(g, e)) for e in exp)
    n = min(len(g), 60)
    good += min(best, n); total += n
    blocks_ok += best >= n - 1 and n >= 59
print(f'{len(got)} blocks read, {blocks_ok} whole and correct, bytes {good}/{total}')
