import assert from 'node:assert/strict'
import { build } from 'esbuild'
import { fileURLToPath } from 'node:url'
const { outputFiles } = await build({
  entryPoints: [fileURLToPath(new URL('advisor.mts', import.meta.url))],
  platform: 'node',
  format: 'esm',
  bundle: true,
  write: false,
})
const { select } = await import(
  'data:text/javascript;base64,' + Buffer.from(outputFiles[0].contents).toString('base64')
)
const s = { kind: 'washer', width: 60, dry: true, free: false, budget: 4000, selected: 'W9' }
const a = select(s, { position: 2, topic: 'install' })
assert.equal(a.state.selected, 'W10')
assert.equal(select(a.state, { position: 1 }).state.topic, 'install')
assert.equal(select(a.state, { position: 1 }).state.selected, 'W9')
assert.equal(select(a.state, { position: 4 }).missing, true)
assert.equal(select(s, { budget: 200 }).list.length, 0)
assert.deepEqual(
  select(s, { kind: 'fridge', width: 60 }).list.map((x) => x.id),
  ['R32', 'R41'],
)
assert.equal(select(s, { topic: 'fake' }).state.topic, undefined)
console.log('Model slot validation, filtering and follow-ups passed')
