// sqxml | XML 1.0 fifth edition and XML 1.1 second edition.
// All offsets are byte offsets into the current normalized UTF-8 entity.
if (!("kernel" in sqgi) || !sqgi.kernel.available || sqgi.kernel.backend != "llvm") throw "XML: sqxml requires sqgi with LLVM typed kernels and read-only u8[] support"
// Resolve adjacent files even when the application uses dofile from elsewhere.
local sourcePath = getstackinfos(1).src.replace("\\","/")
local slash = sourcePath.rfind("/")
local dom = import((slash == null ? "" : sourcePath.slice(0,slash+1)) + "sqxml/dom.nut")

local XML = "http://www.w3.org/XML/1998/namespace"
local XMLNS = "http://www.w3.org/2000/xmlns/"
// Indexed by the reason returned by lexer.sqk's validate kernel.
local characterErrors = [null, "invalid byte sequence", "invalid continuation byte",
    "invalid third byte", "invalid UTF-8 scalar", "invalid four-byte scalar",
    "invalid literal character", "restricted character", "NUL in input"]
local builtins = { amp = "&", lt = "<", gt = ">", apos = "'", quot = "\"" }
local whitespace = " \t\r\n"
local validVersion = regexp(@"1\.[0-9]+")
local encName = regexp(@"[a-zA-Z][a-zA-Z0-9._\-]*")
local pubChars = " \r\nabcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-'()+,./:=?;!*#@$_%"
local ascii = array(128, 0)
foreach (c in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_:") ascii[c] = 2
foreach (c in "0123456789.-") ascii[c] = 1

local function space(c) {
    return c == 32 || c == 9 || c == 10 || c == 13
}

local function legalReference(c, v11) {
    if (c <= 0 || c > 0x10ffff || (c >= 0xd800 && c <= 0xdfff) || c == 0xfffe || c == 0xffff)
        return false
    return v11 || c >= 32 || space(c)
}

local function utf8(c) {
    if (c < 128) return c.tochar()
    local tail = (128 | (c & 63)).tochar()
    if (c < 2048) return (192 | (c >> 6)).tochar() + tail
    tail = (128 | ((c >> 6) & 63)).tochar() + tail
    if (c < 65536) return (224 | (c >> 12)).tochar() + tail
    return (240 | (c >> 18)).tochar() + (128 | ((c >> 12) & 63)).tochar() + tail
}

// Decode a non-ASCII scalar after the caller has checked its width.
local function scalar(s, i) {
    local c = s[i], b = s[i+1] & 63
    if (c < 224) return ((c & 31) << 6) | b
    local d = s[i+2] & 63
    if (c < 240) return ((c & 15) << 12) | (b << 6) | d
    return ((c & 7) << 18) | (b << 12) | (d << 6) | (s[i+3] & 63)
}

local function nameStart(c) {
    return (c >= 0xc0 && c <= 0xd6) || (c >= 0xd8 && c <= 0xf6) ||
        (c >= 0xf8 && c <= 0x2ff) || (c >= 0x370 && c <= 0x37d) ||
        (c >= 0x37f && c <= 0x1fff) || c == 0x200c || c == 0x200d ||
        (c >= 0x2070 && c <= 0x218f) || (c >= 0x2c00 && c <= 0x2fef) ||
        (c >= 0x3001 && c <= 0xd7ff) || (c >= 0xf900 && c <= 0xfdcf) ||
        (c >= 0xfdf0 && c <= 0xfffd) || (c >= 0x10000 && c <= 0xeffff)
}

local function nameEnd(s, start, token = false) {
    local i = start, n = s.len(), need = token ? 1 : 2
    while (i < n) {
        local c = s[i]
        if (c < 128) {
            if (ascii[c] < need) break
            i++
        } else {
            // The declaration is scanned before the encoding is known.
            if (c < 194 || c > 244 || i + (c < 224 ? 2 : c < 240 ? 3 : 4) > n) break
            local cp = scalar(s, i)
            if (!nameStart(cp) && (need == 2 || !(cp == 183 || (cp >= 768 && cp <= 879) ||
                cp == 0x203f || cp == 0x2040))) break
            i += c < 224 ? 2 : c < 240 ? 3 : 4
        }
        need = 1
    }
    return i
}

local function tokens(value) {
    local out = []
    foreach (part in value.split(" ")) if (part != "") out.append(part)
    return out
}

local function numeric(ref, v11) {
    local hex = ref.len() > 1 && ref[1] == 'x'
    local i = hex ? 2 : 1, value = 0
    for (; i < ref.len(); i++) {
        local c = ref[i]
        if (c >= '0' && c <= '9') c -= '0'
        else if (hex && (c | 32) >= 'a' && (c | 32) <= 'f') c = (c | 32) - 87
        else return null
        value = value * (hex ? 16 : 10) + c
        if (value > 0x10ffff) return null
    }
    return legalReference(value, v11) ? utf8(value) : null
}

local function wide(s, start, width, little) {
    if ((s.len() - start) % width) throw "XML: truncated wide character"
    local parts = [], chunks = [], high = 0
    for (local i = start; i < s.len(); i += width) {
        local cp = 0
        for (local j = 0; j < width; j++)
            cp = (cp << 8) | s[i + (little ? width - j - 1 : j)]
        if (high) {
            if (cp < 0xdc00 || cp > 0xdfff) throw "XML: invalid surrogate pair"
            cp = 0x10000 + ((high - 0xd800) << 10) + cp - 0xdc00
            high = 0
        } else if (width == 2 && cp >= 0xd800 && cp <= 0xdbff) {
            high = cp
            continue
        }
        if (!legalReference(cp, true)) throw "XML: invalid wide character"
        parts.append(utf8(cp))
        if (parts.len() == 4096) {
            chunks.append(parts.join(""))
            parts.clear()
        }
    }
    if (high) throw "XML: truncated surrogate pair"
    chunks.append(parts.join(""))
    return chunks.join("")
}

local defaults = {
    dom = "eager",
    namespaces = true, validate = false, resolve = null, decode = null, baseURI = "", cancellable = null,
    maxDepth = 512, maxAttributes = 4096, maxNodes = 1000000,
    maxBytes = 67108864, maxExpansion = 8388608, maxReferences = 100000,
    maxEntityDepth = 32, maxModelDepth = 64, maxModelPositions = 2048
}

local Reader = class {
    opt = null
    doc = null
    s = null
    p = 0
    n = 0
    uri = ""
    v11 = false
    external = false
    active = null
    frameId = null
    expanded = 0
    references = 0

    // Custom grammar rules and limits require the general grammar.
    compatible = true
    constructor(options) {
        opt = clone defaults
        foreach (key, value in options) {
            if (!(key in opt)) throw "XML: unknown option " + key
            if (key == "dom") {
                if (value != "eager" && value != "lazy") throw "XML: expected dom = eager or lazy"
            } else if (key != "baseURI" && key != "cancellable" && key != "maxBytes" && value != defaults[key])
                compatible = false
            opt[key] = value
        }
        if (typeof opt.maxBytes != "integer" || opt.maxBytes < 0) throw "XML: invalid maxBytes"
        doc = { kind = "document", version = "1.0", encoding = null, standalone = null,
                doctype = null, root = null, children = [] }
        uri = opt.baseURI
        active = []
    }

    function fail(reason) {
        local line = 1, last = -1
        // Avoid allocating an array proportional to the number of lines.
        for (local i = s.find("\n"); i != null && i < p; i = s.find("\n", i+1)) {
            line++
            last = i
        }
        throw "XML " + uri + " " + line + ":" + (p-last) + ": " + reason
    }

    function peek() {
        return p < n ? s[p] : -1
    }

    function take(str) {
        local end = p + str.len()
        if (end > n || s.slice(p, end) != str) return false
        p = end
        return true
    }

    function expect(str) {
        if (!take(str)) fail("expected " + str)
    }

    function blanks(required = false) {
        local start = p
        while (p < n && space(s[p])) p++
        if (required && start == p) fail("expected whitespace")
        return p != start
    }

    function name(token = false) {
        local start = p
        p = nameEnd(s, p, token)
        if (start == p) fail("expected name")
        return s.slice(start, p)
    }

    function nc(value) {
        if (opt.namespaces && value.contains(":")) fail("colon in NCName")
        return value
    }

    function colon(value) {
        local i = value.find(":")
        if (i != null && (i == 0 || i+1 == value.len() || value.find(":", i+1) != null ||
            nameEnd(value, i+1) == i+1)) fail("invalid QName " + value)
        return i
    }

    function qualified() {
        local value = name()
        if (opt.namespaces) colon(value)
        return value
    }

    function until(delimiter) {
        local end = s.find(delimiter, p)
        if (end == null) fail("missing " + delimiter)
        local value = s.slice(p, end)
        p = end + delimiter.len()
        return value
    }

    function quoted() {
        local q = peek()
        if (q != 34 && q != 39) fail("expected quoted literal")
        p++
        return until(q.tochar())
    }

    function assignment() {
        blanks()
        expect("=")
        blanks()
        return quoted()
    }

    function declaration(text) {
        if (!s.starts_with("<?xml") || n < 6 || !space(s[5])) return null
        p = 5
        blanks()
        local field = name(), encoding = null
        if (field == "version") {
            local version = assignment()
            if (!validVersion.match(version) || (text && !v11 && version == "1.1")) fail("bad XML version")
            if (!text) {
                doc.version = version
                v11 = version == "1.1"
            }
            field = blanks() && peek() != '?' ? name() : null
        } else if (!text) fail("expected version")
        if (field == "encoding") {
            encoding = assignment()
            if (!encName.match(encoding)) fail("bad encoding name")
            field = blanks() && peek() != '?' ? name() : null
        } else if (text) fail("text declaration needs encoding")
        if (!text && field == "standalone") {
            local value = assignment()
            if (value != "yes" && value != "no") fail("bad standalone declaration")
            doc.standalone = value == "yes"
            blanks()
        } else if (field != null) fail("unexpected declaration field")
        expect("?>")
        return encoding
    }

    function checkChars(asciiOnly) {
        local i = 0
        while (i < n) {
            i = dom.validate(s,i,v11,asciiOnly)
            if (i < 0) {
                p = (-i) >> 4
                fail(characterErrors[(-i) & 15])
            }
        }
    }

    function source(bytes, text) {
        if (typeof bytes != "string" || bytes.len() > opt.maxBytes) throw "XML: input type or size limit"
        s = bytes
        local form = "UTF-8", bom = false
        if (s.starts_with("\xef\xbb\xbf")) {
            s = s.slice(3)
            bom = true
        } else if (s.len() >= 2 && (s[0] == 0 || s[1] == 0 || s[0] >= 254)) {
            local little = s[0] == 255 || s[0] == '<'
            local width = s.len() >= 4 && (little ? s[2] == 0 && s[3] == 0 : s[0] == 0 && s[1] == 0) ? 4 : 2
            local pos = little ? 0 : width - 2
            bom = s[pos] == (little ? 255 : 254) && s[pos+1] == (little ? 254 : 255)
            form = (width == 2 ? "UTF-16" : "UTF-32") + (little ? "LE" : "BE")
            s = wide(s, bom ? width : 0, width, little)
        }
        p = 0
        n = s.len()
        local enc = declaration(text)
        if (!text) doc.encoding = enc
        enc = enc == null ? null : enc.toupper()
        if (form != "UTF-8") {
            if (enc != form && !(bom && (enc == null || enc == form.slice(0,6)))) fail("wrong wide encoding")
        } else if (!bom && enc == "ISO-8859-1") {
            local chunks = []
            for (local i = 0; i < n; i += 4096) {
                local chars = []
                foreach (c in s.slice(i, min(i+4096,n))) chars.append(utf8(c))
                chunks.append(chars.join(""))
            }
            s = chunks.join("")
        } else if (enc != null && enc != form && (bom || (enc != "US-ASCII" && enc != "ASCII"))) {
            if (bom || opt.decode == null || enc.starts_with("UTF-16") || enc.starts_with("UTF-32"))
                fail("unsupported or conflicting encoding")
            // Other ASCII-compatible encodings are explicitly selected by the caller.
            local decoded = opt.decode(enc, s)
            if (typeof decoded != "string" || decoded.len() > opt.maxBytes || !decoded.starts_with(s.slice(0,p)))
                fail("cannot decode " + enc)
            s = decoded
        }
        if (s.contains("\r")) {
            if (p) p = s.slice(0,p).replace("\r\n","\n").len()
            if (v11) s = s.replace("\r\xc2\x85","\n")
            s = s.replace("\r\n","\n").replace("\r","\n")
        }
        if (v11 && (s.contains("\xc2\x85") || s.contains("\xe2\x80\xa8")))
            s = s.replace("\xc2\x85", "\n").replace("\xe2\x80\xa8", "\n")
        n = s.len()
        // A successful scan already validates every byte of the XML body.
        // Declaration parsing above is shared with the general grammar.
        if (!text && compatible && doc.version == "1.0" && (enc == null || enc == "UTF-8") &&
            n <= 67108864 && p < n) {
            local root = dom.build(s,p,opt.dom)
            if (root != null) {
                doc.root = root
                doc.children.append(root)
                return true
            }
        }
        checkChars(enc == "US-ASCII" || enc == "ASCII")
        if (text) {
            s = s.slice(p)
            n = s.len()
            p = 0
        }
    }

    function comment() {
        local value = until("--")
        expect(">")
        return { kind = "comment", value = value }
    }

    function pi() {
        local target = nc(name())
        if (target.tolower() == "xml") fail("reserved PI target")
        if (!blanks() && peek() != '?') fail("expected PI separator")
        return { kind = "pi", target = target, value = until("?>") }
    }

    function charge(bytes) {
        expanded += bytes
        if (expanded > opt.maxExpansion) fail("entity expansion limit")
    }

    function countRef() {
        if (++references > opt.maxReferences) fail("reference limit")
    }

    function enter(key, ent, parameter) {
        if (active.len() >= opt.maxEntityDepth || active.contains(key)) fail("recursive or deep entity " + key)
        active.append(key)
        local saved = [s, p, uri, external, frameId]
        frameId = {}
        if (ent.systemId != null) {
            if (opt.resolve == null) fail("external resolution disabled")
            local data = opt.resolve(ent.systemId, ent.publicId, ent.baseURI)
            uri = ent.systemId
            if (typeof data == "table") {
                uri = data.uri
                data = data.bytes
            }
            if (typeof data != "string") fail("unresolved " + uri)
            charge(data.len())
            source(data, true)
        } else {
            s = ent.value
            n = s.len()
            p = 0
            charge(n)
        }
        if (parameter) external = true
        return saved
    }

    function leave(saved) {
        s = saved[0]
        p = saved[1]
        uri = saved[2]
        external = saved[3]
        frameId = saved[4]
        n = s.len()
        active.pop()
    }
}

local attributeTypes = ["CDATA","ID","IDREF","IDREFS","ENTITY","ENTITIES","NMTOKEN","NMTOKENS","NOTATION"]
local Grammar = class extends Reader {
    dtd = null
    ids = null
    idrefs = null
    validating = false
    usedPE = false
    peFrames = null
    states = null

    function refValue(ref) {
        countRef()
        if (ref in builtins) return builtins[ref]
        if (ref.len() && ref[0] == '#') {
            local value = numeric(ref, v11)
            if (value == null) fail("bad character reference")
            return value
        }
        if (!ref.len() || nameEnd(ref, 0) != ref.len()) fail("bad entity reference")
        nc(ref)
        return null
    }

    function general(key) {
        if (dtd == null || !(key in dtd.entities)) fail("unknown entity " + key)
        local ent = dtd.entities[key]
        if (ent.notation != null) fail("unparsed entity in text")
        if (doc.standalone && ent.external) fail("external declaration in standalone document")
        return ent
    }

    function attribute(raw) {
        if (raw.contains("<")) fail("markup in attribute")
        raw = raw.replace("\t"," ").replace("\n"," ").replace("\r"," ")
        local i = raw.find("&")
        if (i == null) return raw
        local out = [], start = 0
        while (i != null) {
            out.append(raw.slice(start,i))
            local end = raw.find(";", i+1)
            if (end == null) fail("unterminated reference")
            local key = raw.slice(i+1,end), value = refValue(key)
            if (value == null) {
                local ent = general(key)
                if (ent.systemId != null) fail("external entity in attribute")
                local saved = enter("&" + key, ent, false)
                value = attribute(s)
                leave(saved)
            }
            out.append(value)
            start = end+1
            i = raw.find("&",start)
        }
        out.append(raw.slice(start))
        return out.join("")
    }

    function parameter() {
        usedPE = true
        expect("%")
        local key = nc(name())
        expect(";")
        countRef()
        if (!(key in dtd.parameters)) fail("unknown parameter entity " + key)
        return enter("%" + key, dtd.parameters[key], true)
    }

    // A PE between tokens contributes one separating space at each boundary.
    function gap(required = false) {
        local found = blanks()
        while (true) {
            if (p == n && peFrames.len()) {
                leave(peFrames.pop())
            } else if (peek() == '%' && p+1 < n && !space(s[p+1])) {
                if (!external) fail("parameter reference inside internal declaration")
                peFrames.append(parameter())
            } else break
            found = true
            blanks()
        }
        if (required && !found) fail("expected DTD separator")
        return found
    }

    function entityValue(q) {
        local out = [], start = p
        while (p < n && s[p] != q) {
            local c = s[p]
            if (c == '%') {
                if (!external) fail("parameter reference in internal entity value")
                out.append(s.slice(start,p))
                local saved = parameter()
                out.append(entityValue(-1))
                leave(saved)
                start = p
            } else if (c == '&') {
                out.append(s.slice(start,p))
                p++
                local key = until(";"), value = refValue(key)
                if (key[0] != '#') {
                    value = "&" + key + ";"
                }
                out.append(value)
                start = p
            } else p++
        }
        out.append(s.slice(start,p))
        if (q != -1) {
            if (p == n) fail("unterminated entity value")
            p++
        }
        return out.join("")
    }

    function identifiers(ent, notation = false) {
        if (take("PUBLIC")) {
            gap(true)
            local id = quoted()
            foreach (c in id) if (!pubChars.contains(c.tochar())) fail("invalid public identifier")
            ent.publicId = tokens(id.replace("\n"," ")).join(" ")
            local sep = gap()
            if (notation && peek() != 34 && peek() != 39) return
            if (!sep) fail("expected system identifier separator")
        } else {
            expect("SYSTEM")
            gap(true)
        }
        ent.systemId = quoted()
        if (ent.systemId.contains("#")) fail("fragment in system identifier")
    }

    function entityDecl() {
        gap(true)
        local param = take("%")
        if (param) gap(true)
        local key = nc(name())
        gap(true)
        local ent = { name = key, value = null, publicId = null, systemId = null, baseURI = uri,
                      external = external, notation = null }
        if (peek() == 34 || peek() == 39) {
            local q = s[p++]
            ent.value = entityValue(q)
        } else {
            identifiers(ent)
            if (gap() && !param && take("NDATA")) {
                gap(true)
                ent.notation = nc(name())
            }
        }
        local table = param ? dtd.parameters : dtd.entities
        if (!param && key in builtins) {
            local v = ent.value
            if (v != null && v.starts_with("&#") && v.ends_with(";"))
                v = numeric(v.slice(1,-1), v11)
            else if (key == "lt" || key == "amp") fail("unsafe predefined entity")
            if (v != builtins[key]) fail("wrong predefined entity value")
        }
        if (!(key in table)) table[key] <- ent
    }

    function notationDecl() {
        gap(true)
        local key = nc(name())
        gap(true)
        local ent = { name = key, publicId = null, systemId = null, baseURI = uri }
        identifiers(ent, true)
        if (validating && key in dtd.notations) fail("duplicate notation")
        dtd.notations[key] <- ent
    }

    function attrDecl() {
        gap(true)
        local tag = qualified()
        if (!(tag in dtd.attributes)) dtd.attributes[tag] <- {}
        local list = dtd.attributes[tag]
        while (gap() && peek() != '>') {
            local key = qualified()
            gap(true)
            local enumeration = peek() == '('
            local t = enumeration ? "ENUMERATION" : name()
            local choices = {}
            if (t == "NOTATION" || enumeration) {
                if (t == "NOTATION") gap(true)
                expect("(")
                do {
                    gap()
                    local v = t == "NOTATION" ? nc(name()) : name(true)
                    if (validating && v in choices) fail("duplicate enumeration value")
                    if (validating && key == "xml:space" && v != "default" && v != "preserve")
                        fail("unknown xml:space value")
                    choices[v] <- true
                    gap()
                } while (take("|"))
                expect(")")
            } else if (!attributeTypes.contains(t)) fail("invalid attribute type")
            gap(true)
            local mode = "DEFAULT", value = null
            if (take("#REQUIRED")) mode = "REQUIRED"
            else if (take("#IMPLIED")) mode = "IMPLIED"
            else {
                if (take("#FIXED")) {
                    mode = "FIXED"
                    gap(true)
                }
                value = attribute(quoted())
                if (t != "CDATA") value = tokens(value).join(" ")
            }
            if (validating && (t == "ID" || t == "NOTATION")) {
                if (t == "ID" && value != null) fail("ID cannot have a default")
                foreach (a in list) if (a.type == t) fail("duplicate " + t + " attribute declaration")
            }
            if (validating && key == "xml:space" && !enumeration)
                fail("invalid xml:space declaration")
            if (!(key in list)) list[key] <- { type = t, choices = choices, mode = mode,
                                               value = value, external = external }
        }
    }

    // Compile a children model to a position automaton. Each occurrence has
    // a map of legal successors. Numeric edges keep repeating models acyclic
    // in memory so releasing a document does not require a GC pass.
    function connect(last, first) {
        foreach (index in last) {
            local pos = states[index]
            foreach (k, v in first) {
                if (validating && k in pos.next && pos.next[k] != v) fail("ambiguous content model")
                pos.next[k] <- v
            }
        }
    }

    function merge(a, b) {
        foreach (k,v in b) {
            if (validating && k in a && a[k] != v) fail("ambiguous first set")
            a[k] <- v
        }
    }

    function repeatModel(m) {
        local op = peek()
        if (op == '?' || op == '*' || op == '+') {
            p++
            if (op != '?') connect(m.last, m.first)
            if (op != '+') m.empty = true
        }
        return m
    }

    function group(depth) {
        if (depth > opt.maxModelDepth) fail("content model depth limit")
        local level = frameId
        expect("(")
        gap()
        if (!depth && take("#PCDATA")) {
            local allowed = {}, mixed = false
            gap()
            while (take("|")) {
                mixed = true
                gap()
                local tag = qualified()
                if (validating && tag in allowed) fail("duplicate mixed content name")
                allowed[tag] <- true
                gap()
            }
            if (validating && level != frameId) fail("mixed group crosses entity boundary")
            expect(")")
            if (!take("*") && mixed) fail("mixed content requires *")
            return { kind = "mixed", allowed = allowed }
        }
        local model = null, sep = null
        while (true) {
            local item
            if (peek() == '(') item = group(depth+1)
            else {
                local pos = states.len()
                if (pos >= opt.maxModelPositions) fail("content model size limit")
                local tag = qualified()
                states.append({ next = {}, final = false })
                item = repeatModel({ first = { [tag] = pos }, last = [pos], empty = false })
            }
            if (model == null) model = item
            else if (sep == '|') {
                merge(model.first, item.first)
                model.last.extend(item.last)
                model.empty = model.empty || item.empty
            } else {
                connect(model.last, item.first)
                if (model.empty) merge(model.first, item.first)
                if (item.empty) model.last.extend(item.last)
                else model.last = item.last
                model.empty = model.empty && item.empty
            }
            gap()
            if (take(")")) break
            if (sep == null) sep = peek()
            if ((sep != ',' && sep != '|') || peek() != sep) fail("expected consistent group separator")
            p++
            gap()
        }
        if (validating && level != frameId) fail("group crosses entity boundary")
        return repeatModel(model)
    }

    function elementDecl() {
        gap(true)
        local tag = qualified()
        gap(true)
        local model
        if (take("ANY")) model = { kind = "any" }
        else if (take("EMPTY")) model = { kind = "empty" }
        else {
            states = []
            model = group(0)
            if (!("kind" in model)) {
                model.kind <- "children"
                model.states <- states
                foreach (index in model.last) states[index].final = true
            }
        }
        model.external <- external
        if (validating && tag in dtd.elements) fail("duplicate element declaration")
        dtd.elements[tag] <- model
    }

    function conditional(depth) {
        if (!external || depth > opt.maxModelDepth) fail("illegal conditional section")
        local level = frameId
        gap()
        local mode = name()
        gap()
        if (validating && level != frameId) fail("conditional section crosses entity boundary")
        expect("[")
        if (mode == "INCLUDE") {
            subset("]]>", depth+1)
        } else if (mode == "IGNORE") {
            local nesting = 1
            while (nesting) {
                if (p == n) fail("unterminated IGNORE")
                if (take("<![")) nesting++
                else if (take("]]>")) nesting--
                else p++
            }
        } else fail("invalid conditional section")
    }

    function subset(stop, depth = 0) {
        while (true) {
            while (p == n && peFrames.len()) leave(peFrames.pop())
            blanks()
            if (stop == null ? p == n : take(stop)) return
            if (peek() == '%') {
                local saved = parameter()
                subset(null, depth)
                leave(saved)
            } else if (take("<!--")) comment()
            else if (take("<?")) appendNode(pi())
            else if (take("<![")) conditional(depth)
            else {
                local level = frameId
                if (take("<!ENTITY")) entityDecl()
                else if (take("<!ELEMENT")) elementDecl()
                else if (take("<!ATTLIST")) attrDecl()
                else if (take("<!NOTATION")) notationDecl()
                else fail("expected DTD declaration")
                gap()
                if (validating && level != frameId) fail("declaration crosses entity boundary")
                expect(">")
            }
        }
    }

    function checkAttribute(a, value, used) {
        local t = a.type
        if (t == "CDATA") return
        if (t == "NOTATION" || t == "ENUMERATION") {
            if (!(value in a.choices)) fail("value outside enumeration")
            return
        }
        local many = t == "IDREFS" || t == "ENTITIES" || t == "NMTOKENS"
        local parts = many ? tokens(value) : [value]
        if (!parts.len()) fail("empty token list")
        foreach (word in parts) {
            local token = t == "NMTOKEN" || t == "NMTOKENS"
            if (!word.len() || nameEnd(word,0,token) != word.len()) fail("bad " + t)
            if (!token) nc(word)
            if (!used) continue
            if (t == "ENTITY" || t == "ENTITIES") {
                if (!(word in dtd.entities) || dtd.entities[word].notation == null) fail("unknown unparsed entity")
            } else if (t == "ID") {
                if (word in ids) fail("duplicate ID")
                ids[word] <- true
            } else if (!token) idrefs[word] <- true
        }
    }

    function doctype() {
        blanks(true)
        dtd = { kind = "doctype", name = qualified(), publicId = null, systemId = null,
                baseURI = uri, parameters = {}, entities = {}, notations = {}, elements = {}, attributes = {} }
        doc.doctype = dtd
        peFrames = []
        if (blanks() && (peek() == 'P' || peek() == 'S')) {
            identifiers(dtd)
            blanks()
        }
        if (take("[")) {
            subset("]")
            blanks()
        }
        expect(">")
        if (dtd.systemId != null && (opt.resolve != null || validating)) {
            local saved = enter("#DTD",dtd,true)
            subset(null)
            leave(saved)
        }
        if (validating) {
            foreach (ent in dtd.entities)
                if (ent.notation != null && !(ent.notation in dtd.notations)) fail("undeclared notation")
            foreach (tag, list in dtd.attributes) foreach (a in list) {
                if (a.type == "NOTATION") {
                    if (tag in dtd.elements && dtd.elements[tag].kind == "empty") fail("NOTATION on EMPTY")
                    foreach (key, _ in a.choices) if (!(key in dtd.notations)) fail("undeclared notation choice")
                }
                if (a.value != null) checkAttribute(a, a.value, false)
            }
        }
        return dtd
    }
}

local Parser = class extends Grammar {
    stack = null
    scope = null
    nodes = 0

    function resolveNames(node, attrs) {
        local changed = false
        foreach (key, value in attrs) {
            if (key != "xmlns" && !key.starts_with("xmlns:")) continue
            local prefix = key == "xmlns" ? "" : key.slice(6)
            if (prefix == "xmlns" || value == XMLNS || (prefix == "xml") != (value == XML) ||
                (prefix != "" && value == "" && !v11)) fail("illegal namespace binding")
            if (!changed) {
                scope = clone scope
                changed = true
            }
            scope[prefix] <- value == "" ? null : value
        }
        local i = node.name.find(":")
        if (i != null) {
            node.prefix = node.name.slice(0,i)
            node.localName = node.name.slice(i+1)
            if (!(node.prefix in scope) || scope[node.prefix] == null) fail("unbound element prefix")
            node.namespaceURI = scope[node.prefix]
        } else node.namespaceURI = scope[""]
        local seen = null
        foreach (key, value in attrs) {
            i = key.find(":")
            local ns = null, part = key, prefix = null
            if (i != null) {
                prefix = key.slice(0,i)
                part = key.slice(i+1)
                if (prefix == "xmlns") ns = XMLNS
                else {
                    if (!(prefix in scope) || scope[prefix] == null) fail("unbound attribute prefix")
                    ns = scope[prefix]
                    if (seen == null) seen = {}
                    local expandedName = ns + ":" + part
                    if (expandedName in seen) fail("duplicate expanded attribute")
                    seen[expandedName] <- true
                }
            } else if (key == "xmlns") ns = XMLNS
            node.attributeNames[key] <- { namespaceURI = ns, localName = part, prefix = prefix }
        }
    }

    function applyDefaults(tag, attrs) {
        if (!(tag in dtd.attributes)) {
            if (validating) foreach (key, _ in attrs) fail("undeclared attribute " + key)
            return
        }
        local list = dtd.attributes[tag]
        foreach (key,a in list) {
            if (!(key in attrs)) {
                if (validating && a.mode == "REQUIRED") fail("missing attribute " + key)
                if (a.value == null) continue
                if (validating && a.external && doc.standalone) fail("external default in standalone document")
                charge(a.value.len())
                attrs[key] <- a.value
            } else if (a.type != "CDATA") {
                local normalized = tokens(attrs[key]).join(" ")
                if (validating && a.external && doc.standalone && normalized != attrs[key])
                    fail("external normalization in standalone document")
                attrs[key] = normalized
            }
            if (validating) {
                if (a.mode == "FIXED" && a.value != attrs[key]) fail("fixed attribute changed")
                checkAttribute(a, attrs[key], true)
            }
        }
        if (validating) foreach (key,_ in attrs) if (!(key in list)) fail("undeclared attribute " + key)
    }

    function validateElement(node) {
        if (!(node.name in dtd.elements)) fail("undeclared element " + node.name)
        local m = dtd.elements[node.name]
        if (m.kind == "any") return
        if (m.kind == "empty") {
            if (node.children.len()) fail("content in EMPTY element")
            return
        }
        local state = m.kind == "children" ? { next = m.first, final = m.empty } : null
        foreach (child in node.children) {
            if (child.kind == "element") {
                if (state == null) {
                    if (!(child.name in m.allowed)) fail("disallowed mixed content")
                } else {
                    if (!(child.name in state.next)) fail("unexpected child " + child.name)
                    state = m.states[state.next[child.name]]
                }
            } else if (state != null && (child.kind == "text" || child.kind == "cdata")) {
                if (child.kind == "cdata" || child.value.strip(whitespace) != "" ||
                    (doc.standalone && m.external)) fail("character data in element content")
            }
        }
        if (state != null && !state.final) fail("missing required children")
    }

    function appendNode(node) {
        if (++nodes > opt.maxNodes) fail("node limit")
        if (stack.len()) stack.top().node.children.append(node)
        else doc.children.append(node)
    }

    function closeElement() {
        local frame = stack.pop()
        scope = frame.scope
        if (validating) validateElement(frame.node)
    }

    function openElement() {
        if (stack.len() >= opt.maxDepth) fail("element depth limit")
        local tag = qualified(), attrs = {}, count = 0
        while (p < n && s[p] <= 32) {
            blanks()
            if (p == n || s[p] == '/' || s[p] == '>') break
            local key = qualified()
            if (key in attrs) fail("duplicate attribute " + key)
            if (++count > opt.maxAttributes) fail("attribute limit")
            local value
            if (p+1 < n && s[p] == '=' && (s[p+1] == 34 || s[p+1] == 39)) {
                p += 2
                value = until(s[p-1].tochar())
            } else value = assignment()
            if (value.contains("&") || value.contains("<") || value.contains("\t") || value.contains("\n") ||
                value.contains("\r")) value = attribute(value)
            attrs[key] <- value
        }
        local empty = p < n && s[p] == '/'
        if (empty) p++
        if (p == n || s[p] != '>') fail("unterminated start tag")
        p++
        if (dtd != null) {
            applyDefaults(tag,attrs)
            count = 0
            foreach (key,_ in attrs) if (++count > opt.maxAttributes) fail("attribute limit after defaults")
        }
        local node = { kind = "element", name = tag, attributes = attrs, children = [],
                       localName = tag, prefix = null, namespaceURI = null, attributeNames = {} }
        if (!stack.len()) {
            if (validating && tag != dtd.name) fail("wrong document element")
            doc.root = node
        }
        local previous = scope
        if (opt.namespaces) {
            if (!count && !tag.contains(":")) node.namespaceURI = scope[""]
            else resolveNames(node,attrs)
        }
        appendNode(node)
        if (empty) {
            scope = previous
            if (validating) validateElement(node)
        } else stack.append({ node = node, scope = previous })
    }

    function emitText(value) {
        if (value.len()) appendNode({ kind = "text", value = value })
    }

    function textContent(raw) {
        if (raw.contains("]]>")) fail("]]> in character data")
        local i = raw.find("&")
        if (i == null) return emitText(raw)
        local parts = [], start = 0
        while (i != null) {
            parts.append(raw.slice(start,i))
            local end = raw.find(";",i+1)
            if (end == null) fail("unterminated text reference")
            local key = raw.slice(i+1,end), value = refValue(key)
            if (validating && stack.top().node.name in dtd.elements) {
                local kind = dtd.elements[stack.top().node.name].kind
                if (kind == "empty" || (kind == "children" && key[0] == '#'))
                    fail("reference in restricted content")
            }
            if (value != null) parts.append(value)
            else {
                emitText(parts.join(""))
                parts.clear()
                if (!validating && !doc.standalone && dtd != null && (usedPE || dtd.systemId != null) &&
                    !(key in dtd.entities)) {
                    appendNode({ kind = "entityReference", name = key })
                } else {
                    local saved = enter("&" + key, general(key), false)
                    content(stack.len())
                    leave(saved)
                }
            }
            start = end+1
            i = raw.find("&",start)
        }
        parts.append(raw.slice(start))
        emitText(parts.join(""))
    }

    // Each parsed general entity has its own element-stack floor.
    function content(floorDepth) {
        while (p < n) {
            if (s[p] != '<') {
                if (!stack.len()) {
                    blanks(true)
                    continue
                }
                local end = s.find("<",p)
                if (end == null) end = n
                local raw = s.slice(p,end)
                p = end
                textContent(raw)
                continue
            }
            p++
            local c = peek()
            if (c == '/') {
                if (stack.len() <= floorDepth) fail("unexpected end tag")
                p++
                local expected = stack.top().node.name, end = p + expected.len()
                if (end >= n || s.slice(p,end) != expected) fail("mismatched end tag")
                p = end
                if (s[p] != '>') blanks()
                if (p == n || s[p] != '>') fail("malformed end tag")
                p++
                closeElement()
            } else if (c == '?') {
                p++
                appendNode(pi())
            } else if (c == '!') {
                p++
                if (take("--")) appendNode(comment())
                else if (stack.len() && take("[CDATA[")) appendNode({ kind = "cdata", value = until("]]>") })
                else if (!stack.len() && doc.root == null && dtd == null && take("DOCTYPE")) appendNode(doctype())
                else fail("unexpected declaration")
            } else {
                if (!stack.len() && doc.root != null) fail("multiple document elements")
                if (validating && dtd == null) fail("validation requires DOCTYPE")
                openElement()
            }
        }
        if (stack.len() != floorDepth) fail("unclosed element " + stack.top().node.name)
    }

    function parse(bytes) {
        if (source(bytes,false)) return doc
        stack = []
        scope = { xml = XML, [""] = null }
        validating = opt.validate
        if (validating) {
            ids = {}
            idrefs = {}
        }
        content(0)
        if (doc.root == null) fail("missing document element")
        if (validating) foreach (key,_ in idrefs) if (!(key in ids)) fail("unknown ID " + key)
        return doc
    }
}

local function textValue(node) {
    local pending = [node], parts = []
    while (pending.len()) {
        local current = pending.pop()
        if (current.kind == "text" || current.kind == "cdata") parts.append(current.value)
        else if ("children" in current)
            for (local i = current.children.len()-1; i >= 0; i--) pending.append(current.children[i])
    }
    return parts.join("")
}

// Bound the read itself. At the limit a one-byte probe distinguishes EOF
// from oversize input, even on non-seekable streams and after short reads.
local function readBytes(stream, opt) {
    local chunks = [], remaining = opt.maxBytes
    while (true) {
        local count = remaining >= 65536 ? 65536 : remaining + 1
        local chunk = stream.read_bytes(count, opt.cancellable)
        local size = chunk.get_size()
        if (!size) break
        if (size > remaining) throw "XML: input exceeds maxBytes"
        remaining -= size
        chunks.append(chunk.get_data())
    }
    return chunks.len() == 1 ? chunks[0] : chunks.join("")
}

local function parseStream(stream, options = {}) {
    local reader = Parser(options)
    if (typeof stream == "instance" && "get_input_stream" in stream) stream = stream.get_input_stream()
    if (typeof stream != "instance" || !("read_bytes" in stream)) throw "XML: expected Gio input stream"
    return reader.parse(readBytes(stream, reader.opt))
}

local function parseFile(input, options = {}) {
    local reader = Parser(options)
    if (typeof input == "string") {
        if (!input.len() || input.contains("\x00")) throw "XML: invalid file path"
        input = import("Gio").File.new_for_path(input)
    }
    if (typeof input != "instance" || !("get_uri" in input) || !("read" in input))
        throw "XML: expected Gio.File or path"
    if (!("baseURI" in options)) reader.uri = input.get_uri()
    local stream = input.read(reader.opt.cancellable), bytes
    try {
        bytes = readBytes(stream, reader.opt)
    } catch (e) {
        // Preserve the read error, including a Gio cancellation.
        try { stream.close(null) } catch (closeError) {}
        throw e
    }
    stream.close(null)
    return reader.parse(bytes)
}

local function parsePath(path, options = {}) {
    if (typeof path != "string") throw "XML: expected file path"
    return parseFile(path, options)
}

local function parseDocument(input, options = {}) {
    if (typeof input == "string") return Parser(options).parse(input)
    // GI wrappers for concrete stream subclasses need not inherit the
    // Squirrel InputStream class. Dispatch on the available GI methods.
    if (typeof input == "instance" && "get_uri" in input && "read" in input) return parseFile(input, options)
    return parseStream(input, options)
}

// Convert in place for array mutations or consumers requiring ordinary arrays.
local function materialize(doc) {
    local pending = [doc]
    while (pending.len()) {
        local node = pending.pop()
        if (!("children" in node)) continue
        local children = node.children
        if (typeof children == "instance") {
            local result = array(children.len())
            foreach (i,child in children) result[i] = child
            node.children = result
        }
        foreach (child in node.children) pending.append(child)
    }
    return doc
}

return {
    parse = parseDocument,
    materialize = materialize,
    isLazy = function(doc) { return typeof doc.root.children == "instance" },
    parseFile = parseFile,
    parsePath = parsePath,
    parseStream = parseStream,
    text = textValue
}
