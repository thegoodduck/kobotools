#!/usr/bin/env python3
# icount.py: count the ARM instructions a static ARM binary executes under qemu-arm-static, per function,
# with a rough Cortex-A53 cycle estimate. qemu's own run time is a poor guide for NEON code (it emulates
# NEON with slow helpers), so ktv_conv's speed is compared by instruction counts too.
#   python3 icount.py BINARY 'FUNC_REGEX' -- ARGS...
# Sums only the functions whose names match FUNC_REGEX (Python re.search), e.g. 'sws|ff_|yuv2|old_conv'.
# Cost guess per instruction (A53, AArch32): NEON on q registers 2, other NEON 1, vld/vst of 3-4
# registers 3, scalar loads/stores and multiplies 1, other scalar 0.6 (the A53 dual-issues some pairs).
import bisect, collections, os, re, subprocess, sys

binary, pat = sys.argv[1], re.compile(sys.argv[2])
args = sys.argv[sys.argv.index('--') + 1:]
syms = []
for line in subprocess.run(['arm-linux-gnueabihf-nm', '-n', '-S', binary], capture_output=True, text=True).stdout.splitlines():
    p = line.split()
    if len(p) == 4 and p[2] in 'tTwW':
        syms.append((int(p[0], 16), int(p[1], 16), p[3]))
starts = [s[0] for s in syms]
insn = {}
for line in subprocess.run(['arm-linux-gnueabihf-objdump', '-d', '--no-show-raw-insn', binary], capture_output=True, text=True).stdout.splitlines():
    m = re.match(r'\s*([0-9a-f]+):\s+(\S+)\s*(.*)', line)
    if m: insn[int(m.group(1), 16)] = (m.group(2), m.group(3))

def cost(mn, ops):
    if mn.startswith('v'):
        regs = re.findall(r'\b[qd]\d+', ops)
        if re.match(r'v(ld|st)[34]', mn): return 3, 1
        if any(r[0] == 'q' for r in regs): return 2, 1
        return 1, 1
    if re.match(r'(ldr|str|ldm|stm|push|pop|mul|mla|smul|umul|smla)', mn): return 1, 0
    return 0.6, 0

r, w = os.pipe()
q = subprocess.Popen(['qemu-arm-static', '-one-insn-per-tb', '-d', 'exec,nochain', '-D', '/dev/fd/%d' % w, binary] + args,
                     stdout=subprocess.DEVNULL, pass_fds=(w,))
os.close(w)
pcs = collections.Counter()
with os.fdopen(r, 'rb', buffering=1 << 20) as f:
    for line in f:
        i = line.find(b'/')
        if i > 0: pcs[line[i + 1:line.find(b'/', i + 1)]] += 1
q.wait()
per = collections.defaultdict(lambda: [0, 0, 0.0])
for k, n in pcs.items():
    pc = int(k, 16)
    j = bisect.bisect_right(starts, pc) - 1
    name = syms[j][2] if j >= 0 and pc < syms[j][0] + max(syms[j][1], 1) else '?'
    if not pat.search(name): continue
    mn, ops = insn.get(pc, ('?', ''))
    c, neon = cost(mn, ops)
    e = per[name]
    e[0] += n; e[1] += n * neon; e[2] += n * c
tot = [sum(e[i] for e in per.values()) for i in range(3)]
for name, e in sorted(per.items(), key=lambda x: -x[1][2])[:12]:
    print('  %-28s %10d insns (%d NEON)  ~%.0f cycles' % (name, e[0], e[1], e[2]))
print('total %d instructions (%d NEON), ~%.2f M A53 cycles (~%.1f ms at 1.8 GHz)' % (tot[0], tot[1], tot[2] / 1e6, tot[2] / 1.8e6))
