# sqxml

A fast XML parser for **sqgi Squirrel**. Read XML from a string, file or Gio stream. Get a complete tree by default, or use lazy mode to jump straight to the few elements you need.

**sqxml beat fast-xml-parser in 11 of 12 tests and xmldom in 10 of 12** while building the full tree. [See the Node.js benchmarks](#benchmarks-against-nodejs).

## Quick start

Copy [sqxml.nut](sqxml.nut) and the [sqxml/](sqxml/) directory into your project. You'll need sqgi with LLVM typed kernels and read-only `u8[]` support. We tested with sqgi 0.3.2.

```squirrel
local xml = import("sqxml.nut")
local doc = xml.parse("<book xmlns='urn:books' id='7'>One &amp; <b>two</b></book>")

assert(doc.root.namespaceURI == "urn:books")
assert(doc.root.attributes.id == "7")
assert(xml.text(doc.root) == "One & two")
```

[Files and streams](#files-and-streams) · [Eager or lazy?](#choosing-a-dom) · [Reading nodes](#reading-nodes) · [DTD validation](#validation-and-external-resources) · [Limits](#per-parse-limits) · [XML support](#scope)

## Benchmarks against Node.js

**21–3 to the squirrel.** Six documents, two machines, two Node.js libraries. We timed sqxml with its default eager DOM and the sqgi bytecode JIT on, so every win includes building the **entire tree**.

The biggest dunk? **39× as fast as fast-xml-parser** on 720 KB of ASCII text on x86-64. That's 0.648 ms for sqxml and 25.277 ms for fast-xml-parser.

For a more typical mix of nested elements, attributes and multilingual text, we parsed a 3,000-item catalog. On x86-64, sqxml finished in **13.60 ms**, fast-xml-parser in 18.07 ms and xmldom in 46.91 ms.

| Document | x86-64 vs fast-xml-parser | x86-64 vs xmldom | ARM64 vs fast-xml-parser | ARM64 vs xmldom |
| --- | ---: | ---: | ---: | ---: |
| 10,000 empty elements | 3.34× | 2.61× | 1.25× | 1.17× |
| 5,000 records | 1.30× | 3.04× | 1.36× | 2.32× |
| ASCII text | **39.01×** | 1.80× | **12.95×** | 2.10× |
| Unicode text | 3.12× | 0.66× | 3.09× | 0.79× |
| 3,000 catalog entries | 1.33× | **3.45×** | 1.39× | **2.64×** |
| 1,500 namespaced entries | 1.21× | 2.49× | 0.93× | 1.77× |

Each cell is the Node.js library's median time divided by sqxml's, calculated before rounding. Above 1× means sqxml won. **xmldom won Unicode text on both machines**, and **fast-xml-parser won namespaced entries on ARM64**.

If you only need one record, lazy mode can save more time. In a [separate catalog test](experiments/lazy/README.md), parsing and reading the last item took **1.01 ms lazy vs 14.01 ms eager** on x86-64 with JIT on. Eager won when reading every item.

<details>
<summary>Full timings, hardware, versions and raw samples</summary>

Median milliseconds per document over 15 measured parses after four warmups. Lower is faster. Both machines used the installed sqgi 0.3.2, fast-xml-parser 5.12.1 and @xmldom/xmldom 0.9.12. **Off** and **on** refer to the sqgi bytecode JIT. LLVM typed kernels were enabled throughout.

The lazy columns include validation, indexing and root construction. Reading children adds work later. The head-to-head results above use the eager-on column.

### Intel Core i7-12700 · x86-64 · Node.js 18.19.1 · CPU 14

| Input | Bytes | Eager off | Eager on | Lazy off | Lazy on | fast-xml-parser | xmldom |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 10,000 empty elements | 40,007 | 4.935 | 4.953 | 0.174 | 0.170 | 16.524 | 12.907 |
| 5,000 records | 275,007 | 11.331 | 10.339 | 0.798 | 0.795 | 13.462 | 31.451 |
| ASCII text | 720,007 | 0.673 | 0.648 | 0.643 | 0.629 | 25.277 | 1.168 |
| Unicode text | 190,007 | 0.403 | 0.401 | 0.403 | 0.399 | 1.251 | 0.266 |
| 3,000 catalog entries | 301,719 | 14.260 | 13.600 | 0.954 | 0.951 | 18.069 | 46.910 |
| 1,500 namespaced entries | 75,049 | 4.172 | 3.916 | 2.263 | 2.507 | 4.749 | 9.733 |

[Raw samples and sqgi executable checksum](experiments/llvm/results/x86_64.txt)

### Orange Pi 5 Pro · ARM64 · Node.js 26.10.0 · CPU 6

| Input | Bytes | Eager off | Eager on | Lazy off | Lazy on | fast-xml-parser | xmldom |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 10,000 empty elements | 40,007 | 15.662 | 16.562 | 0.528 | 0.599 | 20.686 | 19.335 |
| 5,000 records | 275,007 | 35.130 | 35.808 | 2.418 | 2.507 | 48.780 | 83.192 |
| ASCII text | 720,007 | 2.434 | 2.481 | 2.405 | 2.444 | 32.125 | 5.206 |
| Unicode text | 190,007 | 1.185 | 1.190 | 1.178 | 1.194 | 3.671 | 0.946 |
| 3,000 catalog entries | 301,719 | 45.570 | 45.243 | 2.969 | 3.047 | 62.963 | 119.470 |
| 1,500 namespaced entries | 75,049 | 12.986 | 13.873 | 6.998 | 7.911 | 12.843 | 24.624 |

[Raw samples and sqgi executable checksum](experiments/llvm/results/aarch64.txt)

Each process was pinned to a single logical CPU. Module loading, compilation of the typed kernels, input generation, disk I/O, result checking and explicit disposal were outside the timer. Node.js received decoded strings and sqxml received UTF-8 bytes. fast-xml-parser preserved order, attributes, whitespace and string values with no separate validation pass. Tree representations and validation rules differ. All six inputs produced matching digests of ordered elements, attributes and text. Compare within each machine because the hardware and Node.js versions differ.

To reproduce with the installed sqgi, run `experiments/llvm/run.sh`. Set `CPU` to pin a logical CPU and `SAVE` to keep the raw samples. See [benchmark methods and commands](experiments/llvm/README.md).

</details>

## API

All entry points return a document table with UTF-8 strings. The optional second argument accepts the same options for every input type.

| Entry point | Accepted input |
| --- | --- |
| `xml.parse(input, options)` | XML bytes in a Squirrel string, a `Gio.File`, a `Gio.InputStream` or a `Gio.IOStream` |
| `xml.parsePath(path, options)` | Local filesystem path |
| `xml.parseFile(source, options)` | `Gio.File` or local filesystem path |
| `xml.parseStream(stream, options)` | `Gio.InputStream` or the input side of a `Gio.IOStream` |

### Files and streams

Pass XML bytes to `parse` and local paths to `parsePath`. For a URI, use `Gio.File.new_for_uri(uri)`.

```squirrel
local xml = import("sqxml.nut")
local Gio = import("Gio")
local GLib = import("GLib")

local fromPath = xml.parsePath("book.xml")
local book = Gio.File.new_for_path("book.xml")
local fromFile = xml.parseFile(book)

local stream = Gio.MemoryInputStream.new_from_bytes(GLib.Bytes.new("<book/>"))
local fromStream = xml.parseStream(stream, {maxBytes=1024})
stream.close(null)
```

Gio reads are synchronous. sqxml buffers the stream from its current position to EOF, even in lazy mode. It closes files it opens and leaves streams you supply open. To detect an oversized input, it may read one byte beyond `maxBytes`.

- **Cancellation** — pass `{cancellable=myCancellable}` to cancel Gio open and read operations. Cancellation stops applying once in-memory parsing begins.
- **Base URI** — file and path calls use the file URI unless you set `baseURI`. Supply it explicitly for streams when needed.
- **Errors** — XML errors throw strings beginning with `XML`. Syntax errors include the source, one-based line and byte column. Gio errors and cancellations propagate as `sqgi.GError`. Decoder and resolver callbacks can throw their own errors.

### Choosing a DOM

| DOM option | Best for |
| --- | --- |
| `{dom="eager"}` (default) | Walking the whole tree, editing children and using array methods |
| `{dom="lazy"}` | Reading selected branches or jumping to a child by index |

```squirrel
local xml = import("sqxml.nut")
local data = "<r><item id='1'/><item id='2'>Tea &amp; coffee</item></r>"
local doc = xml.parse(data, {dom="lazy"})
local rows = doc.root.children
local last = rows[rows.len()-1]
assert(last.attributes.id == "2" && xml.text(last) == "Tea & coffee")
xml.materialize(doc)
assert(doc.root.children[1] == last)
local eager = xml.parse(data)
assert(!xml.isLazy(eager))
```

Lazy parsing checks the whole input before returning. The root is ready immediately. Each requested child is built once with its attributes and metadata, then cached. Direct indexing, `.len()` and `foreach` work on lazy child lists. A live list retains its normalized input and index. `xml.text` reads the entire requested subtree.

`xml.isLazy(doc)` reports whether the root has a lazy child list. It returns false for a leaf root, an eager fallback or a fully materialized document. Before structural edits, array methods or integer membership tests, call `xml.materialize(doc)`. It replaces lazy lists with arrays in place, preserves cached node identity and returns the same document. Reacquire list references afterwards.

The LLVM scanner reads normalized UTF-8 bytes directly. The fast path handles XML 1.0 with ASCII qualified names, namespaces, predefined references and UTF-8 values. Input declarations and newline normalization are shared across both DOMs.

The general XML grammar handles DTDs, XML 1.1, comments, CDATA, numeric references, Unicode names and custom validation or resource options. It uses the same LLVM kernel for character validation and returns an eager tree. `maxBytes`, `baseURI` and `cancellable` work with either DOM. The lazy index can request the general grammar when a batch exceeds the work budget or the 1,048,576-word capacity. Use `xml.isLazy(doc)` to check the returned tree.

### Reading nodes

Start at `doc.root`. Access attributes by name, iterate `node.children` in document order, or use `xml.text(node)` to collect the text in a subtree.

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
local xml = import("sqxml.nut")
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

## Scope

The parser targets [XML 1.0 Fifth Edition](https://www.w3.org/TR/xml/), [XML 1.1 Second Edition](https://www.w3.org/TR/xml11/), [Namespaces 1.0](https://www.w3.org/TR/xml-names/) and [Namespaces 1.1](https://www.w3.org/TR/xml-names11/). The XML declaration selects the version. Namespace processing defaults to on.

- Declarations, Unicode names, character references, predefined and user-defined entities, end-of-line and attribute normalization.
- Nested elements, mixed content, CDATA, comments and processing instructions in document order. Whitespace inside elements is preserved.
- Namespace scope, default namespaces, expanded attribute uniqueness, reserved bindings and XML 1.1 prefix undeclaration.
- DOCTYPE, internal and external subsets, parameter entities, INCLUDE and IGNORE sections, notations, parsed and unparsed entities, SYSTEM and PUBLIC identifiers.
- Attribute defaults and optional DTD validation, including content models, ID and IDREF constraints, enumerations, tokenized attributes, standalone constraints and fixed values.

This is an in-memory document parser. It preserves the parsed content, so details such as quote choice, original line endings and the spelling of character references are lost. Independent specifications such as XML Schema, XInclude, XPath and XSLT are outside its scope. It does not perform the optional XML 1.1 full Unicode normalization check.

### Packaging and runtime

Keep `sqxml/dom.nut`, `sqxml/index.sqk` and `sqxml/lexer.sqk` together under the directory containing `sqxml.nut`. Import the module once to share compiled kernels across parses. Setting `SQGI_JIT=0` turns off the Squirrel bytecode JIT while keeping the required LLVM kernels enabled.

## Verification

The unit suite and all 4,480 required W3C checks passed on ARM64 and x86-64 with the bytecode JIT on and off.

<details>
<summary>Run the coverage and benchmark suites</summary>

Run from the repository root.

```sh
SQGI_JIT=0 sqgi tests/coverage.nut
SQGI_JIT=0 sqgi tests/coverage.nut sqxml/dom.nut
sqgicheck --summary sqxml.nut sqxml/*.nut tests/*.nut
sqgi tests/benchmark.nut 7
```

The coverage commands use the [unit suite](tests/unit.nut) and [DOM tests](tests/dom.nut) with the Squirrel debug hook. They independently enumerate line instructions and function prototypes from temporary compiled closures using sqgi 0.3.2's binary format. The line metric excludes blank lines and lone closing braces emitted for implicit returns. The commands fail on a missed line or function. The W3C suite runs separately and contributes no coverage hits. These metrics cover Squirrel VM code. They do not measure typed kernel instructions or every possible path.

The tests include systematic truncation, byte and scalar boundaries, namespace collisions, entity recursion, malformed markup, resource limits, DTD validity and an exhaustive comparison of short child sequences against a separate regular expression.

</details>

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
