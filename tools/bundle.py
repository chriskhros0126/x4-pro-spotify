#!/usr/bin/env python3
"""Bundle modular Lua sources from app/src/ into a single XTOS Licorice index.lua."""
import argparse
import os
import re

REQUIRE_RE = re.compile(r"""\brequire\s*\(\s*['"]([^'"]+)['"]\s*\)""")

HEADER = """-- AUTO-GENERATED FILE: do not edit app/index.lua directly.
-- Edit the modular Lua files under app/src/ and run:
--   python tools/bundle.py app/src -o app/index.lua
-- (or run tools/pack.py, which bundles app/src/ automatically).

local __mods = {}
local __cache = {}
local function require(name)
  local c = __cache[name]
  if c ~= nil then return c end
  local fn = __mods[name]
  if not fn then error('module not found: ' .. tostring(name)) end
  __mods[name] = nil
  local res = fn()
  if res == nil then res = true end
  __cache[name] = res
  return res
end
"""


def _strip_lua_comments(src):
    out = []
    i = 0
    n = len(src)
    while i < n:
        if src[i:i + 2] == '--':
            if src[i:i + 4] == '--[[':
                end = src.find(']]', i + 4)
                i = n if end == -1 else end + 2
            else:
                while i < n and src[i] != '\n':
                    i += 1
            continue
        if src[i] in ("'", '"'):
            q = src[i]
            out.append(src[i])
            i += 1
            while i < n:
                out.append(src[i])
                if src[i] == '\\' and i + 1 < n:
                    out.append(src[i + 1])
                    i += 2
                    continue
                if src[i] == q:
                    i += 1
                    break
                i += 1
            continue
        out.append(src[i])
        i += 1
    return ''.join(out)


def discover_modules(src_dir):
    """Return sorted [(mod_name, rel_path, abs_path)] for all .lua files except main.lua."""
    mods = []
    for root, dirs, files in os.walk(src_dir):
        dirs[:] = [d for d in sorted(dirs) if not d.startswith('.')]
        for fn in sorted(files):
            if not fn.endswith('.lua'):
                continue
            abs_path = os.path.join(root, fn)
            rel_path = os.path.relpath(abs_path, src_dir).replace(os.sep, '/')
            if rel_path == 'main.lua':
                continue
            mod_name = rel_path[:-4].replace('/', '.')
            mods.append((mod_name, rel_path, abs_path))
    mods.sort(key=lambda item: item[0])
    return mods


def bundle_src(src_dir, out_path=None):
    """Bundle app/src modules and main.lua into one Lua 5.5 script."""
    main_path = os.path.join(src_dir, 'main.lua')
    if not os.path.isfile(main_path):
        raise FileNotFoundError(f'Missing entry module: {main_path}')

    mods = discover_modules(src_dir)
    mod_map = {m[0]: m for m in mods}

    sources = []
    for mod_name, rel_path, abs_path in mods:
        with open(abs_path, 'r', encoding='utf-8') as f:
            txt = f.read().replace('\r\n', '\n').replace('\r', '\n').rstrip('\n')
        sources.append((mod_name, rel_path, txt))

    with open(main_path, 'r', encoding='utf-8') as f:
        main_txt = f.read().replace('\r\n', '\n').replace('\r', '\n').rstrip('\n')

    # Validate every static require('...') resolves to a discovered module
    for label, txt in [(rel, src) for _, rel, src in sources] + [('main.lua', main_txt)]:
        stripped = _strip_lua_comments(txt)
        for m in REQUIRE_RE.finditer(stripped):
            dep = m.group(1)
            if dep not in mod_map:
                raise ValueError(f'{label}: unknown module in require({dep!r})')

    parts = [HEADER]
    for mod_name, rel_path, txt in sources:
        parts.append(
            f"__mods['{mod_name}'] = function()\n"
            f"-- >>> src/{rel_path}\n"
            f"{txt}\n"
            f"-- <<< src/{rel_path}\n"
            f"end\n\n"
        )
    parts.append(
        "-- >>> src/main.lua\n"
        f"{main_txt}\n"
        "-- <<< src/main.lua\n"
    )
    bundled = ''.join(parts)

    if out_path is not None:
        os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
        with open(out_path, 'w', encoding='utf-8', newline='\n') as f:
            f.write(bundled)
    return bundled


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('src_dir', help='Path to Lua module directory containing main.lua')
    ap.add_argument('-o', '--out', required=True, help='Output bundled Lua file path')
    args = ap.parse_args()
    mods = discover_modules(args.src_dir)
    bundle_src(args.src_dir, args.out)
    print(f'Bundled {len(mods)} module(s) + main.lua -> {args.out}')


if __name__ == '__main__':
    main()
