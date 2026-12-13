// Run with experiments/llvm/sqgi.sh, optionally passing the W3C xmlconf directory.
assert(getenv("SQGI_JIT")=="0" || getenv("SQGI_JIT")=="1")
local fast = dofile("experiments/llvm/accelerated.nut")
local ref = dofile("sqxml.nut")
dofile("tests/unit.nut")(fast)

local equal
equal = function(a,b) {
    if (typeof a != typeof b) return false
    if (typeof a != "table" && typeof a != "array") return a == b
    foreach (k,v in a) if (!(k in b) || !equal(v,b[k])) return false
    foreach (k,v in b) if (!(k in a)) return false
    return true
}

local compared = 0, hits = 0
local function compare(s, mustHit = false) {
    compared++
    local actual = fast.trySimple(s)
    if (actual == null) {
        if (mustHit) throw "Unexpected fallback on "+escape(s.slice(0,min(80,s.len())))
        return
    }
    hits++
    // Any unsupported or malformed input that slipped through will either
    // throw here or fail the full recursive comparison, including metadata.
    // Force the general grammar through a nondefault DTD setting. Direct
    // scanner inputs have no DTD, so this does not change their semantics.
    local expected = ref.parse(s,{maxModelDepth=65})
    if (!equal(expected,actual)) throw "Different tree on "+escape(s.slice(0,min(80,s.len())))
}

local inputs = [
    "<a xmlns='u'><p:x p:attr='1' xmlns:p='q' xml:lang='en'/><b xmlns=''/><c/></a>",
    "<p:a xmlns:p='a'><p:b xmlns:p='b'/><p:c a='x' p:a='y'/></p:a>",
    "<a x='&amp;lt;&amp;' y='&gt;&amp;'>abc &amp;amp; &quot; &amp;</a>",
    "<?xml version='1.0' encoding='utf-8' standalone='yes'?>\r\n<r>\r\n</r>",
    "<a/>", " \n<r x = '' y=\"v\">🍎 &amp;lt; &apos;&quot;&lt;&gt;<a /> x</r>\t",
    "<root><entry a='x&amp;y' len='1'/>\n<t a.b = 'αβ'>Café</t></root>",
    "<r>\t\n\x7f\xc2\x80\xe0\xa0\x80\xef\xbf\xbd\xf4\x8f\xbf\xbf</r>"
]
foreach (s in inputs) {
    compare(s,true)
    for (local i=0; i<s.len(); i++) {
        compare(s.slice(0,i))
        compare(s.slice(0,i)+s.slice(i+1))
        foreach (c in "<>/=!?&: \"'\r\n\x00\x01\x80\xff")
            compare(s.slice(0,i)+c.tochar()+s.slice(i+1))
    }
}
for (local i=0; i<256; i++) {
    compare("<r>"+i.tochar()+"</r>")
    compare("<r a='"+i.tochar()+"'/>")
}
foreach (n in [29,30,31,1023,1024,1025,65535,65536,65537,989999,990000,990001,1048577,3000000])
    compare("<r>"+"x".repeat(n-7)+"</r>",true)
// Move the token-buffer boundary across start tag, key, value and '/>'.
for (local i=8186; i<=8191; i++) {
    compare("<r>"+"<x/>".repeat(i)+"<a id='ok' other='&amp;'/><b>tail</b></r>",true)
}
// A single text or attribute span can cross multiple scan calls.
local pad = "x".repeat(989990)
compare("<r a='"+pad+"🙂&amp;"+pad+"'>ok</r>",true)
compare("<r>"+pad+"abcde🙂é&amp;"+pad+"world</r>",true)
compare("<r>"+pad+"<p:text xmlns:p='u'>test</p:text></r>",true)
for (local i=0; i<8; i++) {
    local prefix = "<r>"+"x".repeat(i+16)
    foreach (bad in ["\x00","\x01","\xff","]]>", "&missing;","\xed\xa0\x80"])
        assert(fast.trySimple(prefix+bad+"xyz</r>")==null)
    compare(prefix+"α&amp;β</r>",true)
}
// No shared mutable DOM state across siblings, parses or tape reuse.
local pair = fast.trySimple("<r><a k='1'/><a k='2'/></r>").root.children
pair[0].attributeNames.k.localName = "changed"
pair[0].children.append({})
assert(pair[1].attributeNames.k.localName=="k" && pair[1].children.len()==0)
compare("<r a='1'/>",true)
local attrs = []
for (local i=0; i<4096; i++) attrs.append(" a"+i+"='v'")
local start = "<r"+attrs.join("")
compare(start+"/>",true)
assert(fast.trySimple(start+" last='extra'/>")==null)
foreach (s in ["<x>".repeat(513)+"</x>".repeat(513), "<a x='1' x='2'/>",
    "<a xmlns:p=''/>","<p:a/>","<é/>","<x>]]></x>","<?xml version='1.1'?><r/>",
    "<a:b:c xmlns:a='u'/>","<x xmlns:p='u' xmlns:q='u' p:a='1' q:a='2'/>",
    "<?xml version='1.0' encoding='ASCII'?><r/>","<x a='a\tb'/>","<r>&#65;</r>","<r>&bogus;</r>","<x>\xed\xa0\x80</x>",
    "<r>"+"&amp;".repeat(100001)+"</r>", "<r>"+pad+"xxx]]></r>"])
    assert(fast.trySimple(s)==null)
// Exercise the maximum packed end offset and the public size check on demand.
if (getenv("SQXML_TEST_LARGE") == "1") {
    local limit = 67108864
    local data = "<r>"+"x".repeat(limit-7)+"</r>"
    local doc = fast.trySimple(data)
    assert(doc != null && doc.root.children.len()==1 && doc.root.children[0].value.len()==limit-7)
    local over = data+" "
    assert(fast.trySimple(over)==null)
    local reason = null
    try { fast.parse(over) } catch (e) { reason = e }
    assert(typeof reason=="string" && reason.contains("size limit"))
    print("64 MiB boundary checks passed\n")
}
print(compared+" generated comparisons, "+hits+" accelerated documents\n")

if (vargv.len()) {
    // The official runner supplies non-default options, so its public calls
    // delegate. Also test the fast path separately on every raw fixture.
    local G = import("GLib"), driver = G.file_get_contents("tests/conformance.nut")
    local marker = "local xml = dofile(\"sqxml.nut\")"
    assert(driver.contains(marker))
    local wrapper = clone fast
    wrapper.parse = function(data,options) {
        if (!("validate" in options) || !options.validate) compare(data)
        return fast.parse(data,options)
    }
    compared=0
    hits=0
    compilestring(driver.replace(marker,"local xml = vargv[1]"),"conformance")(vargv[0],wrapper)
    print(compared+" corpus inputs including manifest, "+hits+" accelerated documents\n")
}
