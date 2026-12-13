// Derive the denominator independently from the VM's compiled line instructions.
// sqgi 0.3.2, Squirrel 3 closure format. Refuse incompatible streams.
local G = import("GLib")
local path = vargv.len() ? vargv[0] : "sqxml.nut"
local lines = G.file_get_contents(path).split("\n")
local code = {}, hit = {}, functions = 0, calls = {}
enabledebuginfo(true)
local module = loadfile(path)
local dir = G.dir_make_tmp("sqxml-XXXXXX")
local tmp = dir + "/lines.cnut"
writeclosuretofile(tmp, module)
local f = file(tmp,"rb")
remove(tmp)
G.rmdir(dir)
local function skip(n) { f.seek(n,'c') }
local function tag() { assert(f.readn('i') == 0x50415254) }
local function object() {
    local t = f.readn('i') & 255
    if (t == 16) skip(f.readn('l'))
    else if (t != 1) {
        assert(t == 2 || t == 4 || t == 8)
        skip(t == 4 ? _floatsize_ : _intsize_)
    }
}
local prototype
prototype = function() {
    functions++
    tag()
    object()
    object()
    tag()
    local count = []
    for (local i=0; i<8; i++) count.append(f.readn('l'))
    for (local j=0; j<4; j++) {
        tag()
        for (local i=0; i<count[j]; i++) {
            if (j == 2) skip(_intsize_)
            object()
            if (j == 2) object()
            if (j == 3) skip(3*_intsize_)
        }
    }
    tag()
    skip(2 * count[4] * _intsize_)
    tag()
    skip(count[5] * _intsize_)
    tag()
    for (local i=0; i<count[6]; i++) {
        local line = f.readn('i'), op = f.readn('b')
        skip(3)
        // Squirrel also emits synthetic returns on closing braces and EOF.
        if (op == 0 && line <= lines.len() && lines[line-1].strip() != "}" && lines[line-1].strip() != "")
            code[line] <- true
    }
    tag()
    for (local i=0; i<count[7]; i++) prototype()
    skip(2*_intsize_ + 1)
}
assert(f.readn('w') == 0xfafa && f.readn('i') == 0x53514952)
assert(f.readn('i') == 1 && f.readn('i') == _intsize_ && f.readn('i') == _floatsize_)
prototype()
assert(f.tell() == f.len()-4)
f.close()
local run = dofile("tests/unit.nut")
setdebughook(function(event, src, line, fn) {
    if (event == 'l' && src == path) hit[line] <- true
    if (event == 'c' && src == path) calls[line] <- true
})
local xml = path == "sqxml.nut" ? module() : dofile("sqxml.nut")
if (path == "sqxml.nut") run(xml)
dofile("tests/dom.nut")(xml)
setdebughook(null)
local missed = []
foreach (line,_ in code) if (!(line in hit)) missed.append(line)
missed.sort()
foreach (line in missed) print(format("%4d  %s\n",line,lines[line-1]))
print(format("VM line coverage %d/%d (%.2f%%)\n",code.len()-missed.len(),code.len(),
    100.0 * (code.len()-missed.len()) / code.len()))
print(format("VM function coverage %d/%d (%.2f%%)\n",calls.len(),functions,100.0*calls.len()/functions))
assert(calls.len() == functions)
assert(code.len() && !missed.len())
