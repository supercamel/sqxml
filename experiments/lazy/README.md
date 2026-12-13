# Lazy sqxml DOM

Use the [public lazy DOM option](../../README.md#choosing-a-dom) when you need a few branches of a large document. The [eager LLVM parser](../../README.md#choosing-a-dom) is faster when reading every node.

Run from the sqxml root with `experiments/llvm/sqgi.sh`. The launcher defaults to disabled bytecode JIT and leaves typed LLVM kernels enabled. Set `SQGI_JIT=1` to enable the bytecode JIT.

```squirrel
local xml = import("sqxml.nut")
local doc = xml.parse("<r><item id='1'/><item id='2'>Tea &amp; coffee</item></r>", {dom="lazy"})
local items = doc.root.children
local last = items[items.len()-1]
print(last.attributes.id + " " + xml.text(last) + "\n")
assert(items[1] == last)
xml.materialize(doc)
assert(typeof doc.root.children == "array")
```

## API and costs

- `parse` validates the document before returning. It builds the root immediately. Reading a child creates that node, its attributes and namespace metadata, or its decoded text. Subsequent reads return the same object.
- Nonempty lazy child lists support `.len()`, zero-based integer indexing and `foreach`. Indexed access goes directly to the requested child, even at the end of a large list. A list is a Squirrel instance. Array methods, integer membership with `in` and structural edits require `xml.materialize(doc)`, which expands the remaining lists in place and returns the document. Reacquire list references afterwards. Empty lists and the document's top-level children are already arrays.
- A retained lazy list keeps the normalized source, packed index and its cached nodes alive. Full traversal pays for both the index and all accessed nodes. `xml.text(node)` visits the entire subtree.
- The lazy path handles the [LLVM lexer subset](../../README.md#choosing-a-dom). All entry points support `dom="lazy"`, including buffered Gio input. Inputs that need the general grammar use LLVM character validation and return an eager tree. The benchmark adapter exposes `trySimple` to check which inputs can use the index.

## Implementation

[index.sqk](../../sqxml/index.sqk) imports the existing read-only byte lexer. Its second kernel validates root count, tag matching, depth, surrounding whitespace and small attribute sets. Namespaces and wide attribute sets get an additional Squirrel pass before returning, so unvisited branches cannot hide malformed XML.

The per-document index uses a 64-bit word per text node, two per element, two per attribute and one child offset per non-root node, plus spare capacity. A final linear pass gives each parent a contiguous range of child offsets. Scratch buffers are shared only during synchronous parsing. The document owns its index. If the requested tape capacity exceeds sqgi's 1,048,576-word limit or a batch exceeds the validation work budget, the general grammar builds an eager tree.

## Reading the catalog

Lazy mode won when reading up to half the 3,000 entries in this fixture. By 75%, eager mode was faster in all four runs. The crossover depends on the tree shape and access pattern.

[The benchmark](bench.nut) measures median elapsed milliseconds including a fresh parse for every trial. The last-item workload reads the last item’s attributes and follows its first-child path to the name text. The percentage rows fully traverse the first fraction of entries. A full walk sums lengths of element names, attribute names and values, and text throughout the tree. Each run used the installed sqgi 0.3.2, four warmups and 15 timed pairs with alternating order. These are separate runs from the [Node.js comparisons](../../README.md#benchmarks-against-nodejs).

### Intel Core i7-12700, CPU 14

| Read | Eager off | Eager on | Lazy off | Lazy on |
| --- | ---: | ---: | ---: | ---: |
| Last item | 14.048 | 14.011 | 0.949 | 1.008 |
| First 10% | 15.562 | 14.294 | 3.291 | 3.512 |
| First 25% | 16.222 | 14.862 | 6.687 | 7.380 |
| First 50% | 17.019 | 15.855 | 12.328 | 13.713 |
| First 75% | 16.815 | 16.073 | 17.579 | 19.397 |
| First 90% | 17.402 | 16.072 | 21.217 | 22.736 |
| Full walk | 19.492 | 17.641 | 23.625 | 26.046 |

Raw samples for all six fixtures in microseconds with [JIT off](results/x86_64-0.txt) and [JIT on](results/x86_64-1.txt).

### Orange Pi 5 Pro, CPU 6

| Read | Eager off | Eager on | Lazy off | Lazy on |
| --- | ---: | ---: | ---: | ---: |
| Last item | 45.160 | 46.689 | 3.037 | 3.068 |
| First 10% | 46.211 | 48.548 | 9.812 | 11.740 |
| First 25% | 48.615 | 49.555 | 20.143 | 24.040 |
| First 50% | 49.838 | 51.247 | 36.709 | 44.166 |
| First 75% | 52.337 | 53.861 | 53.951 | 64.889 |
| First 90% | 54.830 | 55.723 | 64.452 | 77.482 |
| Full walk | 54.445 | 57.705 | 70.459 | 85.715 |

Raw samples for all six fixtures in microseconds with [JIT off](results/aarch64-0.txt) and [JIT on](results/aarch64-1.txt).

## Reproduce

Run from the repository root. Node.js generates the fixtures. Omit CPU to use the normal scheduler.

```sh
experiments/llvm/sqgi.sh experiments/lazy/verify.nut
SQXML_TEST_LARGE=1 experiments/llvm/sqgi.sh experiments/lazy/verify.nut /tmp/sqxml-tests/xmlconf
CPU=6 SAVE=/tmp/lazy-results.txt experiments/lazy/run.sh
SQGI_JIT=1 CPU=6 experiments/lazy/run.sh
awk -f experiments/lazy/report.awk /tmp/lazy-results.txt
```

The second command uses the optional [W3C corpus](../../README.md#w3c-conformance-tests). The [verification suite](verify.nut) checks sparse indexing, identity, retained views, deep nesting, mutation, malformed unvisited branches and full-tree equivalence with the general grammar.
