"""Build the offline sample data from the same literals used by FastAPI."""
import ast
import json
from pathlib import Path

source = ast.parse(Path("server/app.py").read_text())
rows = next(ast.literal_eval(n.value) for n in source.body
            if isinstance(n, ast.Assign) and getattr(n.targets[0], "id", "") == "samples")
assert all(len(row) == 6 for row in rows)
Path("build/Samples.swift").write_text("let offlineRows: [[String]] = " +
                                      json.dumps(rows, ensure_ascii=False) + "\n")
