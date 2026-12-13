// Public option dispatch, list semantics and fallback through each input API.
return function(xml) {
    local G = import("GLib"), Gio = import("Gio")
    local function memory(s) {
        return Gio.MemoryInputStream.new_from_bytes(G.Bytes.new(s))
    }
    local function rejects(call,reason) {
        local error = null
        try { call() } catch (e) { error = e }
        assert(typeof error=="string" && error.starts_with("XML") && error.contains(reason))
    }
    local s = "<?xml version='1.0' encoding='UTF-8' standalone='yes'?>\r\n"+
        "<r xmlns='books' xmlns:p='u'>x<p:b p:id='2' type='&lt;'>&amp;</p:b><e/></r> "
    local dir = G.dir_make_tmp("sqxml-dom-XXXXXX"), path = dir+"/data.xml"
    G.file_set_contents(path,s,s.len())
    local file = Gio.File.new_for_path(path)
    local defaultDoc = xml.parse(s)
    assert(!xml.isLazy(defaultDoc) && typeof defaultDoc.root.children=="array")
    assert(xml.text(defaultDoc)=="x&" && defaultDoc.root.children[1].namespaceURI=="u")
    // The general grammar validates normalized bytes in bounded kernel calls.
    // Exercise all four positions of a scalar across the work boundary.
    foreach (i in [0,1,2,3]) {
        local prefix = "<r><!--c-->"
        local pad = "x".repeat(990000-i-prefix.len())
        assert(xml.text(xml.parse(prefix+pad+"🙂ok</r>")).len()==pad.len()+6)
        rejects(@() xml.parse(prefix+pad+"\xf0\x90\x80\xff</r>"),"four-byte scalar")
    }
    rejects(@() xml.parse("<?xml version='1.1'?><r>\n\xc2\x81</r>",{baseURI="raw"}),"raw 2:1")
    rejects(@() xml.parse("<r><!--c-->\x00</r>"),"NUL")
    rejects(@() xml.parse("<!DOCTYPE r [<!ENTITY e SYSTEM 'e'>]><r>&e;</r>",
        {resolve=function(id,pub,uri) { return {uri="entity",bytes="x\n\xff"} }}),"entity 2:1")
    local bom = xml.parse("\xef\xbb\xbf<?xml\nversion='1.0'?><r><a/></r>",{dom="lazy"})
    assert(xml.isLazy(bom) && bom.root.children[0].name=="a")
    foreach (invalid in [true,1,null,"","Lazy","fast"])
        rejects(@() xml.parse(s,{dom=invalid}),"dom")
    foreach (mode in ["eager","lazy"]) {
        local opts = {dom=mode,maxBytes=s.len()}
        local input = memory(s)
        local pair = Gio.SimpleIOStream.new(memory(s),Gio.MemoryOutputStream.new_resizable())
        foreach (d in [xml.parse(s,opts),xml.parsePath(path,opts),xml.parseFile(file,opts),
                       xml.parse(file,opts),xml.parseStream(input,opts),xml.parse(pair,opts)]) {
            assert(xml.isLazy(d)==(mode=="lazy"))
            assert(d.encoding=="UTF-8" && d.standalone && d.root.namespaceURI=="books")
            local children = d.root.children
            assert(children.len()==3 && children[2].name=="e")
            local b = children[1]
            assert(b.prefix=="p" && b.localName=="b" && b.namespaceURI=="u")
            assert(b.attributeNames["p:id"].namespaceURI=="u" && b.attributes.type=="<")
            assert(xml.text(d)=="x&" && children[1]==b)
            b.attributes.type = "changed"
            assert(xml.materialize(d)==d && !xml.isLazy(d))
            assert(d.root.children[1]==b && b.attributes.type=="changed")
            d.root.children.append({kind="text",value="!"})
            assert(xml.text(d)=="x&!")
        }
        assert(!input.is_closed() && !pair.is_closed() && opts.len()==2)
        input.close(null)
        pair.close(null)
        rejects(@() xml.parse(s,{dom=mode,maxBytes=s.len()-1}),"limit")
        rejects(@() xml.parsePath(path,{dom=mode,maxBytes=1}),"maxBytes")
        rejects(@() xml.parse("<r><b/></r>",{dom=mode,maxDepth=1}),"depth")
        rejects(@() xml.parse("<r a='1'/>",{dom=mode,maxAttributes=0}),"attribute")
        rejects(@() xml.parse("<r>&amp;</r>",{dom=mode,maxReferences=0}),"reference")
        rejects(@() xml.parse("<r>x</r>",{dom=mode,maxNodes=1}),"node")
        rejects(@() xml.parse("<r/>",{dom=mode,validate=true}),"DOCTYPE")
        rejects(@() xml.parse("<r><a></r>",{dom=mode,baseURI="feed"}),"feed")
        assert(xml.parse("<x:y/>",{dom=mode,namespaces=false}).root.name=="x:y")
        local fallback = xml.parse("<r><!--x--><![CDATA[y]]></r>",opts)
        assert(!xml.isLazy(fallback) && xml.text(fallback)=="y")
        assert(xml.parse("<?xml version='1.1'?><r/>",opts).version=="1.1")
        assert(xml.text(xml.parse("<!DOCTYPE r [<!ENTITY e 'hi'>]><r>&e;</r>",opts))=="hi")
        assert(xml.text(xml.parse("<r>&quot;&amp; &amp;lt;</r>",opts))=="\"& &lt;")
        foreach (bad in ["<r><ok/><p:x/></r>","<x xmlns:p=''/>","<r><x p:a='z'/></r>",
            "<r xmlns:p='u' xmlns:q='u'><e p:x='1' q:x='2'/></r>","<r a='1' a='2'/>",
            "<?xml invalid?><r/>","<r>\xff</r>","<r/><s/>","<r/>junk"])
            rejects(@() xml.parse(bad,{dom=mode}),"XML")
        local boundary = xml.parse("<r>"+"<x/>".repeat(8189)+"<z id='1'/></r>",{dom=mode})
        assert(boundary.root.children[8189].name=="z")
        local long = xml.parse("<r>"+"x".repeat(990005)+"</r>",{dom=mode})
        assert(xml.text(long).len()==990005)
    }
    G.file_set_contents(path,"<r>",3)
    rejects(@() xml.parsePath(path,{dom="lazy"}),file.get_uri())
    remove(path)
    G.rmdir(dir)
    print("Public eager and lazy DOM tests passed\n")
}
