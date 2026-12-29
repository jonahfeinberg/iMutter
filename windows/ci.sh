#!/bin/zsh
# Tries the last commit on GitHub's Windows computers and shows what went wrong. Usage: windows/ci.sh <folder>
# The folder gets the installer (inst) and pictures of every page (shots).
cd ${0:A:h}/..; [ -z "$(git status --porcelain windows tests .github)" ] || { echo "Commit first. It only tries what's committed."; exit 1; }
git -c credential.helper= -c credential.helper='!gh auth git-credential' push -qf origin HEAD:refs/heads/ci || exit 1
sha=$(git rev-parse HEAD); for i in {1..30}; do sleep 3; id=$(gh run list -b ci -L 3 --json databaseId,headSha -q ".[]|select(.headSha==\"$sha\")|.databaseId" | head -1); [ -n "$id" ] && break; done
for i in {1..110}; do [ "$(gh run view $id --json status -q .status)" = completed ] && break; sleep 10; done
mkdir -p $1; gh run view $id --log > $1/ci.log 2>/dev/null; gh run view $id --json conclusion,jobs -q '.conclusion, (.jobs[].steps[]|select(.conclusion=="failure")|.name)'
cut -f3- $1/ci.log | cut -c30-500 | grep -aE "^WRONG|^PROBLEM|^   [a-z0-9]|right,|^== |error|Error|MB$|^ --->|at iMutter" | grep -v "echo\|\\$\|DEP0169"
rm -rf $1/shots $1/inst; gh run download $id -n installer -D $1/inst; gh run download $id -n shots -D $1/shots; ls $1/shots | wc -l
