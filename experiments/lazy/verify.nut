assert(getenv("SQGI_JIT")=="0" || getenv("SQGI_JIT")=="1")
local lazy = dofile("experiments/lazy/lazy.nut")
local G = import("GLib")

// Reuse the eager adapter's unit, differential, limit and optional W3C tests.
// Leave parse() lazy for public API tests. Expand only trySimple() results
// before the existing deep comparison (which checks concrete array types).
local driver = G.file_get_contents("experiments/llvm/verify.nut")
local marker = "local fast = dofile(\"experiments/llvm/accelerated.nut\")"
assert(driver.contains(marker))
local adapter = clone lazy
adapter.trySimple = function(s) {
    local doc = lazy.trySimple(s)
    return doc==null ? null : lazy.materialize(doc)
}
local verify = compilestring(driver.replace(marker,"local fast = vargv.pop()"),"llvm/verify.nut")
if (vargv.len()) verify(vargv[0],adapter)
else verify(adapter)

// Sparse reads must build only the requested branches, including when
// visiting the tail of a large collection first.
local doc = lazy.trySimple("<r>"+"<a><i/>t</a>".repeat(50000)+"<z k='last'/></r>")
local kids = doc.root.children
assert(kids.len()==50001 && kids._cache.len()==0)
assert(kids[50000].attributes.k=="last" && kids._cache.len()==1)
local mid = kids[25000]
assert(mid.children._cache.len()==0 && mid.children[1].value=="t")
assert(mid==kids[25000] && kids._cache.len()==2 && mid.children._cache.len()==1)
foreach (i in [-1,50001,0.5,"missing"]) {
    local failed = false
    try { local ignored = kids[i] } catch (e) { failed = true }
    assert(failed)
}
doc = kids = null
collectgarbage()
assert(mid.children[0].name=="i")

// Access older documents out of order after reusing both scratch buffers.
local keep = lazy.trySimple("<r xmlns:p='old'><p:a><p:b p:id='2'/></p:a><p:c/></r>").root.children
for (local i=0; i<10; i++) {
    local next = lazy.trySimple("<r xmlns:p='new'>"+"<p:x/>".repeat(8193)+"</r>")
    assert(next.root.children[8192].namespaceURI=="new")
}
collectgarbage()
assert(keep[1].namespaceURI=="old" && keep[0].children[0].attributeNames["p:id"].namespaceURI=="old")

// Mixing cached and uncached siblings must preserve identity, edits and order.
local d = lazy.parse("<r><a/>a<b k='v'/>b<c/>c</r>")
local b = d.root.children[2]
b.attributes.k = "edited"
local names = []
foreach (i,child in d.root.children) {
    assert(i==names.len())
    names.append(child.kind=="text" ? child.value : child.name)
}
assert(names.join("")=="aabbcc" && lazy.text(d)=="abc")
assert(lazy.materialize(d)==d && lazy.materialize(d)==d)
assert(typeof d.root.children=="array" && d.root.children[2]==b)
assert(b.attributes.k=="edited" && d.children[0]==d.root)
d.root.children.append({kind="text",value="!"})
assert(lazy.text(d)=="abc!")

// Depth just inside the limit, keeping unvisited siblings on every frame.
local deep = lazy.trySimple("<a>".repeat(512)+"v"+"</a><x/>".repeat(511)+"</a>")
assert(lazy.text(deep)=="v")
local wide = ""
for (local i=0; i<32; i++) wide += " a"+i+"='1'"
assert(lazy.trySimple("<r><e"+wide+"/></r>").root.children[0].attributes.len()==32)
foreach (bad in [
    "<r><ok/><bad"+wide+" a30='2'/></r>",
    "<r><ok/><e xmlns='http://www.w3.org/XML/1998/namespace'/></r>",
    "<r><ok/><e xmlns:p='u' xmlns:q='u' q:x='1' p:x='2'/></r>",
    "<r><e xmlns:p='u'/><p:bad/></r>",
    "<r>"+"<x/>".repeat(8192)+"<bad></wrong></r>",
    "<r><ok/>"+"<a>".repeat(512)+"</a>".repeat(512)+"</r>",
    "<r/>tail"," <r/> <extra/>","<r><ok/>\xff</r>"
]) {
    assert(lazy.trySimple(bad)==null)
    local rejected = false
    try { lazy.parse(bad) } catch (e) { rejected = true }
    assert(rejected)
}
assert(lazy.trySimple("<r><!--comment--></r>")==null)
assert(lazy.parse("<r><!--comment--></r>").root.children[0].kind=="comment")
assert(typeof lazy.parse("<r><e/></r>",{maxDepth=2}).root.children=="array")
print("Lazy indexing, retained views, mutation, eager validation and fallback passed\n")
