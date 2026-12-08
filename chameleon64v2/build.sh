#!/bin/bash
# Build the cartridge-bus C64 core for Turbo Chameleon 64 V2 (Quartus 18.1 Lite).
cd /root/chameleon/c64cart/chameleon64v2
Q=/root/intelFPGA_lite/18.1/quartus/bin
start=$(date +%s)
$Q/quartus_sh --flow compile c64_chameleon64v2 > compile.log 2>&1
rc=$?
echo "rc=$rc time=$(( $(date +%s) - start ))s"
grep -E '^Error' compile.log | head -20
r=output_files
grep -E 'Total logic elements|Total memory bits|Total PLLs|Total pins' $r/c64_chameleon64v2.fit.summary 2>/dev/null
grep -E 'Slack' $r/c64_chameleon64v2.sta.summary 2>/dev/null | sort -t: -k2 -n | head -3
ls -l $r/*.rbf 2>/dev/null
