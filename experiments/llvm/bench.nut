// Times in microseconds. The independent tree traversal is outside timing.
assert(getenv("SQGI_JIT")=="0" || getenv("SQGI_JIT")=="1")
print("# SQGI_JIT="+getenv("SQGI_JIT")+", borrowed u8[] input\n")
local G = import("GLib")
local dir = vargv[0], samples = vargv[1].tointeger()
local before = G.get_monotonic_time()
local eager = dofile("experiments/llvm/accelerated.nut")
local xml = import("sqxml.nut")
local options = [{}, {dom="lazy"}]
local ready = G.get_monotonic_time()
print("# sqxml with both DOMs and LLVM "+(ready-before)+" us\n")

local function digest(doc) {
    local hash = 2166136261
    local function field(s) {
        foreach (c in s) hash = ((hash ^ c) * 16777619) & 4294967295
        hash = (hash * 16777619) & 4294967295
    }
    local visit
    visit = function(node) {
        if (node.kind == "text") {
            field("T")
            field(node.value)
            return
        }
        assert(node.kind == "element")
        field("E")
        field(node.name)
        local keys = []
        foreach (k,_ in node.attributes) keys.append(k)
        keys.sort()
        foreach (k in keys) {
            field("A")
            field(k)
            field(node.attributes[k])
        }
        foreach (child in node.children) visit(child)
        field("/")
    }
    visit(doc.root)
    return hash
}

foreach (name in G.file_get_contents(dir+"/fixtures").split("\n")) {
    local s = G.file_get_contents(dir+"/"+name+".xml")
    assert(eager.trySimple(s)!=null)
    local times = [[],[]], labels = ["sqxml-eager","sqxml-lazy"]
    local hash = digest(xml.parse(s)), indexed = xml.parse(s,options[1])
    assert(xml.isLazy(indexed) && digest(indexed) == hash)
    indexed = null
    // Alternate order within each pair. Dispose of each tree outside timing.
    for (local i=0; i<samples+4; i++) {
        foreach (index in (i%2 ? [1,0] : [0,1])) {
            local opts = options[index]
            local start = G.get_monotonic_time()
            local doc = xml.parse(s,opts)
            local elapsed = G.get_monotonic_time()-start
            assert(doc.root != null)
            if (i>=4) times[index].append(elapsed)
            doc = null
        }
    }
    foreach (index, label in labels)
        print([label,name,s.len(),hash,"kernel",times[index].join(" ")].join(" ")+"\n")
    local scan = []
    for (local i=0; i<samples; i++) {
        local t = G.get_monotonic_time()
        local count = eager.scan(s)
        scan.append(G.get_monotonic_time()-t)
        assert(count>0)
    }
    print("# scan "+name+" "+scan.join(" ")+"\n")
    collectgarbage()
}
