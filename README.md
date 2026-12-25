# clever-csv

CSV parsing and serialization written in CleverLang: configurable delimiters, strict and
lenient modes, errors with byte offsets, optional limits for untrusted input. No
dependencies, no `unsafe`, no `extern`, no capabilities.

Version 0.1.0. Not yet published to the registry.

## Why

As of 2026-12-25 we found no CSV package in the CleverLang registry or in the `cleverlang`
organization (see [docs/research.md](docs/research.md)). This package is meant to be a small
one whose behavior is written down, and which says exactly which parts are proven and which
are only tested.

## Install

Requires CleverLang 0.4.2. The package name is `csv`; in the registry it will be
`@shrirajpawar4/csv`.

Until it is published, clone the repository next to your project and depend on the path:

```toml
[deps]
csv = { path = "../clever-csv", caps = [] }
```

```sh
clever lock --accept    # records the dependency's trust surface in clever.lock
clever build --release
```

After it is published:

```sh
clever-pkg add @shrirajpawar4/csv
clever lock --accept && clever build --release
```

`caps = []` states that the package is handed no file system, network, clock or randomness;
the compiler enforces it.

## Quick start

```clever
package quickstart

import csv.*

@limits(heap = 256 MiB)

fun main(io: Io): U8 {
  val (out, _, _, _, _, _, _, _) = io
  val result = parse(b"name,quote\r\nAda,\"said \"\"hi\"\"\"\r\n")
  when (result) {
    is Ok -> {
      val field = result.value.get(1u64, 1u64)
      when (field) {
        is Ok -> {
          out.println(field.value)
          if (field.value == b"said \"hi\"") { 0u8 } else { 1u8 }
        }
        is Err -> 1u8
      }
    }
    is Err -> 1u8
  }
}
```

A build has a heap limit of 64 MiB unless the program says otherwise. The program sets it,
not the library, with `@limits(heap = ..)` after the imports of its entry file. Reaching the
limit ends the process with a trap; it is not an error value.

## Parsing

| Function | Result |
|---|---|
| `parse(input)` | a `Table` of all records, with the default options |
| `parseWith(input, config)` | a `Table` with your options |
| `validate(input, config)` | the number of records; makes the same checks, stores no contents except header names |
| `reader(config)`, `Reader.next(input, record)` | one record at a time, reusing one `Record` |

With `hasHeader`, the first record is the header. Row numbers of a `Table` then start at the
record after it. Duplicate header names are an error.

```clever
package headers

import csv.*

fun main(io: Io): U8 {
  val config = parseConfig().copy(hasHeader = true)
  val result = parseWith(b"name,born\nAda,1815\nGrace,1906\n", config)
  when (result) {
    is Err -> 1u8
    is Ok -> {
      val born = result.value.getByName(1u64, b"born")
      when (born) {
        is Err -> 1u8
        is Ok -> if (born.value == b"1906" && result.value.rowCount() == 2u64 &&
                     result.value.findColumn(b"name") == Some(0u64)) { 0u8 } else { 1u8 }
      }
    }
  }
}
```

`Reader` does not build a table, so its memory use beyond the input is bounded by the
largest record. The input itself must still be in memory, and every call of `next` must be
given the same input. With `hasHeader`, the first record it delivers is the header.

```clever
package streaming

import csv.*

fun main(io: Io): U8 {
  val input = b"a,1\nb,2\nc,3\n"
  val made = reader(parseConfig())
  when (made) {
    is Err -> 1u8
    is Ok -> {
      var r = made.value
      var rec = record()
      var count = 0u64
      var more = true
      while (more) decreases (input.len + 1u64 -% count) {
        val got = r.next(input, rec)
        when (got) {
          is Err -> return 1u8
          is Ok -> more = got.value
        }
        if (more) {
          if (rec.len() != 2u64) { return 1u8 }
          count = count + 1u64
        }
      }
      if (count == 3u64) { 0u8 } else { 1u8 }
    }
  }
}
```

### Behavior

