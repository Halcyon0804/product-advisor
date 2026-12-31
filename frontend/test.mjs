import assert from 'node:assert/strict'
import { build } from 'esbuild'
import { fileURLToPath } from 'node:url'
const { outputFiles } = await build({
  entryPoints: [fileURLToPath(new URL('./src/guide.ts', import.meta.url))],
  bundle: true,
  format: 'esm',
  write: false,
})
const { initial, consult } = await import(
  'data:text/javascript;base64,' + Buffer.from(outputFiles[0].contents).toString('base64')
)
const turn = (q, state = initial) => consult(q, state)
const second = turn('第二款包安装吗？')
assert.match(second.answer, /标准安装免费/)
assert.match(turn('那第一款呢？', second.state).answer, /80 元/)
assert.match(turn('那第一款呢？', second.state).source, /^W9 /)
assert.match(turn('保修几年？').source, /保修/)
assert.match(turn('可以退货吗').source, /退换/)
assert.match(turn('配送呢？').source, /配送/)
assert.equal(turn('第四款呢？').source, undefined)
assert.deepEqual(turn('预算 5000 元，宽 60cm 的冰箱').ids, ['R32', 'R41'])
assert.deepEqual(turn('电视预算 3000').ids, ['T55'])
assert.deepEqual(turn('不限条件的空调').ids, ['A15', 'A20', 'A30'])
assert.deepEqual(turn('预算 500 元').ids, [])
assert.deepEqual(turn('只看包安装的').ids, ['W10', 'W10P'])
assert.deepEqual(turn('宽 59.5 cm，预算3699').ids, ['W9', 'W10'])
console.log('Catalog and reference checks passed')
