#!/bin/sh

# curl -fsSL https://mysite.com | sh -s -- file.txt
# curl -fsSL https://mysite.com | sh -s -- file1.txt file2.txt
# cat file.txt | sh <(curl -fsSL https://mysite.com)

# Read from file arguments if provided, otherwise read from stdin
if [ $# -gt 0 ]; then
  data=$(cat "$@")
else
  data=$(cat)
fi

# Strip trailing newline and encode to single-line base64
encoded=$(printf "%s" "$data" | base64 | tr -d '\n')

# Send OSC 52 escape sequence (wrapped for tmux if inside a tmux session)
if [ -n "$TMUX" ]; then
  printf "\033Ptmux;\033\033]52;c;%s\a\033\\" "$encoded"
else
  printf "\033]52;c;%s\a" "$encoded"
fi
