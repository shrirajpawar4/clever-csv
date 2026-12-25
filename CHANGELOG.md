# Changelog

## 0.1.0 (unreleased)

First version.

- Parsing into a `Table` (`parse`, `parseWith`), validation without storing contents
  (`validate`) and record-by-record reading of an in-memory input (`Reader`).
- Options: delimiter, strict or lenient, header row, uneven widths, blank lines, BOM, UTF-8
  check, limits on field length, columns and records.
- Writing: whole inputs, single records, and into a fixed buffer; CR LF or LF; quote all;
  formula policy.
- Errors with kind, byte offset, row and column.
- Field-level round-trip laws proven by Lean; further laws proven by the Clever kernel;
  whole-parser and whole-record laws tested.
