#!/usr/bin/env python3
"""Static checks for Lua code targeting the XTOS Licorice Lua 5.5 runtime.

Adapted from omer-faruq-xteink/touch-licorice-apps (MIT).
Catches assignment to `for`-loop control variables (const in Lua 5.5) and
runs a real Lua 5.5 compile check when `lupa.lua55` is installed.
"""
import os
import re
import sys

FOR_RE = re.compile(r'^\s*for\s+([\w\s,]+?)\s+(?:=|in)\b')


def check(path):
    problems = []
    with open(path, encoding='utf-8') as f:
        lines = f.read().split('\n')

    stack = []
    depth = 0
    for no, line in enumerate(lines, 1):
        code = re.sub(r'--.*$', '', line)
        m = FOR_RE.match(code)
        if m:
            names = [n.strip() for n in m.group(1).split(',') if n.strip()]
            stack.append((names, depth))
        for names, _ in stack:
            for n in names:
                if (
                    re.search(r'(^|[^\w.:])' + re.escape(n) + r'\s*=[^=]', code)
                    and not re.match(r'\s*local\b', code)
                    and not FOR_RE.match(code)
                ):
                    problems.append(
                        f'{path}:{no}: assignment to for-loop variable "{n}" (const in Lua 5.5)'
                    )
        depth += (
            len(re.findall(r'\b(function|do|then|repeat)\b', code))
            - len(re.findall(r'\b(end|until)\b', code))
            - len(re.findall(r'\belseif\b', code))
        )
        while stack and depth <= stack[-1][1]:
            stack.pop()
    return problems


_L55 = None


def compile55(path):
    global _L55
    if _L55 is None:
        try:
            import lupa.lua55 as l55
            _L55 = l55.LuaRuntime().eval(
                'function(s, name) local _f, err = load(s, name); return err end'
            )
        except ImportError:
            _L55 = False
    if not _L55:
        return []
    with open(path, encoding='utf-8') as f:
        err = _L55(f.read(), '@' + path)
    return [f'{err} (Lua 5.5 compile)'] if err else []


def expand_paths(args):
    out = []
    for p in args:
        if os.path.isdir(p):
            for root, dirs, fns in os.walk(p):
                dirs[:] = [d for d in sorted(dirs) if not d.startswith('.')]
                for fn in sorted(fns):
                    if fn.endswith('.lua'):
                        out.append(os.path.join(root, fn))
        else:
            out.append(p)
    return out


if __name__ == '__main__':
    all_problems = []
    for p in expand_paths(sys.argv[1:]):
        all_problems += check(p)
        all_problems += compile55(p)
    for p in all_problems:
        print(p)
    print('lualint55:', 'no problems' if not all_problems else f'{len(all_problems)} problem(s)')
    sys.exit(1 if all_problems else 0)
