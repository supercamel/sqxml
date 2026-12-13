import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const engines = ['eager-0','eager-1','lazy-0','lazy-1','fast-xml-parser','xmldom']
const results = new Map()
let jit, count
for (const line of readFileSync(process.argv[2],'utf8').trim().split('\n')) {
    if (line.startsWith('#')) {
        const match = line.match(/^# SQGI_JIT=([01]),/)
        if (match) jit = match[1]
        if (!line.startsWith('# scan ')) console.log(line)
        continue
    }
    const [parser,name,bytes,hash,mode,...raw] = line.split(' ')
    const label = parser.startsWith('sqxml-') ? parser.slice(6)+'-'+jit : parser
    assert(engines.includes(label), 'unexpected parser '+label)
    assert.equal(mode,parser.startsWith('sqxml-') ? 'kernel' : 'tree')
    if (!results.has(name)) results.set(name,{bytes,hash})
    const row = results.get(name)
    assert.equal(row.bytes,bytes)
    assert.equal(row.hash,hash,'tree mismatch on '+name+' for '+label)
    assert(!(label in row))
    const times = raw.map(Number).sort((a,b)=>a-b)
    count ??= times.length
    assert(times.length===count && count%2===1 && times.every(t=>t>0 && Number.isFinite(t)))
    row[label] = (times[Math.floor(count/2)]/1000).toFixed(3)
}
assert.equal(results.size,6)
console.log('\nMatching tree digests. Median milliseconds over '+count+' trials. 0 = JIT off, 1 = JIT on.\n')
console.log('| Fixture | Bytes | '+engines.join(' | ')+' |')
console.log('| --- |'+ ' ---: |'.repeat(engines.length+1))
for (const [name,row] of results) {
    assert(engines.every(k=>k in row))
    console.log('| '+[name,row.bytes,...engines.map(k=>row[k])].join(' | ')+' |')
}
