#!/usr/bin/env python3
"""Syntax-only check of Swift files using tree-sitter (no type checking!).
Usage: swift_syntax_check.py <file-or-dir> ...   Exit code 1 if any parse error."""
import sys, pathlib
import tree_sitter_swift as tss
from tree_sitter import Language, Parser

parser = Parser(Language(tss.language()))

def errors(node, out):
    if node.type == "ERROR" or node.is_missing:
        out.append(node)
        return
    for c in node.children:
        if c.has_error or c.is_missing or c.type == "ERROR":
            errors(c, out)

def check(path):
    src = path.read_bytes()
    tree = parser.parse(src)
    out = []
    if tree.root_node.has_error:
        errors(tree.root_node, out)
    for n in out[:5]:
        line = src.splitlines()[n.start_point[0]].decode(errors="replace").strip()
        print(f"{path}:{n.start_point[0]+1}:{n.start_point[1]+1}: syntax error near: {line[:100]}")
    return not tree.root_node.has_error

files = []
for a in sys.argv[1:]:
    p = pathlib.Path(a)
    files += sorted(p.rglob("*.swift")) if p.is_dir() else [p]
bad = sum(0 if check(f) else 1 for f in files)
print(f"checked {len(files)} files, {bad} with syntax errors")
sys.exit(1 if bad else 0)
