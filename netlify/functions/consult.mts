import { consult, valid } from '../../frontend/src/guide'

export default async function (request: Request) {
  if (request.method !== 'POST') return new Response(null, { status: 405 })
  if (!request.headers.get('content-type')?.startsWith('application/json'))
    return new Response(null, { status: 415 })
  const payload = await request.text()
  if (payload.length > 2600) return new Response(null, { status: 413 })
  try {
    const { message, state } = JSON.parse(payload)
    if (!valid(state) || typeof message !== 'string' || !message.trim() || message.length > 300)
      throw Error()
    return Response.json(
      { ...consult(message, state), engine: 'catalog' },
      { headers: { 'Cache-Control': 'no-store' } },
    )
  } catch {
    return Response.json({ error: '请检查查询条件' }, { status: 400 })
  }
}
export const config = { path: '/api/consult' }
