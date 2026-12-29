#!/bin/zsh
# Every check that doesn't need Windows, in three lanes. Needs llama-server and IMUTTER_GEMMA. Usage: windows/test.sh
cd ${0:A:h}/../tests; dotnet build ../windows/Checks -v q -nologo >/dev/null || exit 1; D=../windows/Checks/bin/Debug/net11.0/checks.dll; O=${TMPDIR:-/tmp}/imutter-checks; rm -rf $O; mkdir -p $O
lane() { for t in $@; do dotnet $D ${t%%:*} ${t#*:} > $O/${${t//\//_}//:/-}.out 2>&1; done }
lane brands:brands/dev.tsv text:text.tsv text:hard.tsv text:big/dev.tsv text:marks.tsv text:names.tsv text:new/swap.tsv orders:orders/assist.tsv orders:orders/back.tsv orders:orders/dev.tsv edit:new/edit.tsv screen:screen/dev.tsv learn: &
lane brands:brands/fresh.tsv text:fresh.tsv text:big/final.tsv text:repeats.tsv text:scratch.tsv text:new/spoken.tsv orders:orders/fresh.tsv orders:orders/more.tsv edit:new/edit2.tsv screen:screen/fresh.tsv quotes:quotes.tsv parts: &
lane brands:brands/unseen.tsv text:swaps.tsv text:big/unseen.tsv text:new/spoken2.tsv text:new/unseen2.tsv orders:orders/new.tsv orders:orders/next.tsv orders:orders/watching.tsv screen:screen/unseen.tsv spoken: shape:new/shape.txt &
wait
grep -H "right;" $O/*.out | sed "s|$O/||"
grep -h "right;" $O/*.out | grep -oE "[0-9]+/[0-9]+" | awk -F/ '{a+=$1;b+=$2} END {print a"/"b" in all"}'
