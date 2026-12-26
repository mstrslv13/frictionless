#!/bin/zsh
# Compares readings with Apple's own tools over the same seconds, with a known load running.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release --product verify > /dev/null
T=$(mktemp -d); SECS=${1:-12}
netsum() { netstat -ibn | awk '$1 ~ /^(en|pdp_ip)[0-9]+$/ && $3 ~ /^<Link/ {i+=$(NF-4); o+=$(NF-1)} END {printf "%.0f %.0f\n", i, o}'; }
disksum() { ioreg -rc IOBlockStorageDriver -l -w0 | awk '/Protocol Characteristics/ {virt = /Virtual Interface/} /"Statistics"/ {match($0,/"Bytes \(Read\)"=[0-9]+/); r=substr($0,RSTART+15,RLENGTH-15); match($0,/"Bytes \(Write\)"=[0-9]+/); w=substr($0,RSTART+16,RLENGTH-16); print r, w}'; }
# Three busy loops: about three cores' worth of user time. They end by themselves if this script is killed.
pids=(); for i in 1 2 3; do ( until=$((SECONDS + SECS + 30)); while ((SECONDS < until)); do :; done ) & pids+=($!); done
trap 'kill $pids 2>/dev/null || true; rm -rf $T' EXIT
trap 'exit 1' INT TERM HUP
sleep 1
read ni0 no0 < <(netsum)
top -l 2 -s $SECS -n 0 > $T/top & TOP=$!
.build/release/verify $SECS > $T/ours & OURS=$!
# 1 GiB of real, uncached writes in the middle of the window.
( sleep 2; dd if=/dev/urandom of=$T/blob bs=1m count=1024 2>/dev/null; sync ) &
wait $OURS; read ni1 no1 < <(netsum); vm_stat > $T/vm; wait $TOP
typeset -A O; while IFS='=' read -r k v; do O[$k]=$v; done < $T/ours
page=$(sysctl -n hw.pagesize)
vm() { awk -F: -v k="$1" '$1==k {gsub(/[ .]/,"",$2); print $2}' $T/vm; }
cpu=($(grep 'CPU usage' $T/top | tail -1 | sed -E 's/[^0-9. ]//g'))
row() { awk -v n="$1" -v a="$2" -v b="$3" -v u="$4" -v tol="$5" 'BEGIN {d=a-b; if(d<0)d=-d; printf "%-24s %14.2f %14.2f %-4s  diff %.2f  %s\n", n, a, b, u, d, (d<=tol ? "ok" : "CHECK"); }'; }
g() { awk -v x="$1" 'BEGIN {printf "%.4f", x/1073741824}'; }
m() { awk -v x="$1" 'BEGIN {printf "%.4f", x/1000000}'; }
printf '%-24s %14s %14s\n' reading frictionless "apple tool"
row "cpu user (top)"        $O[cpu_user]   $cpu[1] % 2.5
row "cpu system (top)"      $O[cpu_system] $cpu[2] % 2.5
row "wired (vm_stat)"       $(g $O[mem_wired])      $(g $(( $(vm "Pages wired down") * page ))) GB 0.15
row "compressed (vm_stat)"  $(g $O[mem_compressed]) $(g $(( $(vm "Pages occupied by compressor") * page ))) GB 0.15
row "free (vm_stat)"        $(g $O[mem_free])       $(g $(( $(vm "Pages free") * page ))) GB 0.6
row "net in (netstat)"      $(m $O[net_in])  $(m $((ni1-ni0))) MB 1
row "net out (netstat)"     $(m $O[net_out]) $(m $((no1-no0))) MB 1
row "boot free (df)"        $(m $O[boot_free]) $(m $(( $(df -k / | awk 'NR==2 {print $4}') * 1024 ))) MB 1200
row "disk written (1 GiB)"  $(m $O[disk_written]) 1073.74 MB 400
row "load 1m (sysctl)"      $O[load1] $(sysctl -n vm.loadavg | awk '{print $2}') "" 1
echo "power $O[watts] W"
