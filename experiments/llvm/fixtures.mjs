// The first four inputs match tests/benchmark.nut byte for byte.
import {writeFileSync} from 'node:fs'
const dir = process.argv[2]
const repeated = (s, n) => '<r>' + s.repeat(n) + '</r>'
const rows = Array.from({length: 3000}, (_, i) =>
    `<item id="${i}" available="${i%3?'yes':'no'}"><name>Café ${i} &amp; 茶</name><price>${i+10}.99</price><stock/></item>`).join('')
const fixtures = {
    elements: repeated('<i/>', 10000),
    records: repeated("<item id='42' class='sample'>hello &amp; welcome</item>", 5000),
    text: repeated('The quick brown fox jumps over the lazy dog. ', 16000),
    unicode: repeated('文書🌍 Grüße ', 10000),
    catalog: '<catalog>' + rows + '</catalog>',
    namespaces: '<?xml version="1.0"?><r xmlns:p="urn:sample">' +
        '<p:entry p:code="A1">Hello &amp; welcome</p:entry>'.repeat(1500) + '</r>'
}
for (const [name, data] of Object.entries(fixtures)) writeFileSync(dir+'/'+name+'.xml', data)
writeFileSync(dir+'/fixtures', Object.keys(fixtures).join('\n'))
