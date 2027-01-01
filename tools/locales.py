#!/usr/bin/env python3
"""Translations: writes tools/Locales.template.lua (every text, English = English) and prints
how complete each Locales.xxXX.lua is. Run from the repo root: python3 tools/locales.py

Keys are the texts in L["..."] in the code, plus the ones the code builds at run time
(they are taken from the existing translation files, as long as the code still holds them)."""
import glob, re

KEY = re.compile(r'L\[("(?:[^"\\]|\\.)*")\]')
ENTRY = re.compile(r'^\s*\[("(?:[^"\\]|\\.)*")\]\s*=', re.M)

code, source = set(), ""
for f in sorted(glob.glob("*.lua")):
    if not re.match(r"Locales\.....\.lua|WhatsNew", f):
        text = open(f, encoding="utf-8").read()
        code |= set(KEY.findall(text))
        source += text

files = sorted(glob.glob("Locales.????.lua"))
langs = {f[8:12]: set(ENTRY.findall(open(f, encoding="utf-8").read())) for f in files}
dynamic = {k for k in set().union(*langs.values()) - code if k in source} if langs else set()  # a text the code no longer holds is stale
keys = sorted(code | dynamic, key=lambda k: (k.lower(), k))  # same order on every run

out = ["-- Bonanza translation template. Copy this file to Locales.xxXX.lua (your client language,",
       "-- e.g. frFR), set the language in the line below and translate the right side of each line.",
       "-- Keep %s, %d, %% and the like in the same order. A line left in English stays English.",
       "-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.",
       "local _, ns = ...",
       'if not ns or type(ns.L) ~= "table" or GetLocale() ~= "xxXX" then return end',
       "",
       "local tr = {"]
out += [f"\t[{k}] = {k}," for k in keys]
out += ["}", "", "for key, value in pairs(tr) do ns.L[key] = value end", ""]
open("tools/Locales.template.lua", "w", encoding="utf-8").write("\n".join(out))

print(f"{len(keys)} texts ({len(dynamic)} built at run time). Template: tools/Locales.template.lua")
for lang, have in langs.items():
    missing = [k for k in keys if k not in have]
    stale = sorted(have - set(keys))
    print(f"{lang}: {len(keys) - len(missing)}/{len(keys)} translated" + (f", {len(stale)} no longer used" if stale else ""))
    for k in missing:
        print(f"  missing: {k}")
