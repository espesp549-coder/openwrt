gcc -O1 -g -fsanitize=address,undefined -fno-sanitize=alignment -fno-strict-aliasing -Wall -Wextra -Wno-unused-function -Wno-sign-compare -Iinc -I. -I.. -DSRC="\"$1\"" h10.c -o $2 2>&1 | grep -E "error|warning" | grep -v "misleading\|unused\|paren" | head -20
exit 0