| Input | Behavior |
|---|---|
| line ends | outside quotes CR, LF and CR LF each end a record; they may be mixed |
| final line end | optional; it does not start another record |
| empty input, or a BOM only | zero records (and, with `hasHeader`, no header) |
| blank line | one record with one empty field; with `skipBlankLines` it is skipped. A line holding `""` is not blank |
| `a,` | two fields, the second empty |
| quote inside an unquoted field | strict: `UnexpectedQuote`. Lenient: an ordinary byte |
| byte after a closing quote | strict: `InvalidAfterQuote`. Lenient: kept, and the rest of the field is read as unquoted, so `"a"b` is `ab` |
| end of input inside quotes | `UnterminatedQuote` in both modes; the offset is that of the opening quote |
| spaces | data; never trimmed |
| BOM | a leading EF BB BF is skipped unless `skipBom` is false |
| NUL and other bytes | data |

Fields are bytes. UTF-8 is not required unless `requireUtf8` is set.

## Serialization

| Function | Result |
|---|---|
| `serialize(rows)` | bytes, with `writeConfig()` |
| `serializeWith(rows, config)` | bytes with your options |
| `serializeWithHeader(header, rows, config)` | the header, then the rows |
| `table.serialize(config)` | a parsed table, header first if there is one |
| `appendRecord(out, record, config)` | appends one record to a `Buf<U8>`, returns its length |
| `writeRecord(out, at, record, config)` | writes into a fixed `Bytes` from offset `at`, returns the new offset |
| `recordSize(record, config)`, `serializedSize(rows, config)` | the size, without writing |

Every record ends with the line ending, CR LF by default. A field is quoted when `quoteAll`
is set; when it holds the delimiter, a quote, CR or LF; when it is the only field of its
record and is empty; or when it begins with the bytes of a BOM. A call that fails writes
nothing.

```clever
package serializing

import csv.*

fun row(a: &Bytes, b: &Bytes): Buf<Bytes> {
  var r = Buf<Bytes>()
  r.push(a.toBuf())
  r.push(b.toBuf())
  r
}

fun main(io: Io): U8 {
  var rows = Buf<Buf<Bytes>>()
  rows.push(row(b"id", b"note"))
  rows.push(row(b"1", b"a, \"b\""))
  val text = serialize(rows)
  when (text) {
    is Err -> 1u8
    is Ok -> if (text.value == b"id,note\r\n1,\"a, \"\"b\"\"\"\r\n") { 0u8 } else { 1u8 }
  }
}
```

`writeRecord` never grows the buffer. When the record does not fit, the error is
`BufferTooSmall`, its `offset` field holds the number of bytes needed, and the buffer is
unchanged. It does allocate a temporary buffer of the record's size.

```clever
package fixedbuffer

import csv.*

fun add(rec: &mut Buf<Bytes>, field: &Bytes) {
  rec.push(field.toBuf())
}

fun main(io: Io): U8 {
  var rec = Buf<Bytes>()
  add(rec, b"abc")
  add(rec, b"def")
  var small = Bytes.zeros(4u64)
  val failed = writeRecord(small, 0u64, rec, writeConfig())
  when (failed) {
    is Ok -> 1u8
    is Err -> {
      if (failed.error.kind != ErrorKind.BufferTooSmall || failed.error.offset != 9u64) {
        return 1u8
      }
      var enough = Bytes.zeros(failed.error.offset)
      val wrote = writeRecord(enough, 0u64, rec, writeConfig())
      when (wrote) {
        is Err -> 1u8
        is Ok -> if (wrote.value == 9u64 && enough == b"abc,def\r\n") { 0u8 } else { 1u8 }
      }
    }
  }
}
```

`serialize`, `serializeWith`, `serializeWithHeader` and `Table.serialize` require every
record to have the same number of fields and otherwise return `InconsistentWidth`. To write
records of different widths, such as a table parsed with `flexible`, call `appendRecord`
for each.

## Configuration

Start from `parseConfig()` or `writeConfig()` and change fields with `copy`.

| `ParseConfig` field | Default | Meaning |
|---|---|---|
| `delimiter` | `44` (comma) | any ASCII byte except quote, CR and LF |
| `lenient` | `false` | accept stray quotes and bytes after a closing quote |
| `hasHeader` | `false` | the first record is a header |
| `flexible` | `false` | records may have different numbers of fields |
| `skipBlankLines` | `false` | skip empty lines |
| `skipBom` | `true` | skip a leading BOM |
| `requireUtf8` | `false` | refuse input that is not UTF-8 |
| `maxFieldBytes` | no limit | longest decoded field |
| `maxColumns` | no limit | most fields in a record |
| `maxRecords` | no limit | most records, the header included |

