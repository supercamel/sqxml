// LLVM DOM builders. Only synchronous scratch work is shared. A lazy
// document retains its own normalized input, index and cached children.
local kernel = import("index.sqk")
local events = kernel.array("i64",8192)
local scratch = kernel.array("i64",1024)
local function unescape(value) {
    // Ampersand last prevents a second expansion of e.g. &amp;lt;.
    return value.replace("&lt;","<").replace("&gt;",">").replace("&quot;","\"")
                .replace("&apos;","'").replace("&amp;","&")
}

// Namespace declarations apply to the entire start tag, even when they
// follow the attributes that use them. Only visit trees that need resolution.
local XML = "http://www.w3.org/XML/1998/namespace"
local XMLNS = "http://www.w3.org/2000/xmlns/"
local function resolveNames(root) {
    local nodes = [root], scopes = [{ xml = XML, [""] = null }]
    while (nodes.len()) {
        local node = nodes.pop(), scope = scopes.pop(), changed = false
        foreach (key,uri in node.attributes) {
            if (key != "xmlns" && !key.starts_with("xmlns:")) continue
            local prefix = key == "xmlns" ? "" : key.slice(6)
            if (prefix == "xmlns" || uri == XMLNS || (prefix == "xml") != (uri == XML) ||
                (prefix != "" && uri == "")) return false
            if (!changed) {
                scope = clone scope
                changed = true
            }
            scope[prefix] <- uri == "" ? null : uri
        }
        local colon = node.name.find(":")
        if (colon == null) node.namespaceURI = scope[""]
        else {
            node.prefix = node.name.slice(0,colon)
            if (!(node.prefix in scope)) return false
            node.localName = node.name.slice(colon+1)
            node.namespaceURI = scope[node.prefix]
        }
        local seen = null
        foreach (key,attr in node.attributeNames) {
            colon = key.find(":")
            if (colon == null) {
                if (key == "xmlns") attr.namespaceURI = XMLNS
                continue
            }
            attr.prefix = key.slice(0,colon)
            attr.localName = key.slice(colon+1)
            if (attr.prefix == "xmlns") attr.namespaceURI = XMLNS
            else {
                if (!(attr.prefix in scope)) return false
                attr.namespaceURI = scope[attr.prefix]
                if (seen == null) seen = {}
                local expanded = attr.namespaceURI + ":" + attr.localName
                if (expanded in seen) return false
                seen[expanded] <- true
            }
        }
        foreach (child in node.children) {
            if (child.kind == "element") {
                nodes.append(child)
                scopes.append(scope)
            }
        }
    }
    return true
}

// Clone immutable slots only. Each element owns all mutable tables and arrays.
local element = { kind = "element", name = null, attributes = null, children = null,
                  localName = null, prefix = null, namespaceURI = null, attributeNames = null }
local attribute = { namespaceURI = null, localName = null, prefix = null }
local function buildEager(s, offset) {
    local cursor = kernel.Cursor()
    cursor.pos = offset
    cursor.start = offset
    local defaultNS = false
    local n = s.len(), stack = [], root = null, node = null, key = null
    while (cursor.pos < n) {
        local count = kernel.scan(s,events,cursor)
        if (count < 0) return null
        for (local i=0; i<count; i++) {
            local token = events.get(i), kind = token & 15
            if (kind == 9) {
                stack.pop()
                continue
            }
            local value = s.slice(token >> 31, (token >> 4) & 134217727)
            if (kind <= 2) {
                if (stack.len() >= 512) return null
                node = clone element
                node.name = node.localName = value
                node.attributes = {}
                node.attributeNames = {}
                node.children = []
                if (stack.len()) stack.top().children.append(node)
                else if (root == null) root = node
                else return null
                if (kind == 1) stack.append(node)
            } else if (kind == 3) {
                if (!stack.len() || stack.pop().name != value) return null
            } else if (kind == 4) {
                if (value in node.attributes) return null
                if (value == "xmlns") defaultNS = true
                key = value
            } else {
                if (kind >= 13) {
                    value = value.replace("&amp;", "&")
                    kind -= 8
                } else if (kind == 6 || kind == 8) value = unescape(value)
                if (kind <= 6) {
                    node.attributes[key] <- value
                    local metadata = clone attribute
                    metadata.localName = key
                    node.attributeNames[key] <- metadata
                } else if (!stack.len()) {
                    if (value.strip(" \t\n") != "") return null
                } else stack.top().children.append({ kind = "text", value = value })
            }
        }
    }
    if (stack.len() || root == null) return null
    if ((defaultNS || cursor.colon) && !resolveNames(root)) return null
    return root
}

local initial = { xml = XML, [""] = null }

local function span(s,t) {
    return s.slice(t >> 31,(t >> 4) & 134217727)
}

local function decode(s,t) {
    local value = span(s,t), k = t & 15
    if (k>=13) return value.replace("&amp;","&")
    if (k==6 || k==8) return unescape(value)
    return value
}

