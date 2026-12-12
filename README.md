# sqxml

A single-file XML parser written in sqgi Squirrel. Copy [sqxml.nut](sqxml.nut) into your project. Only path-based reads import Gio. The parser uses no native XML bindings or LLVM kernels. The tests use sqgi 0.3.2.

```squirrel
local xml = dofile("sqxml.nut")
local doc = xml.parse("<book xmlns='urn:books' id='7'>One &amp; <b>two</b></book>")

assert(doc.root.namespaceURI == "urn:books")
assert(doc.root.attributes.id == "7")
assert(xml.text(doc.root) == "One & two")
```

For a path, a `Gio.File` or an open stream, use the same options and document API.

```squirrel
local xml = dofile("sqxml.nut")
local Gio = import("Gio")
local GLib = import("GLib")

local fromPath = xml.parsePath("book.xml")
local book = Gio.File.new_for_path("book.xml")
local fromFile = xml.parseFile(book)

local stream = Gio.MemoryInputStream.new_from_bytes(GLib.Bytes.new("<book/>"))
local fromStream = xml.parseStream(stream, { maxBytes = 1024 })
stream.close(null)
```

## Scope

The parser targets [XML 1.0 Fifth Edition](https://www.w3.org/TR/xml/), [XML 1.1 Second Edition](https://www.w3.org/TR/xml11/), [Namespaces 1.0](https://www.w3.org/TR/xml-names/) and [Namespaces 1.1](https://www.w3.org/TR/xml-names11/). The XML declaration selects the version. Namespace processing defaults to on.

- Declarations, Unicode names, character references, predefined and user-defined entities, end-of-line and attribute normalization.
- Nested elements, mixed content, CDATA, comments and processing instructions in document order. Whitespace inside elements is preserved.
- Namespace scope, default namespaces, expanded attribute uniqueness, reserved bindings and XML 1.1 prefix undeclaration.
- DOCTYPE, internal and external subsets, parameter entities, INCLUDE and IGNORE sections, notations, parsed and unparsed entities, SYSTEM and PUBLIC identifiers.
- Attribute defaults and optional DTD validation, including content models, ID and IDREF constraints, enumerations, tokenized attributes, standalone constraints and fixed values.

This is an in-memory document parser. It preserves the parsed content, so details such as quote choice, original line endings and the spelling of character references are lost. Independent specifications such as XML Schema, XInclude, XPath and XSLT are outside its scope. It does not perform the optional XML 1.1 full Unicode normalization check.

## API

All entry points return a document table with UTF-8 strings. The second argument is an optional table of parser options.

| Entry point | Accepted input |
| --- | --- |
| `xml.parse(input, options)` | XML bytes in a Squirrel string, a `Gio.File`, a `Gio.InputStream` or a `Gio.IOStream` |
| `xml.parsePath(path, options)` | Local filesystem path |
| `xml.parseFile(source, options)` | `Gio.File` or local filesystem path |
| `xml.parseStream(stream, options)` | `Gio.InputStream` or the input side of a `Gio.IOStream` |

Strings passed to `parse` always contain XML bytes. Use `parsePath` or `parseFile` to open a path. For a URI, pass a `Gio.File` constructed with `Gio.File.new_for_uri(uri)`. File and path calls use the file URI as `baseURI` unless you supply one. For a stream, set `baseURI` explicitly if you need it.

Gio reads are synchronous. The parser reads from the current stream position through EOF, buffering the bytes before decoding and constructing the tree. It checks `maxBytes` while reading and may consume one extra byte to detect an oversized input. Caller-owned streams stay open on success and failure. The parser closes streams it opens itself. Pass `{ cancellable = myCancellable }` with a `Gio.Cancellable` to cancel Gio open and read operations. Cancellation does not interrupt the subsequent in-memory parse.

XML errors throw a string beginning with `XML`. Syntax errors include the current source identifier, one-based line and byte column where the parser detected the error. Gio I/O errors and cancellations propagate as `sqgi.GError`. Decoder and resolver callbacks can throw their own errors.

| Node kind | Fields |
| --- | --- |
| `document` | `root`, `children`, `version`, `encoding`, `standalone`, `doctype` |
| `element` | `name`, `prefix`, `localName`, `namespaceURI`, `attributes`, `attributeNames`, `children` |
| `text`, `cdata`, `comment` | `value` |
| `pi` | `target`, `value` |
| `doctype` | `name`, `baseURI`, `publicId`, `systemId`, `elements`, `attributes`, `entities`, `parameters`, `notations` |
| `entityReference` | `name` of an unresolved general entity in content |

`encoding` is the declared spelling or null. `standalone` is true, false or null. `name` retains the lexical QName. `attributes` maps original attribute names to normalized strings, including namespace declarations and DTD defaults. `attributeNames[key]` holds the prefix, local name and namespace URI. Absent prefixes and namespaces are null. The default namespace applies only to elements. With `namespaces = false`, names remain unsplit and `attributeNames` is empty.

`xml.text(node)` iteratively concatenates descendant text and CDATA, omitting comments, processing instructions and unresolved references. Entity expansion can yield adjacent text nodes. Read `children` when boundaries or unresolved entities matter.

### Validation and external resources

`validate = true` requires a DOCTYPE and checks DTD validity. Non-validating parsing still processes declarations it reads, including entity definitions, attribute defaults and normalization.

Opening a document never enables automatic file or network access for external entities. By default the parser skips the external subset in non-validating mode. Validation of an external subset and use of a declared external parsed entity require a resolver. If a declaration could be in an external subset or parameter entity, non-validating mode can preserve an undeclared reference in element content as an `entityReference` node. Standalone documents and validation reject it.

```squirrel
local xml = dofile("sqxml.nut")
local document = "<!DOCTYPE note SYSTEM 'note.dtd'><note>&message;</note>"
local doc = xml.parse(document, {
    baseURI = "notes/input.xml",
    validate = true,
    resolve = function(systemId, publicId, origin) {
        if (origin == "notes/input.xml" && systemId == "note.dtd")
            return { uri = "notes/note.dtd",
                     bytes = "<!ELEMENT note (#PCDATA)><!ENTITY message 'hello'>" }
        return null
    }
})
assert(xml.text(doc) == "hello")
```

The resolver receives the literal system identifier, normalized public identifier or null, and the source URI containing the declaration. Return raw bytes, `{ bytes = ..., uri = ... }` to set the base for nested declarations, or null to deny access. Raw byte returns use the system identifier as the next base. Choose the URI policy in the application. For untrusted documents use a small allowlist and limit resources before loading them.

### Encodings

The reader supports UTF-8, UTF-16 and UTF-32 with byte-order detection, ASCII, US-ASCII and ISO-8859-1. Use a BOM for generic UTF-16 or UTF-32. Explicit endian encodings can be detected from a leading XML declaration. Invalid scalar values, overlong UTF-8, broken surrogate pairs and encoding conflicts raise errors.

For other ASCII-compatible declared encodings provide `decode(upperCaseEncoding, bytes)`. Return the whole document as UTF-8 with the ASCII declaration unchanged, or null to reject the encoding. For example, the conformance runner uses sqgi's GLib binding for three additional Japanese encodings.

### Per-parse limits

Each option overrides a default. The element stack is iterative. Entity expansion, nested DTD groups and conditional sections have separate depth limits.

| Option | Default | Counts |
| --- | ---: | --- |
| `maxBytes` | 67,108,864 | Input bytes per source |
| `maxDepth` | 512 | Open elements including the root |
| `maxAttributes` | 4,096 | Attributes per element including defaults |
| `maxNodes` | 1,000,000 | Nodes appended to the document and its elements |
| `maxReferences` | 100,000 | Character, general and parameter references processed |
| `maxExpansion` | 8,388,608 | Cumulative bytes charged for entity replacements, external sources and applied defaults |
| `maxEntityDepth` | 32 | Active entity sources including the external subset |
| `maxModelDepth` | 64 | DTD group and conditional nesting |
| `maxModelPositions` | 2,048 | Name positions in each children content model |

These limits bound particular operations. They are not a total memory budget. A DOM and the tables used for validation can occupy considerably more memory than the input.

## Verification

Run from this directory.

```sh
sqgi tests/coverage.nut
sqgicheck --summary sqxml.nut tests/*.nut
sqgi tests/benchmark.nut 7
```

The coverage command runs [the unit suite](tests/unit.nut) with the Squirrel debug hook. It independently enumerates line instructions and function prototypes from a temporary compiled closure using sqgi 0.3.2's binary format. The line metric excludes blank lines and lone closing braces emitted for implicit returns. The command fails on a missed line or function. The W3C suite runs separately and contributes no coverage hits. Line and function coverage do not measure every possible path.

The tests include systematic truncation, byte and scalar boundaries, namespace collisions, entity recursion, malformed markup, resource limits, DTD validity and an exhaustive comparison of short child sequences against a separate regular expression.

### W3C conformance tests

Use the [W3C XML test suite](https://www.w3.org/XML/Test/) released on 23 September 2013. The archive is external to this project.

```sh
work=$(mktemp -d)
curl -fL https://www.w3.org/XML/Test/xmlts20130923.tar.gz -o "$work/xmlts.tar.gz"
echo "9b61db9f5dbffa545f4b8d78422167083a8568c59bd1129f94138f936cf6fc1f  $work/xmlts.tar.gz" | sha256sum --check - &&
    tar -xzf "$work/xmlts.tar.gz" -C "$work" &&
    sqgi tests/conformance.nut "$work/xmlconf"
```

The runner checks 2,240 applicable cases in both modes and compares 424 second canonical outputs byte for byte. It exercises 32 optional error cases separately and skips 313 cases for earlier editions. It honors the suite's namespace flags. The runner corrects the archive's base path for the Edinburgh miscellaneous fixtures.

### Speed

The parser slices runs of text, validates UTF-8 directly from bytes, uses a table for ASCII names and copies namespace scope only when a binding changes. DTD child models compile into position automata with numeric transitions.

On the development machine with sqgi 0.3.2, median CPU time over seven parses including tree construction was as follows. The baseline was the first implementation that passed the required W3C checks and output comparisons. Timings vary by machine.

| Fixture | Input bytes | Baseline | Optimized |
| --- | ---: | ---: | ---: |
| 10,000 empty elements | 40,007 | 81.4 ms | 59.1 ms |
| 5,000 records with attributes and references | 275,007 | 201.9 ms | 150.6 ms |
| Unicode text | 190,007 | 74.0 ms | 25.3 ms |
| ASCII text | 720,007 | 21.0 ms | 20.9 ms |