| `WriteConfig` field | Default | Meaning |
|---|---|---|
| `delimiter` | `44` (comma) | as above |
| `lineEnding` | `LineEnding.CrLf` | or `LineEnding.Lf` |
| `quoteAll` | `false` | quote every field |
| `formulas` | `FormulaPolicy.Keep` | `Keep`, `Reject` or `Prefix`; see [Security](#security) |

The quote character is always `"`.

```clever
package configured

import csv.*

fun main(io: Io): U8 {
  val read = parseConfig().copy(
    delimiter = 59u8,
    skipBlankLines = true,
    requireUtf8 = true,
    maxFieldBytes = 1024u64,
    maxColumns = 100u64,
    maxRecords = 10_000u64
  )
  val result = parseWith(b"a;b\n\nc;d\n", read)
  when (result) {
    is Err -> 1u8
    is Ok -> {
      val write = writeConfig().copy(delimiter = 9u8, lineEnding = LineEnding.Lf)
      val text = result.value.serialize(write)
      when (text) {
        is Err -> 1u8
        is Ok -> if (text.value == b"a\tb\nc\td\n") { 0u8 } else { 1u8 }
      }
    }
  }
}
```

## Errors

Failures are values of type `CsvError(kind, offset, row, column)`. `offset` is a 0-based
byte offset into the input, a BOM included; `row` and `column` are 0-based, and the header
is row 0 while parsing. `message()` returns a fixed text for the kind.

| `ErrorKind` | `offset`, `row`, `column` (0 where not listed) |
|---|---|
| `InvalidDelimiter` | none |
| `UnterminatedQuote` | the opening quote; row and column of the field |
| `UnexpectedQuote` | the quote; row, column |
| `InvalidAfterQuote` | the byte after the closing quote; row, column |
| `InconsistentWidth` | parsing: start of the record; row; first missing or extra column. Writing: offset 0 |
| `DuplicateHeader` | the second field of that name; its column |
| `MissingHeader`, `MissingColumn` | none |
| `RowOutOfRange` | the row asked for (not counting the header), and the column or 0 |
| `ColumnOutOfRange` | the row and column asked for (row 0 for a header or a `Record`) |
| `InvalidUtf8` | the first byte that starts no valid sequence |
| `FieldTooLong` | the first byte over the limit; row, column |
| `TooManyColumns` | the delimiter that starts the field over the limit (the record's start when the limit is 0); row, column |
| `TooManyRecords` | start of the record over the limit; row |
| `EmptyRecord` | writing: row |
| `BufferTooSmall` | `offset` is the number of bytes needed |
| `SizeOverflow`, `FormulaRejected` | writing: row, column (for `SizeOverflow` the column may be 0) |

While writing, `row` counts records of the output, so a header is row 0.

```clever
package errors

import csv.*

fun main(io: Io): U8 {
  val (out, _, _, _, _, _, _, _) = io
  val result = parse(b"a,b\nc,\"d")
  when (result) {
    is Ok -> 1u8
    is Err -> {
      val e = result.error
      out.println(e.message())
      if (e.kind == ErrorKind.UnterminatedQuote && e.offset == 6u64 && e.row == 1u64 &&
          e.column == 1u64) { 0u8 } else { 1u8 }
    }
  }
}
```

After a `Reader` returns an error, every later call returns the same error.

## API

```text
parse(input: &Bytes): Result<Table, CsvError>
parseWith(input: &Bytes, c: &ParseConfig): Result<Table, CsvError>
validate(input: &Bytes, c: &ParseConfig): Result<U64, CsvError>

parseConfig(): ParseConfig
writeConfig(): WriteConfig

Table.rowCount(): U64
Table.columnCount(row): Result<U64, CsvError>
Table.get(row, col): Result<Bytes, CsvError>                 an owned copy
Table.fieldEquals(row, col, b: &Bytes): Result<Bool, CsvError>
Table.appendField(out: &mut Buf<U8>, row, col): Result<U64, CsvError>
Table.hasHeader(): Bool
Table.headerCount(): U64
Table.header(col): Result<Bytes, CsvError>
Table.findColumn(name: &Bytes): U64?
Table.requireColumn(name: &Bytes): Result<U64, CsvError>
Table.getByName(row, name: &Bytes): Result<Bytes, CsvError>
Table.serialize(c: &WriteConfig): Result<Bytes, CsvError>

reader(c: ParseConfig): Result<Reader, CsvError>
Reader.next(input: &Bytes, rec: &mut Record): Result<Bool, CsvError>   false at the end
record(): Record
Record.len(): U64
Record.get(col): Result<Bytes, CsvError>
Record.clear()

recordSize(rec: &Buf<Bytes>, c: &WriteConfig): Result<U64, CsvError>
appendRecord(out: &mut Buf<U8>, rec: &Buf<Bytes>, c: &WriteConfig): Result<U64, CsvError>
writeRecord(out: &mut Bytes, at: U64, rec: &Buf<Bytes>, c: &WriteConfig): Result<U64, CsvError>
serializedSize(rows: &Buf<Buf<Bytes>>, c: &WriteConfig): Result<U64, CsvError>
serialize(rows: &Buf<Buf<Bytes>>): Result<Bytes, CsvError>
serializeWith(rows: &Buf<Buf<Bytes>>, c: &WriteConfig): Result<Bytes, CsvError>
serializeWithHeader(header: &Buf<Bytes>, rows: &Buf<Buf<Bytes>>, c: &WriteConfig): Result<Bytes, CsvError>

CsvError(kind, offset, row, column), CsvError.message(): Bytes
enum ErrorKind, LineEnding, FormulaPolicy
```

More programs are in [examples/](examples), and the design is described in
[docs/architecture.md](docs/architecture.md).

## Verification status

The package is partly verified. Details, the full list of laws and the trusted base are in
[docs/verification.md](docs/verification.md).

- Proven by Lean, for all inputs: a field written quoted (or unquoted, if it needs no
  quotes) is recovered by the parser's transition function, which leaves exactly the rest of
  the input (`quoted_roundtrip`, `plain_roundtrip`). The laws speak about a list model of
  the field, not about the byte buffers of the parser and writer.
- Proven by the Clever kernel: facts about one step of the transition function, the size
  arithmetic of the writer, and that two loops equal their recursive definitions.
- Only tested: that the optimized parser agrees with a byte-at-a-time version, the
  round trip of whole records through the public functions, and that `validate` and `Reader`
  agree with `parse`.

## Security

Parsing untrusted input is memory-safe by the language's checks, but the default
configuration has no limits: set `maxFieldBytes`, `maxColumns` and `maxRecords`, bound the
size of the input before reading it, and choose the program's heap limit.

A spreadsheet may run a field that starts with `=`, `+`, `-`, `@`, TAB or CR as a formula.
The writer keeps such fields as they are by default. Set
`formulas = FormulaPolicy.Reject` or `FormulaPolicy.Prefix` when the output may be opened in
a spreadsheet and the data is not trusted. `Prefix` puts `'` before the field, which changes
the data.

See [docs/security.md](docs/security.md). To report a vulnerability see
[SECURITY.md](SECURITY.md).

## Compatibility

- CleverLang 0.4.2 and Lean 4.34.0 (the latter only to check the proofs).
- Built and tested only on macOS arm64. The CI configuration also names Linux x86-64 but has
  not been run. Other targets, including WebAssembly, are untested.
- The format follows RFC 4180, with the extensions listed under Behavior. Line ends written
  by default are CR LF.

## Limitations

- The whole input must be in memory. There is no chunked or incremental input.
- A `Table` holds a decoded copy of all fields, an 8-byte offset for each field and another
  for each record, besides your input.
- `Table.serialize` and the `serialize*` functions refuse records of different widths; use
  `appendRecord`.
- The quote character is fixed, and there is no escape character other than a doubled quote.
- `writeRecord` allocates a temporary buffer.
- The heap limit, 64 MiB by default, is set by the program that uses the library.
- No type conversion, comment lines, trimming or dialect detection.

## Benchmarks and comparison with other parsers

`benchmarks/` holds a seeded workload generator and programs that run the same files
through this library, Python's `csv` and the Rust `csv` crate. Results, with hardware,
versions and method, are in [benchmarks/RESULTS.md](benchmarks/RESULTS.md).

`tests/differential.py` compares the library with Python's `csv` module and with a separate
model of the behavior table on seeded random inputs; with `--rust` or `--papaparse` it also
compares with the Rust crate and with PapaParse. `tests/fuzz.py` is a seeded mutation
fuzzer. These are tests, not proofs.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## License

MIT, see [LICENSE](LICENSE).
