"""track.hex: a G64 track (2 length bytes + GCR data) of L bytes: blocks of
5 x $FF sync + 60 GCR bytes from random data; expected.txt: each block's bytes."""
import random, sys
L = int(sys.argv[1]); random.seed(1)
LUT = [0x0A,0x1A,0x09,0x19,0x0E,0x1E,0x0D,0x1D,0x12,0x13,0x0B,0x1B,0x16,0x17,0x0F,0x15]
def gcr(data):
    bits = ''.join(format(LUT[b >> 4], '05b') + format(LUT[b & 15], '05b') for b in data)
    return [int(bits[i:i + 8], 2) for i in range(0, len(bits), 8)]
track, blocks = [], []
while len(track) < L:
    g = gcr([0x08] + [random.randrange(256) for _ in range(47)])
    track += [0xFF] * 5
    blocks.append(g); track += g
track = track[:L]
with open('track.hex', 'w') as f:
    for b in [L & 255, L >> 8] + track:
        f.write(f'{b:02x}\n')
with open('expected.txt', 'w') as f:
    for g in blocks:
        f.write(' '.join(f'{b:02x}' for b in g) + '\n')
