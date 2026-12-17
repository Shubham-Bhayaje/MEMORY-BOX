---
trigger: always_on
description: Query the graphify knowledge graph at graphify-out/ before reading source files or grepping, to minimize file reads and token usage.
---

## graphify

This project has a graphify knowledge graph at `graphify-out/`.

Rules (for this project and all future conversations):
- Before reading source files or grepping, query the graph first when `graphify-out/graph.json` exists.
- Use the cheapest command that answers the question:
  - `graphify def NAME` (where something is defined)
  - `graphify callers NAME` and `graphify callees NAME` (add `--depth 3` for callers of callers; `callers` already cross-checks with `rg`, so do not grep again to confirm)
  - `graphify outline FILE` (symbols in a file)
  - `graphify importers FILE` (files importing a file)
  - `graphify chain FROM TO` / `graphify tests NAME` (call chains and related tests)
  - `graphify query "<question>"` for broader questions (or `query_graph` via MCP)
  - `graphify path "A" "B"` and `graphify explain "X"` for connections (or `shortest_path` / `get_node` via MCP)
  - `graphify affected "X"` before changing shared code
  - `graphify section "<heading>"` for a Markdown section (or `get_section` via MCP)
- If `graphify-out/wiki/index.md` exists, navigate it instead of reading raw files.
- Read `graphify-out/GRAPH_REPORT.md` only for broad architecture questions, not for every task (or when `query`/`path`/`explain` do not surface enough context).
- Open a full source file only after the graph has pointed to the exact file and line, and read only the relevant part.
- After you change code, run `graphify update .` so the graph stays current (AST-only, no LLM needed, no API cost).
- If the graph looks stale or a symbol is missing, run `graphify update .` first, then fall back to normal search.
