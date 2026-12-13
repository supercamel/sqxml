local dom = import("sqxml/dom.nut")
// A null result means "let sqxml handle this", never "invalid XML".
local function trySimple(input,mode,parse) {
    if (!input.len() || input.len() > 67108864) return null
    local header = null, offset = 0
    if (input.find("\r") != null) input = input.replace("\r\n","\n").replace("\r","\n")
    if (input.starts_with("<?xml ")) {
        // Let the original declaration grammar check ordering, quoting and
        // whitespace. Only a short UTF-8 XML 1.0 declaration is accelerated.
        local end = input.find("?>")
        if (end == null || end > 256) return null
        try { header = parse(input.slice(0,end+2)+"<r/>") }
        catch (e) { return null }
        if (header.version != "1.0" || (header.encoding != null && header.encoding.toupper() != "UTF-8"))
            return null
        offset = end+2
    }
    local root = dom.build(input,offset,mode)
    if (root==null) return null
    return {kind="document",version="1.0",doctype=null,root=root,children=[root],
            encoding=header==null ? null : header.encoding,
            standalone=header==null ? null : header.standalone}
}

return trySimple
