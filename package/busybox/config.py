"""config.py .config FRAGMENT...: apply CONFIG_X=value lines to a kconfig file."""
import re, sys
want = {}
for f in sys.argv[2:]:
    want.update(l.strip().split("=", 1) for l in open(f) if "=" in l)
out = []
for l in open(sys.argv[1]):
    m = re.match(r"(?:# )?(CONFIG_\w+)(?:=| is not set)", l)
    if not (m and m[1] in want):
        out.append(l)
out += [f"# {k} is not set\n" if v == "n" else f"{k}={v}\n" for k, v in want.items()]
open(sys.argv[1], "w").writelines(out)
