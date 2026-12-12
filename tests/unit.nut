return function(xml) {
    local checks = 0
    local function eq(actual, expected) {
        checks++
        if (actual != expected) throw format("expected %s, got %s", expected.tostring(), actual.tostring())
    }
    local function bad(src, options = {}, why = null) {
        local reason = null
        try { xml.parse(src,options) } catch (e) { reason = e }
        checks++
        if (typeof reason != "string" || !reason.starts_with("XML") || (why && !reason.contains(why)))
            throw "expected XML error " + why + ", got " + reason + " on " + escape(src.slice(0,min(160,src.len())))
    }
    local function tree(src,options = {}) { return xml.parse(src,options).root }
    local function text(src,options = {}) { return xml.text(xml.parse(src,options)) }
    local function dtd(decls, body = "<r/>") { return "<!DOCTYPE r [" + decls + "]>" + body }
    local val = {validate = true}
    local one = "<?xml version='1.1'?>"
    local standalone = "<?xml version='1.0' standalone='yes'?>"
    local xmlURI = "http://www.w3.org/XML/1998/namespace"
    local xmlnsURI = "http://www.w3.org/2000/xmlns/"

    local d = xml.parse("<?xml version='1.0' encoding='utf-8' standalone='no'?>\r\n" +
        "<?before data ?> <!--ok--> <a x = '1' y=\"2\">x&amp;y<b/>z<![CDATA[<&>]]><?end?></a ><!--bye-->")
    eq(d.version,"1.0")
    eq(d.standalone,false)
    eq(d.encoding,"utf-8")
    eq(d.children.len(),4)
    eq(d.children[0].target,"before")
    eq(d.children[0].value,"data ")
    eq(d.children[1].kind,"comment")
    eq(d.children[1].value,"ok")
    eq(d.children[2],d.root)
    eq(d.root.attributes.y,"2")
    eq(d.root.children[1].name,"b")
    eq(d.root.children[3].kind,"cdata")
    eq(d.root.children[4].value,"")
    eq(xml.text(d),"x&yz<&>")
    eq(text("<a>&lt;&gt;&quot;&apos;&amp;&#9;&#xA;&#x1F642;</a>"),"<>\"'&\t\n🙂")
    eq(tree("<x a=' \t\n\r\n&#13;&#10;&#9;'/>").attributes.a,"    \r\n\t")
    eq(tree("<x len='one' rawget='two' constructor='3'/>").attributes.len,"one")
    eq(text("<a>]]&gt;<?xml-stylesheet a?>\r\n\r</a>"),"]]>\n\n")
    eq(text("<x><x><x/>x</x>y<x>z</x></x>"),"xyz")
    eq(text("<x>" + "abc".repeat(50000) + "</x>").len(),150000)
    eq(tree("<漢字_🙂·Ω\xcc\x80/>").name,"漢字_🙂·Ω\xcc\x80")
    eq(tree("<é/>").name,"é")
    eq(tree("<r\xcc\x81/>").name,"r\xcc\x81")
    eq(tree("<:a::b/>",{namespaces=false}).name,":a::b")
    eq(tree("<r xmlns='u'/>",{namespaces=false}).namespaceURI,null)

    foreach (src in ["","   ","text","<!--nothing-->","<","<r>","</r>","<a></b>","<r><a></r>",
        "<r></r></r>","<a/>x","<a/><a/>","<a/ >","<a x>","<a x=1/>","<a x='", "<a x='1'x='2'/>",
        "<a x='<'/>","<a x='&a'/>","<a x='1' x='2'/>","<a>abc]]></a>","<a><!-----></a>",
        "<!-- -- x --><r/>","<r><![CDATA[broken</r>","<![CDATA[x]]><x/>","<r><?x!?></r>",
        "<?XML?><r/>","<?:foo?><r/>","<?x><x/>","<a.b/!>", "<r></r x>","<r></ r>",
        "<.a/>","<1a/>","<·/>","<\xcc\x80/>","<\xcd\xbe/>","<\xf3\xb0\x80\x80/>",
        "<a:b:c/>","<:x/>","<x:/>","<a:1/>","<a:b/>","<x y:z=''/>","<a xmlns:p=''/>",
        "<r xmlns:xmlns='x'/>","<r xmlns:xml='x'/>","<r xmlns='" + xmlURI + "'/>",
        "<a xmlns:p='" + xmlnsURI + "'/>","<xmlns:r/>","<x xmlns:p='u' xmlns:q='u' p:k='1' q:k='2'/>",
        "<?xml?><x/>"," <?xml version='1.0'?><r/>","<?xml encoding='UTF-8'?><r/>","<?xml \xf1",
        "<?xml version='2.0'?><r/>","<?xml version='1.'?><r/>","<?xml version='1.0' bogus='1'?><r/>",
        "<?xml version='1.0' standalone='true'?><r/>","<?xml version='1.0' encoding='9x'?><r/>",
        "<?xml version='1.0' encoding='bogus'?><r/>","<?xml version='1.0'encoding='UTF-8'?><r/>",
        "<r>&</r>","<r>&;</r>","<r>&z;</r>","<r>&a:b;</r>","<r>&#;</r>","<r>&#x;</r>",
        "<r>&#X20;</r>","<r>&#-1;</r>","<r>&#0;</r>","<r>&#xD800;</r>","<r>&#x110000;</r>",
        "<r>&#18446744073709551648;</r>","<r>&#xFFFFFFFFFFFFFFFFFFFF;</r>","<r>&#xFFFE;</r>",
        "<r a='&broken;'/>","<!DOCTYPE a><!DOCTYPE b><a/>","<a/><!DOCTYPE a>","<!FOO r><r/>"])
        bad(src)

    local ns = tree("<r xmlns='d' xmlns:p='u'><p:k xml:lang='en' p:z='1' z='2' xmlns=''><q/></p:k>" +
        "<s xmlns:p='v'><p:x/></s><p:a/><b/></r>")
    eq(ns.namespaceURI,"d")
    eq(ns.attributeNames.xmlns.namespaceURI,xmlnsURI)
    eq(ns.attributeNames["xmlns:p"].namespaceURI,xmlnsURI)
    eq(ns.children[0].localName,"k")
    eq(ns.children[0].prefix,"p")
    eq(ns.children[0].attributeNames["p:z"].namespaceURI,"u")
    eq(ns.children[0].attributeNames["xml:lang"].namespaceURI,xmlURI)
    eq(ns.children[0].attributeNames.z.namespaceURI,null)
    eq(ns.children[0].children[0].namespaceURI,null)
    eq(ns.children[1].children[0].namespaceURI,"v")
    eq(ns.children[2].namespaceURI,"u")
    eq(ns.children[3].namespaceURI,"d")
    eq(tree(one+"<a xmlns:p=''><b xmlns:p='y'><p:c/></b></a>").children[0].children[0].namespaceURI,"y")
    bad(one+"<a xmlns:p='x'><b xmlns:p=''><p:c/></b></a>")

    // Binary strings, declaration compatibility, malformed scalars, and EOL rules.
    eq(text("\xef\xbb\xbf<r>é</r>"),"é")
    eq(text("<?xml\r\nversion='1.1'?><x>\r\xc2\x85\xc2\x85\xe2\x80\xa8&#1;&#x85;</x>"),"\n\n\n\x01\xc2\x85")
    eq(text("<?xml version='1.0' encoding='ISO-8859-1'?><x>\xe9</x>"),"é")
    eq(text("<x>\x7f&#x10ffff;</x>"),"\x7f\xf4\x8f\xbf\xbf")
    foreach (c in ["\x00","\x01","\x0b","\xfe","\x80","\xc0\x80","\xe0\x80\x80","\xed\xa0\x80",
        "\xef\xbf\xbf","\xf0\x80\x80\x80","\xf4\x90\x80\x80","\xf5\x80\x80\x80","\xe1\x80","\xc2!"])
        bad("<a>" + c + "</a>")
    bad("<x>\xf0")
    bad(one+"<x>\x7f</x>")
    bad(one+"<x>\xc2\x80</x>")
    bad(one+"<x>&#0;</x>")
    bad("<?xml version='1.0' encoding='ASCII'?><x>é</x>")
    bad("\xef\xbb\xbf<?xml version='1.0' encoding='ISO-8859-1'?><x/>")
    local function encode(str,width,le) {
        local out = []
        foreach (c in str) {
            local pad = "\x00".repeat(width-1)
            out.append(le ? c.tochar()+pad : pad+c.tochar())
        }
        return out.join("")
    }
    foreach (le in [false,true]) {
        local bom = le ? "\xff\xfe" : "\xfe\xff"
        eq(tree(bom+encode("<r/>",2,le)).name,"r")
        eq(tree((le ? bom+"\x00\x00" : "\x00\x00"+bom)+encode("<r/>",4,le)).name,"r")
        local decl = "<?xml version='1.0' encoding='UTF-16"+(le?"LE":"BE")+"'?>"
        eq(tree(encode(decl+"<r/>",2,le)).name,"r")
        bad(bom+encode("<?xml version='1.0' encoding='UTF-8'?><r/>",2,le))
    }
    eq(text("\xfe\xff"+encode("<r>",2,false)+"\xd8\x3d\xde\x42"+encode("</r>",2,false)),"🙂")
    foreach (tail in ["\x00","\xd8\x00","\xdc\x00","\xd8\x00\x00\x20","\xff\xff"])
        bad("\xfe\xff"+tail)

    // DTD validity and well-formedness are distinct.
    local declarations = "<!ELEMENT r (a,(b|c)*,d?,e+)><!ELEMENT a EMPTY><!ELEMENT b ANY>" +
        "<!ELEMENT c (#PCDATA|a)*><!ELEMENT d (#PCDATA)><!ELEMENT e EMPTY>" +
        "<!NOTATION gif PUBLIC '  a  b ' 'viewer'><!NOTATION png PUBLIC 'other'>" +
        "<!ENTITY photo SYSTEM 'image' NDATA gif>" +
        "<!ATTLIST r id ID #REQUIRED refs IDREFS #IMPLIED ref IDREF #IMPLIED pics ENTITIES #IMPLIED " +
        "pic ENTITY #IMPLIED mode (one|two) #FIXED 'one' type NOTATION (gif|png) 'gif' " +
        "word NMTOKEN '8' words NMTOKENS '  a  b ' xml:space (preserve|default) 'default'>" +
        "<!ATTLIST e code ID #IMPLIED><!ATTLIST r word CDATA 'ignored'>"
    local ok = "<r id='k' refs=' n   k ' ref='n' pic='photo' pics='photo photo'>" +
        "<a/><b/><c>hello<a/></c><d>abc</d><e code='n'/><e/></r>"
    d = xml.parse(dtd(declarations,ok),val)
    eq(d.root.attributes.words,"a b")
    eq(d.root.attributes.word,"8")
    eq(d.root.attributes.refs,"n k")
    eq(d.root.attributes.mode,"one")
    eq(d.doctype.notations.gif.publicId,"a b")
    eq(d.doctype.notations.png.systemId,null)
    eq(d.doctype.entities.photo.notation,"gif")
    eq(xml.text(d),"helloabc")
    foreach (body in ["<r/>","<r id='x'/>","<r id='x'><e/></r>","<r id='x'><a/><a/><e/></r>",
        "<r id='x'><a/><c><e/></c><e/></r>","<r id='x'><a> </a><e/></r>","<r id='x'>t<a/><e/></r>",
        "<r id='x' mode='two'><a/><e/></r>","<r id='x' word=''><a/><e/></r>",
        "<r id='x' words='  '><a/><e/></r>","<r id='x' type='no'><a/><e/></r>",
        "<r id='x' pic='foo'><a/><e/></r>","<r id='x' ref='z'><a/><e/></r>",
        "<r id='x'><a/><e code='x'/></r>","<r id='x' junk=''><a/><e/></r>","<r id='1'><a/><e/></r>"]) {
        tree(dtd(declarations,body))
        bad(dtd(declarations,body),val)
    }
    eq(tree(dtd("<!ELEMENT r (a?,b?,c*)><!ELEMENT a EMPTY><!ELEMENT b EMPTY><!ELEMENT c EMPTY>",
        "<r><b/><c/></r>"),val).name,"r")
    foreach (decl in ["<!ELEMENT r EMPTY><!ELEMENT r ANY>","<!ELEMENT r (a|a)>","<!ELEMENT r (a?,a)>",
        "<!ELEMENT r (a,(b|b))>","<!ELEMENT r (a*,a)>","<!ELEMENT r (#PCDATA|a|a)*>",
        "<!ELEMENT r EMPTY><!ATTLIST r a NOTATION (n) #IMPLIED><!NOTATION n SYSTEM 'n'>",
        "<!ELEMENT r ANY><!ATTLIST r a NOTATION (n) #IMPLIED>",
        "<!ELEMENT r ANY><!ATTLIST r xml:space CDATA #IMPLIED>",
        "<!ELEMENT r ANY><!ATTLIST r a (x|x) 'x'>","<!ELEMENT r ANY><!ATTLIST r id ID 'x'>",
        "<!ELEMENT r ANY><!ATTLIST r a ID #IMPLIED b ID #IMPLIED>",
        "<!ELEMENT r ANY><!NOTATION n SYSTEM 'x'><!NOTATION n SYSTEM 'y'>",
        "<!ELEMENT r ANY><!ENTITY a SYSTEM 'x' NDATA missing>"]) bad(dtd(decl),val)
    bad("<r/>",val)
    bad("<!DOCTYPE x [<!ELEMENT r EMPTY>]><r/>",val)
    bad(dtd(""),val)
    bad(dtd("<!ELEMENT r EMPTY>","<r a='x'/>"),val)
    bad(dtd("<!ELEMENT r EMPTY><!ENTITY e ''>","<r>&e;</r>"),val)
    bad(dtd("<!ELEMENT r (a*)>","<r>&#32;</r>"),val)
    foreach (decl in ["<!ELEMENT r (a|b,c)>","<!ELEMENT r (#PCDATA|b)>","<!ELEMENT r ()>",
        "<!ELEMENT r (#PCDATA**)>","<!ATTLIST r a UNKNOWN #IMPLIED>","<!ENTITY x 'unclosed>",
        "<!NOTATION n PUBLIC 'a^b'>","<!ENTITY x PUBLIC 'p''sys'>","<!ENTITY x SYSTEM 'f#id'>",
        "<!ENTITY lt '<'>","<!ENTITY amp '&#38;'>","<!ENTITY quot 'x'>","<!ENTITY a '&x'>",
        "<![IGNORE[ab]]>","%absent;","<!ENTITY % p 'EMPTY'><!ELEMENT r %p;>",
        "<!ENTITY % p 'ab'><!ENTITY x '%p;'>","<!BAD>"]) bad(dtd(decl))
    eq(text(dtd("<!ENTITY lt '&#38;#60;'><!ENTITY gt '>'><!ENTITY a '&lt;'><!ENTITY b '&a;&a;'>",
        "<r x='&a;'>&b;</r>")),"<<")
    eq(tree(dtd("<!ENTITY a 'a&#xA;b'><!ENTITY a 'z'>","<r v='&a;'/>")).attributes.v,"a b")
    eq(text(dtd("<!ENTITY e '<![CDATA[&unknown;]]>'>","<r>&e;</r>")),"&unknown;")
    eq(text(dtd("<!ENTITY e '<b>ok</b>'>","<r>a&e;b</r>")),"aokb")
    foreach (v in ["<a>","</r>","&e;","<x a='&e;'/>"]) bad(dtd("<!ENTITY e \""+v+"\">","<r>&e;</r>"))
    bad(dtd("<!ENTITY a '&b;'><!ENTITY b '&a;'>","<r x='&a;'/>"))
    bad(dtd("<!ENTITY a SYSTEM 'x'>","<r x='&a;'/>"))
    bad(dtd("<!ENTITY a SYSTEM 'x'>","<r>&a;</r>"))
    bad(dtd("<!ENTITY a SYSTEM 'x' NDATA n>","<r>&a;</r>"))
    local pe = "<!ENTITY % decl '<!ELEMENT r ANY>'>%decl;"
    eq(tree(dtd(pe),val).name,"r")
    eq(tree(dtd(pe,"<r>&absent;</r>")).children[0].kind,"entityReference")
    eq(xml.parse(dtd("<?inside test?><!--ok-->")).children[0].target,"inside")

    // No ambient file/network resolution. Exercise relative bases and text declarations.
    local files = {
        ["main.dtd"] = "<?xml encoding='UTF-8'?><!ENTITY % mode 'INCLUDE'><![%mode;[" +
            "<!ENTITY % model '(#PCDATA)'><!ELEMENT r %model;>]]><![IGNORE[bad <![nested]]>]]>" +
            "<!ENTITY % val 'value'><!ENTITY a '%val;'><!ENTITY b SYSTEM 'child.xml'>" +
            "<!ATTLIST r v NMTOKENS ' x  y '>",
        ["child.xml"] = "<?xml version='1.0' encoding='UTF-8'?>child &a;"
    }
    local resolver = function(id,pub,origin) {
        if (id == "main.dtd") {
            eq(origin,"here")
            eq(pub,"public")
            return {uri="resolved",bytes=files[id]}
        }
        eq(origin,"resolved")
        return files[id]
    }
    local ext = {validate=true, resolve=resolver, baseURI="here"}
    local sample = "<!DOCTYPE r PUBLIC 'public' 'main.dtd'><r>&b;</r>"
    d = xml.parse(sample,ext)
    eq(xml.text(d),"child value")
    eq(d.root.attributes.v,"x y")
    eq(d.doctype.entities.b.baseURI,"resolved")
    eq(tree(sample).children[0].name,"b")
    bad(sample,val)
    bad(sample,{resolve=@(id,pub,origin) null})
    bad(standalone+sample,ext,"external default")
    bad(standalone+sample.replace("<r>","<r v=' x '>"),ext,"external normalization")
    bad(standalone+sample.replace("<r>","<r v='x'>"),ext,"external declaration")
    foreach (body in ["<?xml version='1.0'?>","<?xml version='1.1' encoding='UTF-8'?>","<![IGNORE[x",
        "<![BOGUS[]]>","<!ENTITY % a SYSTEM 'x'>%a;","<!ENTITY % a '(a'><!ELEMENT r %a;)>",
        "<!ENTITY % a '(#PCDATA'><!ELEMENT r %a;)>","<!ENTITY % a '>'><!ELEMENT r EMPTY %a;",
        "<!ENTITY % a 'INCLUDE['><![%a;]]>"]) {
        bad("<!DOCTYPE r SYSTEM 'x'><r/>",{resolve=@(id,pub,origin) body,validate=true})
    }
    eq(tree("<!DOCTYPE r SYSTEM 'x'><r/>",{resolve=@(id,pub,origin) "<!ENTITY % a '>'><!ELEMENT r EMPTY %a;"}).name,"r")

    // Exact resource boundaries and expansion failures.
    bad("<r/>",{unknown=true})
    bad("<r/>",{maxBytes=3})
    eq(tree("<r/>",{maxBytes=4}).name,"r")
    bad("<r><s/></r>",{maxDepth=1})
    bad("<r a='1'/>",{maxAttributes=0})
    bad(dtd("<!ATTLIST r x CDATA '1'>"),{maxAttributes=0})
    bad(dtd("<!ELEMENT r ((a))>"),{maxModelDepth=0})
    bad(dtd("<!ELEMENT r (a,b)>"),{maxModelPositions=1})
    bad("<r>a</r>",{maxNodes=1})
    bad("<r>&amp;&#65;</r>",{maxReferences=1})
    bad(dtd("<!ENTITY a 'abc'>","<r>&a;&a;</r>"),{maxExpansion=5})
    bad(dtd("<!ENTITY a '1'><!ENTITY b '&a;'>","<r>&b;</r>"),{maxEntityDepth=1})
    local bomb = "<!ENTITY a '0123456789'>"
    foreach (k in "bcdefghi") bomb += "<!ENTITY " + k.tochar() + " '" + ("&"+(k-1).tochar()+";").repeat(10) + "'>"
    bad(dtd(bomb,"<r>&i;</r>"),{maxExpansion=1024},"expansion limit")
    eq(text("<x>".repeat(512)+"a"+"</x>".repeat(512)),"a")
    bad("<x>".repeat(513)+"</x>".repeat(513),{},"depth limit")
    bad("<x>\n</y>",{baseURI="example"},"example 2:")
    // Decoder hooks, byte boundaries and names that collide with table methods.
    local encoded = "<?xml version='1.0' encoding='windows-1252'?><r>\x80</r>"
    eq(text(encoded,{decode=function(enc,bytes) {
        eq(enc,"WINDOWS-1252")
        return bytes.replace("\x80","€")
    }}),"€")
    bad(encoded,{decode=@(enc,bytes) null})
    bad(encoded,{decode=@(enc,bytes) "<r/>"})
    bad(encoded,{decode=@(enc,bytes) bytes})
    local externalId = "<!DOCTYPE r SYSTEM 'ext'><r>&ent;</r>"
    eq(text(externalId,{resolve=function(id,pub,origin) {
        if (id == "ext") return "<!ENTITY % sid \"'part'\"><!ENTITY ent SYSTEM %sid;>"
        return "inside"
    }}),"inside")
    bad(dtd("<!ATTLIST r xml:space (len|a) #IMPLIED>"),val,"xml:space")
    bad(dtd("<!ELEMENT r (#PCDATA|len)>"))
    bad(dtd("<!ATTLIST r a ENUMERATION(x) #IMPLIED>"))
    eq(text("\xff\xfe"+encode("<r>"+"A".repeat(5000)+"</r>",2,true)).len(),5000)
    eq(text("<?xml version='1.0' encoding='ISO-8859-1'?><r>"+"\xa0".repeat(4097)+"</r>").len(),8194)
    // Every strict prefix of a single-root document must still be incomplete.
    foreach (src in ["<?xml version='1.0' encoding='UTF-8'?><root attr='abc'/>",
        dtd(declarations,ok), one + "<r xmlns:p='u'><p:π x='&#120;'><!--c--><?a n?><![CDATA[abc]]></p:π></r>",
        dtd("<!ENTITY a 'a'><!ENTITY b '&a;&a;'>","<r attr='&b;'>&b;</r>")]) {
        for (local i=0; i<src.len(); i++) bad(src.slice(0,i))
    }

    // Byte classes across the XML versions, in both literal and reference form.
    foreach (version in ["", one]) {
        for (local i=0; i<256; i++) {
            local ch = i < 128 ? i.tochar() : (192 | (i >> 6)).tochar() + (128 | (i & 63)).tochar()
            local white = i == 9 || i == 10 || i == 13
            local ref = version + "<x>&#" + i + ";</x>"
            if (i >= 32 || white || (version != "" && i)) eq(text(ref),ch)
            else bad(ref)
            local raw = version + "<x><![CDATA[" + ch + "]]></x>"
            if ((i < 32 && !white) || (version != "" && i >= 127 && i < 160 && i != 133))
                bad(raw)
            else eq(text(raw),i == 13 || (i == 133 && version != "") ? "\n" : ch)
        }
    }
    foreach (badChar in ["\xe1\xa0\xc0", "\xf0\x9f\x92\xff", "\xf0\x90\x80", "\xc1\xbf", "\xc2\xc0"])
        bad("<r>" + badChar + "</r>")
    foreach (good in ["\xe0\xa0\x80", "\xed\x9f\xbf", "\xee\x80\x80", "\xef\xbf\xbd", "\xf0\x90\x80\x80"])
        eq(text("<r>" + good + "</r>"),good)

    // Exhaust a small language and independently check the content model.
    local model = "<!ELEMENT r ((a,b?)+,c*)><!ELEMENT a EMPTY><!ELEMENT b EMPTY><!ELEMENT c EMPTY>"
    local language = regexp("(ab?)+c*"), words = [""]
    for (local i=0; i<6; i++) {
        local next = []
        foreach (word in words) {
            local body = "<r>"
            foreach (c in word) body += "<" + c.tochar() + "/>"
            local src = dtd(model,body+"</r>")
            if (language.match(word)) eq(tree(src,val).name,"r")
            else bad(src,val)
            foreach (c in "abc") next.append(word + c.tochar())
        }
        words = next
    }
    // Gio adapters share the byte parser and its limits.
    local Gio = import("Gio"), GLib = import("GLib")
    local function memory(bytes) {
        return Gio.MemoryInputStream.new_from_bytes(GLib.Bytes.new(bytes))
    }
    local function rejects(call, expected) {
        local reason = null
        try { call() } catch (e) { reason = e }
        if (typeof expected == "integer") {
            eq(reason instanceof sqgi.GError, true)
            eq(reason.code, expected)
        } else {
            eq(typeof reason, "string")
            eq(reason.contains(expected), true)
        }
    }
    local stream = memory("skip<r>é</r>")
    eq(stream.skip(4,null),4)
    eq(xml.text(xml.parseStream(stream)), "é")
    eq(stream.is_closed(),false)
    rejects(@() xml.parse(stream), "missing document element")
    stream.close(null)
    rejects(@() xml.parse(stream), Gio.IOErrorEnum.closed)
    stream = memory("<r>")
    rejects(@() xml.parse(stream,{baseURI="feed"}), "feed 1:")
    eq(stream.is_closed(),false)
    stream = memory("<r/>extra")
    rejects(@() xml.parseStream(stream,{maxBytes=4}), "maxBytes")
    eq(stream.tell(),5)
    eq(stream.is_closed(),false)
    eq(xml.parse(memory("<r/>"),{maxBytes=4}).root.name,"r")
    rejects(@() xml.parse(memory("x"),{maxBytes=0}),"maxBytes")
    rejects(@() xml.parse(memory("<r/>"),{maxBytes=-1}),"invalid maxBytes")
    rejects(@() xml.parseStream(null), "Gio input stream")
    rejects(@() xml.parseFile(memory("")), "Gio.File")
    rejects(@() xml.parsePath(42), "file path")
    rejects(@() xml.parsePath(""), "invalid file path")
    rejects(@() xml.parsePath("test\x00.xml"), "invalid file path")
    local pair = Gio.SimpleIOStream.new(memory("<r>duplex</r>"),Gio.MemoryOutputStream.new_resizable())
    eq(xml.text(xml.parse(pair)),"duplex")
    eq(pair.is_closed(),false)
    pair.close(null)

    // The first read ends mid-scalar. The next document splits a surrogate pair.
    local longText = "a".repeat(65532) + "🙂" + "b".repeat(66000)
    eq(xml.text(xml.parse(memory("<r>"+longText+"</r>"))),longText)
    local prefix = "a".repeat(32763)
    local wideBytes = "\xff\xfe" + encode("<r>"+prefix,2,true) + "\x3d\xd8\x42\xde" + encode("</r>",2,true)
    eq(xml.text(xml.parseStream(memory(wideBytes))),prefix+"🙂")

    local dir = GLib.dir_make_tmp("sqxml-test-XXXXXX")
    local path = dir + "/test π.xml"
    local source = Gio.File.new_for_path(path)
    local cancel = Gio.Cancellable.new()
    cancel.cancel()
    rejects(@() xml.parsePath(path), Gio.IOErrorEnum.not_found)
    GLib.file_set_contents(path,wideBytes,wideBytes.len())
    eq(xml.text(xml.parsePath(path)),prefix+"🙂")
    eq(xml.text(xml.parseFile(path)),prefix+"🙂")
    eq(xml.text(xml.parse(source)),prefix+"🙂")
    // A string supplied to parse() remains literal XML, even for an existing path.
    bad(path)
    rejects(@() xml.parseFile(source,{maxBytes=15}), "maxBytes")
    rejects(@() xml.parse(source,{cancellable=cancel}), Gio.IOErrorEnum.cancelled)
    stream = source.read(null)
    rejects(@() xml.parse(stream,{cancellable=cancel}), Gio.IOErrorEnum.cancelled)
    eq(stream.is_closed(),false)
    eq(xml.text(xml.parse(stream)),prefix+"🙂")
    stream.close(null)

    local withDTD = "<!DOCTYPE r SYSTEM 'spec.dtd'><r/>"
    GLib.file_set_contents(path,withDTD,withDTD.len())
    local opts = {validate=true, resolve=function(id,pub,origin) {
        eq(origin,source.get_uri())
        eq(id,"spec.dtd")
        return "<!ELEMENT r EMPTY>"
    }}
    eq(xml.parseFile(source,opts).root.name,"r")
    eq("baseURI" in opts,false)
    eq(xml.parsePath(path,{baseURI="override"}).doctype.baseURI,"override")
    eq(xml.parseFile(source).doctype.baseURI,source.get_uri())
    GLib.file_set_contents(path,"<x>",3)
    rejects(@() xml.parsePath(path),source.get_uri())
    remove(path)
    GLib.rmdir(dir)
    print(checks+" unit checks passed\n")
}
