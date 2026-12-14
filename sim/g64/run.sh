#!/bin/bash
# run.sh MODEL(old|new) LEN FREQ RAWF
cd /tmp/g64sim; d=run-$1-$2-$3-$4; rm -rf $d; mkdir $d; cd $d
python3 ../mktrack.py $2
ghdl -a --std=08 -fsynopsys ../gcr_$1.vhd ../tb_g64.vhd && ghdl -e --std=08 -fsynopsys tb_g64 || exit 1
ghdl -r --std=08 -fsynopsys tb_g64 -gFREQ=$3 -gRAWF=$4 --stop-time=25ms > /dev/null 2>&1
echo "$1 len=$2 drive_zone=$3 disk_zone=$4: $(python3 ../score.py)"
