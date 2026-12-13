assert(getenv("SQGI_JIT")=="0" || getenv("SQGI_JIT")=="1")
local G = import("GLib")
local dir = vargv[0], samples = vargv[1].tointeger()
local eager = dofile("experiments/llvm/accelerated.nut")
local lazy = dofile("experiments/lazy/lazy.nut")

// Touch a single path. For the catalog, read the final item's id and name.
local function select(root) {
    local node = root.children[root.children.len()-1], total = 0
    while (node.kind=="element") {
        total += node.name.len()
        foreach (key,value in node.attributes) total += key.len()+value.len()
        if (!node.children.len()) return total
        node = node.children[0]
    }
    return total+node.value.len()
}

local walk
walk = function(node) {
    if (node.kind=="text") return node.value.len()
    local total = node.name.len()
    foreach (key,value in node.attributes) total += key.len()+value.len()
    foreach (child in node.children) total += walk(child)
    return total
}

// Outside timing, compare every value, including namespace metadata.
local check
check = function(a,b) {
    if (typeof a=="array") {
        assert(a.len()==b.len())
        foreach (i,v in a) check(v,b[i])
    } else if (typeof a=="table") {
        assert(a.len()==b.len())
        foreach (k,v in a) check(v,b[k])
    } else assert(a==b)
}

local function median(values) {
    local sorted = clone values
    sorted.sort()
    return sorted[sorted.len()/2]
}

local function prefix(percent) {
    return function(root) {
        local n = root.children.len()*percent/100, total = 0
        for (local i=0; i<n; i++) total += walk(root.children[i])
        return total
    }
}

local tasks = {parse=null,select=select,walk=walk}
foreach (p in [10,25,50,75,90]) tasks["rows"+p] <- prefix(p)
print("# "+samples+" trials after 4 warmups, SQGI_JIT="+getenv("SQGI_JIT")+", microseconds\n")
print("# fixture workload parser median_wall median_cpu wall_samples cpu_samples\n")
foreach (name in G.file_get_contents(dir+"/fixtures").split("\n")) {
    local s = G.file_get_contents(dir+"/"+name+".xml")
    local expected = eager.trySimple(s), actual = lazy.trySimple(s)
    assert(expected!=null && actual!=null)
    check(expected.root,actual.root)
    local order = ["parse","select","walk"]
    if (name=="catalog") foreach (p in [10,25,50,75,90]) order.append("rows"+p)
    local results = {parse=0}
    foreach (task in order) if (tasks[task]!=null) results[task] <- tasks[task](expected.root)
    expected = actual = null
    collectgarbage()
    print("# "+name+" "+s.len()+" bytes, matched\n")
    foreach (task in order) {
        local read = tasks[task]
        local engines = [eager,lazy], times = [[],[]], cpu = [[],[]]
        for (local i=0; i<samples+4; i++) {
            foreach (j in (i%2 ? [1,0] : [0,1])) {
                local parser = engines[j]
                local t = G.get_monotonic_time(), c = clock()
                local doc = parser.parse(s)
                local result = read==null ? 0 : read(doc.root)
                local spent = ((clock()-c)*1000000+0.5).tointeger()
                local elapsed = G.get_monotonic_time()-t
                assert(doc.root!=null && result==results[task])
                if (i>=4) {
                    times[j].append(elapsed)
                    cpu[j].append(spent)
                }
                doc = null
            }
        }
        foreach (j,label in ["eager","lazy"])
            print([name,task,label,median(times[j]),median(cpu[j]),times[j].join(","),cpu[j].join(",")].join(" ")+"\n")
    }
}
