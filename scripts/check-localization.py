#!/usr/bin/env python3
"""Checks that every localizable string in Sources/ is translated in every language.

- finds Text("…"), Label("…"), Button("…"), .help("…"), prompt: Text("…"),
  String(localized: "…"), LocalizedStringKey `case` titles and HowItWorks steps;
- converts Swift interpolations to format specifiers (Int(…) → %lld, else → %@);
- checks en/es/pt-BR have the same keys and matching format specifiers.
Exit code 1 if anything is missing.
"""
import glob, re, sys, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANGS = ["en", "es", "pt-BR"]
LIT = r'"((?:[^"\\]|\\.)*)"'

def to_key(lit, swiftui):
    def spec(m):
        return "%lld" if m.group(1).startswith("Int(") else "%@"
    s = re.sub(r'\\\(((?:[^()]|\([^()]*\))*)\)', lambda m: "\0" + spec(m) + "\0", lit)
    if swiftui:
        s = s.replace("%", "%%").replace("\0%%lld\0", "%lld").replace("\0%%@\0", "%@")
    return s.replace("\0", "")

def source_keys():
    keys = {}
    for path in glob.glob(os.path.join(ROOT, "Sources/MotionWall/*.swift")):
        src = open(path, encoding="utf-8").read()
        pats = [
            (r'(?<![\w.])Text\(' + LIT, True),
            (r'Label\(' + LIT, True),
            (r'Button\(' + LIT, True),
            (r'\.help\(' + LIT, True),
            (r'String\(localized: ' + LIT, False),
            (r'case \.\w+: ' + LIT, True),            # LocalizedStringKey titles
            (r'step\(\d+, ' + LIT + r', ' + LIT + r', ' + LIT, True),
        ]
        for pat, swiftui in pats:
            for m in re.finditer(pat, src):
                groups = m.groups()
                if pat.startswith(r'step'):
                    groups = groups[1:]           # skip the SF Symbol name
                if pat.startswith(r'case') and "LocalizedStringKey" not in src:
                    continue
                for g in groups:
                    if g and not g.startswith("Motion Wall"):
                        keys.setdefault(to_key(g, swiftui), os.path.basename(path))
    return keys

def table(lang):
    text = open(os.path.join(ROOT, f"Resources/Localization/{lang}.lproj/Localizable.strings"), encoding="utf-8").read()
    return dict(re.findall(LIT + r'\s*=\s*' + LIT + r';', text))

def specs(s):
    return sorted(re.findall(r'%(?:lld|@|d)', s.replace("%%", "")))

ok = True
src = source_keys()
tables = {l: table(l) for l in LANGS}
for key, f in sorted(src.items()):
    for l in LANGS:
        if key not in tables[l]:
            print(f"missing [{l}] {key!r}  ({f})"); ok = False
for l in LANGS:
    for key, val in tables[l].items():
        if specs(key) != specs(val):
            print(f"format mismatch [{l}] {key!r} -> {val!r}"); ok = False
        if key not in src:
            print(f"unused [{l}] {key!r}")
print(f"{len(src)} strings in code, " + ", ".join(f"{l}: {len(t)}" for l, t in tables.items()))
print("OK" if ok else "FAILED")
sys.exit(0 if ok else 1)
