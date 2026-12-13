# sqxml and Node.js benchmarks

[Results](../../README.md#benchmarks-against-nodejs) compare sqxml with fast-xml-parser and @xmldom/xmldom. The [ARM64](results/aarch64.txt) and [x86-64](results/x86_64.txt) sample files include the installed sqgi binary checksum, versions and CPU affinity.

## Run

From the repository root, with sqgi, Node.js, npm and Bash on PATH, run the following commands. Pinning with `CPU` requires taskset. Omit it to use the normal scheduler.

```sh
CPU=6 SAMPLES=15 SAVE=/tmp/sqxml-samples.txt experiments/llvm/run.sh
node experiments/llvm/report.mjs /tmp/sqxml-samples.txt
```

[run.sh](run.sh) finds the installed sqgi using PATH. Set `SQGI_BIN` for a specific executable. It installs the [locked npm dependencies](package-lock.json) in a temporary directory with install scripts disabled and generates the [six fixtures](fixtures.mjs) once. The input sizes and workload of the first four match [tests/benchmark.nut](../../tests/benchmark.nut). The catalog includes nested elements, attributes, Unicode, empty elements and escaped text. The namespace workload includes an XML declaration, a prefixed element and a prefixed attribute per row.

## Method

- [bench.mjs](bench.mjs) times each Node.js parser with a reusable configuration and already decoded input. fast-xml-parser uses ordered output with string values and untrimmed text. xmldom constructs a DOM.
- [bench.nut](bench.nut) calls the public API with eager and lazy options in alternating order. The launcher runs it in fresh processes with `SQGI_JIT=0` and then `SQGI_JIT=1`. The scanner borrows UTF-8 strings through the read-only `u8[]` API in both runs. The separately recorded scan-only samples exclude DOM construction.
- Each parser receives four warmups per fixture before the timed trials. Timings include parsing and creation of the returned representation. Garbage collection can occur during a trial. For lazy mode the timed work ends after indexing and root construction. [Selective reads and full traversal](../lazy/README.md) are measured separately.
- Before reporting medians, [report.mjs](report.mjs) checks sample counts, input lengths and a 32-bit FNV-1a digest over opening and closing boundaries, lexical names, sorted attribute pairs and ordered text. The digest traverses the whole tree outside timing. It does not test error handling or complete XML conformance.

## Verify

```sh
experiments/llvm/sqgi.sh experiments/llvm/verify.nut
SQGI_JIT=1 SQXML_TEST_LARGE=1 experiments/llvm/sqgi.sh experiments/llvm/verify.nut /tmp/sqxml-tests/xmlconf
```

The optional directory contains the [W3C corpus](../../README.md#w3c-conformance-tests). The verification script compares directly scanned documents with the general grammar, including namespace metadata. It also tests malformed bytes and tags, unvisited branches, input boundaries, split tokens, references and UTF-8. The lazy verification script reuses this suite. The bytecode JIT defaults to off in the test launcher.