// Only needed for namespace syntax or unusually wide attribute lists.
// Resolve bindings and check uniqueness now, storing scopes solely at
// declaration sites. Children inherit the scope of their parent on access.
local function checkNames(data,used) {
    local t = data.tape, s = data.source
    local pending = [1], scopes = [initial]
    for (local p=0; p<used;) {
        local parent = scopes.top()
        local last = pending.len()-1
        if (--pending[last]==0) {
            pending.pop()
            scopes.pop()
        }
        local tok = t.get(p)
        if ((tok & 15)>2) { p++; continue }
        local name = span(s,tok), scope = parent
        local meta = t.get(p+1), stop = p+2+2*(meta & 8191)
        local keys = stop>p+2 ? {} : null
        for (local j=p+2; j<stop; j+=2) {
            local key = span(s,t.get(j))
            if (key in keys) return false
            keys[key] <- true
            if (key!="xmlns" && !key.starts_with("xmlns:")) continue
            local prefix = key=="xmlns" ? "" : key.slice(6), uri = decode(s,t.get(j+1))
            if (prefix=="xmlns" || uri==XMLNS || (prefix=="xml")!=(uri==XML) ||
                (prefix!="" && uri=="")) return false
            if (scope==parent) {
                scope = clone parent
                data.scopes[p] <- scope
            }
            scope[prefix] <- uri=="" ? null : uri
        }
        local colon = name.find(":")
        if (colon!=null && !(name.slice(0,colon) in scope)) return false
        local seen = null
        if (keys!=null) foreach (key,_ in keys) {
            colon = key.find(":")
            if (colon==null || key.starts_with("xmlns:")) continue
            local prefix = key.slice(0,colon)
            if (!(prefix in scope)) return false
            if (seen==null) seen = {}
            local expanded = scope[prefix]+key.slice(colon)
            if (expanded in seen) return false
            seen[expanded] <- true
        }
        local count = meta >> 13
        if (count) {
            scopes.append(scope)
            pending.append(count)
        }
        p = stop
    }
    return true
}

local readNode
local Children = class {
    _data = null
    _scope = null
    _base = 0
    _length = 0
    _cache = null

    constructor(data,scope,meta) {
        _data = data
        _scope = scope
        _base = meta >> 33
        _length = (meta >> 13) & 1048575
        _cache = {}
    }
    function len() { return _length }
    function _nexti(previous) {
        local i = previous==null ? 0 : previous+1
        return i<_length ? i : null
    }
    function _get(i) {
        if (typeof i!="integer" || i<0 || i>=_length) throw "Child index out of range"
        if (i in _cache) return _cache[i]
        local node = readNode(_data,_data.edges.get(_base+i),_scope)
        _cache[i] <- node
        return node
    }
}

readNode = function(data,p,scope) {
    local tape = data.tape, s = data.source, t = tape.get(p)
    if ((t & 15)>2) return {kind="text",value=decode(s,t)}
    local node = clone element
    node.name = node.localName = span(s,t)
    if (data.scopes!=null) {
        if (p in data.scopes) scope = data.scopes[p]
        local colon = node.name.find(":")
        if (colon==null) node.namespaceURI = scope[""]
        else {
            node.prefix = node.name.slice(0,colon)
            node.localName = node.name.slice(colon+1)
            node.namespaceURI = scope[node.prefix]
        }
    }
    local meta = tape.get(p+1), stop = p+2+2*(meta & 8191)
    node.attributes = {}
    node.attributeNames = {}
    for (local j=p+2; j<stop; j+=2) {
        local key = span(s,tape.get(j)), attr = clone attribute
        node.attributes[key] <- decode(s,tape.get(j+1))
        attr.localName = key
        if (data.scopes!=null) {
            local colon = key.find(":")
            if (colon!=null) {
                attr.prefix = key.slice(0,colon)
                attr.localName = key.slice(colon+1)
                attr.namespaceURI = attr.prefix=="xmlns" ? XMLNS : scope[attr.prefix]
            } else if (key=="xmlns") attr.namespaceURI = XMLNS
        }
        node.attributeNames[key] <- attr
    }
    node.children = (meta >> 13) ? Children(data,scope,meta) : []
    return node
}

local function buildLazy(s,offset) {
    local cursor = kernel.Cursor()
    cursor.pos = cursor.start = offset
    local state = kernel.Build(), tape = null, capacity = 0
    local n = s.len()
    while (cursor.pos<n) {
        local count = kernel.scan(s,events,cursor)
        if (count<0) return null
        if (!count) continue
        // Each event takes at most two words. Size by event count for long
        // text, then grow geometrically for documents with many batches.
        local used = state.used, need = used+2*count
        if (need>capacity) {
            if (need>1048576) return null
            capacity = min(1048576,max(need,capacity*2))
            local next = kernel.array("i64",capacity)
            for (local i=0; i<used; i+=500000)
                kernel.copyWords(tape,next,i,min(used,i+500000))
            tape = next
        }
        if (!kernel.indexBatch(s,events,count,tape,scratch,state)) return null
    }
    if (state.depth || !state.nodes || state.nodes>=1000000) return null
    local data = {source=s,tape=tape,edges=null,scopes=null}
    if (cursor.colon || state.checkNames) {
        data.scopes = {}
        if (!checkNames(data,state.used)) return null
    }
    data.edges = kernel.array("i64",state.nodes-1)
    kernel.link(tape,data.edges,scratch)
    return readNode(data,0,initial)
}

// A null root requests the general grammar, including its XML diagnostics.
local function build(input,offset,mode) {
    return mode=="lazy" ? buildLazy(input,offset) : buildEager(input,offset)
}

return { build=build, validate=kernel.validate }
