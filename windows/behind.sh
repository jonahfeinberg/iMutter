#!/bin/zsh
# What changed in the Mac app since the Windows app last caught up. "windows/behind.sh diff" shows the code, "windows/behind.sh done" says it's caught up.
cd ${0:A:h}/..; from=$(<windows/caught-up); look=(Sources sounds tests ':!tests/*.swift' ':!tests/run.sh')
case $1 in
  done) [ -z "$(git status --porcelain Sources sounds tests)" ] || { echo "Commit the Mac changes first."; exit 1; }; git log -1 --format=%H -- $look > windows/caught-up; echo "Windows has everything up to $(git log -1 --format='%h %s' $(<windows/caught-up))." ;;
  diff) git diff $from HEAD -- $look ;;
  *) [ -z "$(git diff --name-only $from HEAD -- $look)" ] && echo "Windows has everything the Mac has!" || { git log --reverse --format='%h %s' $from..HEAD -- $look; echo; git diff --stat $from HEAD -- $look; } ;;
esac
