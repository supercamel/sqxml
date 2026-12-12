// Second canonical form used by the W3C XML conformance suite.
return function(doc) {
    local out = [], v11 = doc.version == "1.1"
    if (v11) out.append("<?xml version=\"1.1\"?>")
    local function escapeText(value) {
        local s = value.replace("&","&amp;").replace("<","&lt;").replace(">","&gt;").replace("\"","&quot;")
        if (!v11) return s.replace("\t","&#9;").replace("\n","&#10;").replace("\r","&#13;")
        local parts = []
        for (local i=0; i<s.len(); i++) {
            local c = s[i]
            if (c == 194 && s[i+1] < 160) c = s[++i]
            else if (c >= 32 && c != 127) {
                parts.append(c.tochar())
                continue
            }
            parts.append("&#" + c + ";")
        }
        return parts.join("")
    }
    local function keys(t) {
        local names = []
        foreach (k,_ in t) names.append(k)
        names.sort()
        return names
    }
    local visit
    visit = function(node) {
        if (node.kind == "element") {
            out.append("<" + node.name)
            foreach (key in keys(node.attributes))
                out.append(" " + key + "=\"" + escapeText(node.attributes[key]) + "\"")
            out.append(">")
            foreach (child in node.children) visit(child)
            out.append("</" + node.name + ">")
        } else if (node.kind == "text" || node.kind == "cdata") out.append(escapeText(node.value))
        else if (node.kind == "pi") out.append("<?" + node.target + (" " + node.value) + "?>")
        else if (node.kind == "doctype" && node.notations.len()) {
            out.append("<!DOCTYPE " + node.name + " [\n")
            foreach (name in keys(node.notations)) {
                local a = node.notations[name]
                out.append("<!NOTATION " + name + (a.publicId == null ? " SYSTEM" : " PUBLIC '" + a.publicId + "'"))
                if (a.systemId != null) out.append(" '" + a.systemId + "'")
                out.append(">\n")
            }
            out.append("]>\n")
        }
    }
    foreach (node in doc.children) visit(node)
    return out.join("")
}
