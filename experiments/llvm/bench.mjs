import {readFileSync} from 'node:fs'
import {XMLParser} from 'fast-xml-parser'
import {DOMParser} from '@xmldom/xmldom'

const dir = process.argv[2], samples = Number(process.argv[3])
const ordered = new XMLParser({
    preserveOrder: true, ignoreAttributes: false, ignoreDeclaration: true,
    parseTagValue: false, parseAttributeValue: false, trimValues: false
})
const dom = new DOMParser()
function digest(tree, orderedTree) {
    let hash = 2166136261
    function field(s) {
        for (const c of Buffer.from(s)) hash = Math.imul(hash ^ c, 16777619)
        hash = Math.imul(hash, 16777619)
    }
    function open(name, attrs) {
        field('E'); field(name)
        for (const [k,v] of attrs.sort(([a],[b])=>a<b?-1:a>b?1:0)) {
            field('A'); field(k); field(v)
        }
    }
    function visitOrdered(n) {
        if ('#text' in n) { field('T'); field(n['#text']); return }
        const tag = Object.keys(n).find(k=>k!==':@')
        open(tag, Object.entries(n[':@'] ?? {}).map(([k,v])=>[k.slice(2),v]))
        n[tag].forEach(visitOrdered)
        field('/')
    }
    function visitDOM(n) {
        if (n.nodeType === 3) { field('T'); field(n.data); return }
        open(n.tagName, Array.from(n.attributes,a=>[a.name,a.value]))
        for (let c=n.firstChild; c; c=c.nextSibling) visitDOM(c)
        field('/')
    }
    if (orderedTree) tree.forEach(visitOrdered)
    else visitDOM(tree.documentElement)
    return hash >>> 0
}
for (const name of readFileSync(dir+'/fixtures','utf8').split('\n')) {
    const text = readFileSync(dir+'/'+name+'.xml','utf8')
    for (const [label,parse] of [
        ['fast-xml-parser',()=>ordered.parse(text)],
        ['xmldom',()=>dom.parseFromString(text,'application/xml')]
    ]) {
        const times = []
        let hash
        for (let i=-4; i<samples; i++) {
            const start = performance.now()
            const tree = parse()
            const us = (performance.now()-start)*1000
            if (i === -4) hash = digest(tree,label==='fast-xml-parser')
            if (i>=0) times.push(us.toFixed(3))
        }
        console.log(label,name,Buffer.byteLength(text),hash,'tree',...times)
    }
}
