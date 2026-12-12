// Measure parsing and DOM construction only. Generate inputs outside the timer.
local xml = dofile("sqxml.nut")
local count = vargv.len() ? vargv[0].tointeger() : 5
assert(count > 0)
local inputs = {
    elements = "<r>" + "<i/>".repeat(10000) + "</r>",
    records = "<r>" + "<item id='42' class='sample'>hello &amp; welcome</item>".repeat(5000) + "</r>",
    text = "<r>" + "The quick brown fox jumps over the lazy dog. ".repeat(16000) + "</r>",
    unicode = "<r>" + "文書🌍 Grüße ".repeat(10000) + "</r>"
}
foreach (label, data in inputs) {
    local size = xml.parse(data).root.children.len()
    local samples = []
    for (local i = 0; i < count; i++) {
        collectgarbage()
        local start = clock()
        local doc = xml.parse(data)
        samples.append(clock()-start)
        assert(doc.root.children.len() == size)
    }
    samples.sort()
    local t = samples[count/2]
    print(format("%-10s %7d bytes  %9.3f ms  %7.2f MiB/s\n",label,data.len(),1000*t,data.len()/(1048576.0*t)))
}
