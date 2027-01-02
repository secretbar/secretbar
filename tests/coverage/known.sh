#!/bin/bash
# A script with a known coverage: the self-check of tests/coverage.sh (056). The lines that must
# not count as ran have the word never. A substitution on several lines is not measured.
set -euo pipefail
f() {
  local a=1
  if [ "$a" = 2 ]; then
    echo never
  fi
  case "$a" in
    1) echo one ;;
    2) echo never ;;
  esac
  printf '%s %s\n' \
    a \
    "$(echo sub
       [ "$a" = 1 ] ||
         echo no
       echo sub2)"
  echo x |
    cat |
    tr x y
  [ "$a" = 1 ] && echo yes \
    || echo never
}
g() {
  if [ "$1" = a ]; then
    echo a
  else
    echo never
  fi
}
f
# a function in a substitution, and a substitution in a substitution on the next lines
v="$(g a)"
w="$(
  g a
  printf '%s' "$(
    echo deep
    [ "$v" = a ] ||
      echo no
  )"
)"
( cd /
  echo "$w" )
while read -r l; do
  : "$l"
done < <(echo p
         echo q)
cat <<EOF
$(echo in a heredoc)
EOF
awk 'BEGIN {
  print "one command"
}'
exit 0
echo never
