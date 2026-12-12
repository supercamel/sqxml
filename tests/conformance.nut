// Usage: sqgi tests/conformance.nut /path/to/xmlconf
local xml = dofile("sqxml.nut")
local G = import("GLib")
local root = G.canonicalize_filename(vargv[0], null) + "/"
local function read(path) {
    if (!G.canonicalize_filename(path,null).starts_with(root)) throw "fixture outside test suite"
    return G.file_get_contents(path)
}
local function resolve(id, pub, origin) {
    local path = G.canonicalize_filename(id, G.path_get_dirname(origin))
    return { bytes = read(path), uri = path }
}

local function decode(enc, bytes) {
    if (["EUC-JP","SHIFT_JIS","ISO-2022-JP"].contains(enc)) return G.convert(bytes,"UTF-8",enc)
    return null
}

local suite = root + "xmlconf.xml"
local tests = xml.parse(read(suite), {resolve = resolve, baseURI = suite})
local canonical = dofile("tests/canonical.nut")
local outputs = 0, optional = 0, rejected = 0
local cases = 0, failed = 0, checks = 0, skipped = 0
local visit
visit = function(node, dir) {
    if (node.kind != "element") return
    local a = node.attributes
    if ("xml:base" in a) dir += a["xml:base"]
    if (node.name != "TEST") {
        foreach (child in node.children) visit(child,dir)
        return
    }
    local edition = ("VERSION" in a && a.VERSION == "1.1") ? "2" : "5"
    if ("EDITION" in a && !a.EDITION.contains(edition)) {
        skipped++
        return
    }
    // The release's xmlconf.xml has an incorrect xml:base for eduni/misc.
    local path = (dir + a.URI).replace("/eduni/namespaces/misc/", "/eduni/misc/")
    local data = read(path)
    if (a.TYPE == "error") optional++
    else cases++
    foreach (validation in [false,true]) {
        local expected = a.TYPE == "valid" || (!validation && a.TYPE == "invalid")
        local opts = { resolve = resolve, decode = decode, baseURI = path, validate = validation, namespaces = a.NAMESPACE != "no" }
        local reason = null, parsed = null
        try { parsed = xml.parse(data,opts) } catch (e) { reason = e }
        if (a.TYPE == "error") {
            // Optional errors have no required disposition. Still catch VM errors.
            if (reason != null) {
                if (!reason.starts_with("XML")) throw reason
                rejected++
            }
            continue
        }
        if (!validation && parsed != null && "OUTPUT" in a) {
            local want = read(dir + a.OUTPUT), got = canonical(parsed)
            outputs++
            if (want != got) {
                failed++
                local i = 0
                while (i < want.len() && i < got.len() && want[i] == got[i]) i++
                print("output " + a.ID + " " + i + " expected " + escape(want.slice(i,i+45 < want.len()?i+45:want.len())) +
                    " got " + escape(got.slice(i,i+45 < got.len()?i+45:got.len())) + "\n")
            }
        }
        checks++
        if (expected != (reason == null) || (reason != null && !reason.starts_with("XML"))) {
            failed++
            print(a.TYPE + " " + (validation ? "V " : "P ") + a.ID + " " + path.slice(root.len()) +
                " " + (reason == null ? "accepted" : reason.replace(root,"")) + "\n")
        }
    }
}
visit(tests.root,root)
print(format("%d optional error cases, %d/%d runs rejected\n",optional,rejected,optional*2))
print(outputs + " output comparisons\n")
print(format("%d cases, %d checks, %d skipped, %d failed\n",cases,checks,skipped,failed))
assert(cases == 2240 && checks == 4480 && outputs == 424 && failed == 0)
