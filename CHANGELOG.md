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
- The UTF-8 check is written as `Buf.isUtf8()`: the compiler the registry runs on uploads
  does not have `strIsUtf8`. `tests/registry.sh` checks the sources with that compiler.
- `tests/mutate.sh` runs mutation testing over the laws; tests were added for the cases it
  showed nothing to pin down (error positions, the largest size, quoting with `'` as
  delimiter, `validate` storing nothing).
- Field-level round-trip laws proven by Lean; further laws proven by the Clever kernel;
  whole-parser and whole-record laws tested.
