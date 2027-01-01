import { useState, useRef, useEffect } from 'react'
import { byId, amount, candidates, consult, initial, interpret, kinds, topics, valid } from './guide'
import type { Product, State, Topic, Kind, Result } from './guide'
import './studio.css'

const first = '预算 4000 元，阳台预留 60 cm，想选一台洗烘一体机。'
const key = 'select.plans.v1'
const money = (n: number) => '¥' + amount(n)

function readPlans(): Product[] {
  try {
    const ids = JSON.parse(localStorage.getItem(key) || '[]')
    return [...new Set<string>(ids)].map(byId).filter(Boolean)
  } catch {
    return []
  }
}

function Appliance({ p }: { p: Product }) {
  return (
    <div className={'art ' + p.color} aria-hidden="true">
      <div className={'machine ' + p.kind}>
        <i />
        <em />
        <b />
        <span />
      </div>
    </div>
  )
}

const online = location.pathname.startsWith('/advisor/')
async function ask(message: string, state: State, turns: Turn[]): Promise<Result> {
  const history = turns
    .filter((t) => t.result.engine === 'llm')
    .slice(-4)
    .map((t) => ({ q: t.question, a: t.result.answer.slice(0, 400) }))
  const abort = new AbortController()
  const timer = setTimeout(() => abort.abort(), 38500)
  try {
    const res = await fetch('/api/consult', {
      method: 'POST',
      signal: abort.signal,
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(
        online ? { message, state, history } : { message, state, request: interpret(message, state) },
      ),
    })
    if (!res.ok) {
      if (online)
        return {
          state,
          ids: [],
          engine: 'error',
          answer:
            res.status === 429 ? '访问频率或模型额度达到上限，请稍后重试。' : '模型暂时不可用，请重试。',
        }
      throw Error('service')
    }
    let result: Result
    if (res.headers.get('content-type')?.includes('event-stream')) {
      const data = (await res.text())
        .replace(/\r/g, '')
        .split('\n\n')
        .find((block) => block.startsWith('event: result'))
      if (!data) throw Error('incomplete')
      result = JSON.parse(data.slice(data.indexOf('data: ') + 6))
    } else {
      result = await res.json()
    }
    if (!valid(result.state) || !result.answer) throw Error('format')
    return result
  } catch {
    if (online) return { state, ids: [], engine: 'error', answer: '连接中断，请检查网络后重试。' }
    return { ...consult(message, state), engine: 'browser' }
  } finally {
    clearTimeout(timer)
  }
}

type Turn = { question: string; result: Result }
const defaultResult = consult(first, initial)
const choices: Kind[] = ['washer', 'fridge', 'tv', 'ac']
const topicList: Topic[] = ['install', 'ship', 'returns', 'warranty']
const example: Turn = { question: first, result: defaultResult }
function Selection({ item, remove }: { item: Product; remove: () => void }) {
  return (
    <div className="savedRow">
      <span>
        {item.name}
        <small>
          {item.size} · {item.feature}
        </small>
      </span>
      <b>{money(item.price)}</b>
      <button onClick={remove}>移除</button>
    </div>
  )
}

export default function Studio() {
  const [history, setHistory] = useState<Turn[]>([example])
  const [state, setState] = useState<State>(defaultResult.state)
  const [topic, setTopic] = useState<Topic>('install')
  const [plans, setPlans] = useState(readPlans)
  const [message, setMessage] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [dialog, setDialog] = useState<'plans' | 'criteria' | 'source'>('plans')
  const modal = useRef<HTMLDialogElement>(null)
  const feed = useRef<HTMLDivElement>(null)
  const input = useRef<HTMLTextAreaElement>(null)
  const items = candidates(state)
  const selected = items.find((p) => p.id === state.selected) || items[0]
  const last = history[history.length - 1]?.result
  const synced = useRef(false)
  const edited = useRef(false)
  const queue = useRef(Promise.resolve())
  useEffect(() => {
    if (location.pathname.startsWith('/advisor/')) return
    fetch('/api/plan')
      .then((r) => (r.ok ? r.json() : null))
      .then((data) => {
        if (!data) return
        synced.current = true
        if (!edited.current && Array.isArray(data.ids)) setPlans(data.ids.map(byId).filter(Boolean))
      })
      .catch(() => setError('本次方案保存在当前浏览器。'))
  }, [])
  const total = plans.reduce((n, p) => n + p.price, 0)
  useEffect(() => {
    if (feed.current) feed.current.scrollTop = feed.current.scrollHeight
  }, [history, busy])
  function open(which: typeof dialog) {
    setDialog(which)
    modal.current?.showModal()
  }
  async function send(raw: string, base: State = state) {
    const question = raw.trim()
    if (!question || busy) return
    setMessage('')
    setBusy(true)
    try {
      const result = await ask(question, base, history)
      if (result.engine === 'error') setMessage(question)
      setState(result.state)
      setTopic(result.state.topic || 'install')
      setHistory((prev) => [...prev.slice(-29), { question, result }])
    } finally {
      setBusy(false)
    }
  }
  function reset() {
    setHistory([])
    setState({ ...initial, budget: 0, width: 0, dry: false, selected: '' })
    setTopic('install')
    setMessage('')
    input.current?.focus()
  }
  function toggle(p: Product) {
    const next = plans.some((x) => x.id === p.id) ? plans.filter((x) => x.id !== p.id) : [...plans, p]
    edited.current = true
    setPlans(next)
    if (synced.current) {
      queue.current = queue.current
        .then(async () => {
          const response = await fetch('/api/plan', {
            method: 'PUT',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(next.map((x) => x.id)),
          })
          if (!response.ok) throw Error()
        })
        .catch(() => setError('服务暂不可用，方案已留在当前浏览器。'))
    }
    try {
      localStorage.setItem(key, JSON.stringify(next.map((x) => x.id)))
      setError('')
    } catch {
      setError('当前浏览器禁止保存，请在离开前导出清单。')
    }
  }
  function download() {
    const lines = plans.map((p) =>
      [p.id, p.name, p.size, p.width + ' cm', money(p.price), p.manual.install].join('    '),
    )
    const blob = new Blob(
      [
        ['选品台 / 家电方案（示例商品）', ...lines, '商品合计 ' + money(total) + '（未计附加服务）'].join(
          '\n',
        ),
      ],
      { type: 'text/plain;charset=utf-8' },
    )
    const a = document.createElement('a')
    a.href = URL.createObjectURL(blob)
    a.download = '家电选购清单.txt'
    a.click()
    setTimeout(() => URL.revokeObjectURL(a.href), 1000)
  }
  function choose(p: Product) {
    setState({ ...state, selected: p.id, topic })
    setTopic(topic)
  }
  const prompts =
    items.length === 1
      ? ['这款包安装吗？', '保修多久？', '不限条件']
      : items.length
        ? ['第二款包安装吗？', '对比这几款', '换成第一款呢？']
        : ['不限条件', '预算改成 5000 元']
  return (
    <div className="studio">
      <header className="top">
        <div className="brand">
          <span className="mark">
            <i />
            <i />
            <i />
          </span>
          选品台
        </div>
        <span className="sub">家电选购助手</span>
        <button className="save" onClick={() => open('plans')}>
          我的方案 <b>{plans.length}</b>
        </button>
      </header>
      <main>
        <section className="chat">
          <div className="chatTitle">
            <h2>选购咨询</h2>
            <button disabled={busy} onClick={reset}>
              ＋ 新对话
            </button>
          </div>
          <div className="feed" ref={feed} aria-live="polite">
            {!history.length && (
              <div className="welcome">
                <h2>想挑一件什么家电？</h2>
                <p>告诉我预算、品类和预留宽度，或从下面的问题开始。</p>
                {[
                  first,
                  '5000 元以内，宽度不超过 60 cm 的冰箱',
                  '3000 元的卧室空调',
                  '4000 元以内的电视',
                ].map((q) => (
                  <button key={q} disabled={busy} onClick={() => send(q)}>
                    {q}
                  </button>
                ))}
              </div>
            )}
            {history.map(({ question, result }, i) => (
              <div key={i} className="turn">
                <p className="user">{question}</p>
                <div className="from">
                  <span>选</span> 导购助手
                </div>
                <p className="reply">{result.answer}</p>
                {online && (
                  <small>
                    {result.engine === 'llm'
                      ? result.model
                      : result.engine === 'error'
                        ? '未生成回答'
                        : '选购示例 · 可直接追问'}
                  </small>
                )}
                {result.source && (
                  <button
                    className="cite"
                    disabled={busy}
                    onClick={() => {
                      setState(result.state)
                      setTopic(result.state.topic!)
                      open('source')
                    }}
                  >
                    {result.source} ↗
                  </button>
                )}
              </div>
            ))}
            {busy && <p role="status">正在分析需求并核对机型…</p>}
          </div>
          <div className="composer">
            <div className="quick">
              {prompts.map((q) => (
                <button key={q} disabled={busy} onClick={() => send(q)}>
                  {q}
                </button>
              ))}
            </div>
            <form
              onSubmit={(e) => {
                e.preventDefault()
                send(message)
              }}
            >
              <textarea
                value={message}
                ref={input}
                aria-label="选购问题"
                placeholder="输入预算、机身宽度或售后问题…"
                maxLength={300}
                onChange={(e) => setMessage(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) {
                    e.preventDefault()
                    send(message)
                  }
                }}
              />
              <div>
                <small>
                  {online
                    ? 'AI 在线对话 · 请勿输入隐私'
                    : last?.engine === 'browser'
                      ? '服务离线 · 本机匹配'
                      : last?.engine === 'model'
                        ? '大模型辅助 · 条款核对'
                        : last?.engine === 'graph'
                          ? 'LangGraph · 本地检索'
                          : '示例商品 · 目录检索'}
                </small>
                <button className="primary" disabled={!message.trim() || busy}>
                  发送 ↑
                </button>
              </div>
            </form>
          </div>
        </section>
        <section className="board">
          <div className="boardTop">
            <div>
              <h1>机型对比</h1>
              <p>
                {state.budget ? money(state.budget) + ' 以内' : '不限预算'}　/　
                {state.width ? '机身宽 ≤ ' + state.width + ' cm' : '不限宽度'}
                {state.dry ? '　/　洗烘一体' : ''}
                {state.free ? '　/　免标准安装费' : ''}
              </p>
            </div>
            <button disabled={busy} className="outline" onClick={() => open('criteria')}>
              调整条件
            </button>
          </div>
          <nav aria-label="商品品类">
            {choices.map((k) => (
              <button
                key={k}
                disabled={busy}
                aria-pressed={k === state.kind}
                onClick={() => send('看看' + kinds[k] + '，不限条件')}
              >
                {kinds[k]}
              </button>
            ))}
          </nav>
          {items.length === 0 ? (
            <div className="none">
              <h2>没有符合条件的机型</h2>
              <button onClick={() => send('不限条件')} disabled={busy}>
                查看该品类的全部推荐
              </button>
            </div>
          ) : (
            <>
              <div className="cards">
                {items.map((p, i) => (
                  <article key={p.id} className={selected.id === p.id ? 'active' : ''}>
                    <button
                      className="product"
                      disabled={busy}
                      onClick={() => choose(p)}
                      aria-pressed={selected.id === p.id}
                    >
                      <span className="num">0{i + 1}</span>
                      <Appliance p={p} />
                      <div className="description">
                        <h3>{p.name}</h3>
                        <p>
                          {p.size} · {p.feature}
                        </p>
                        <p>机宽 {p.width} cm</p>
                        <strong>{money(p.price)}</strong>
                      </div>
                    </button>
                    <button
                      className="plus"
                      aria-label={p.name + ' 加入或移出方案'}
                      aria-pressed={plans.some((x) => x.id === p.id)}
                      onClick={() => toggle(p)}
                    >
                      {plans.some((x) => x.id === p.id) ? '✓' : '＋'}
                    </button>
                  </article>
                ))}
              </div>
              <div className="evidence">
                <div className="evHead">
                  <h2>
                    {selected.name} <span>/ 服务手册</span>
                  </h2>
                  <button onClick={() => open('source')}>查看原文 ↗</button>
                </div>
                <div className="tabs">
                  {topicList.map((t) => (
                    <button
                      key={t}
                      disabled={busy}
                      aria-pressed={t === topic}
                      onClick={() => {
                        setTopic(t)
                        setState({ ...state, topic: t, selected: selected.id })
                      }}
                    >
                      {topics[t]}
                    </button>
                  ))}
                </div>
                <p>{selected.manual[topic]}</p>
                <small>
                  {selected.id}　/　§ 0{topicList.indexOf(topic) + 1}　{topics[topic]}
                </small>
              </div>
            </>
          )}
        </section>
      </main>
      <footer>
        <span>{online && <a href="../">作品集　/　</a>}示例商品与模拟服务条款</span>
        <a href="https://github.com/Halcyon0804/product-advisor">GitHub ↗</a>
      </footer>
      <dialog ref={modal} aria-label="选品工具">
        <div className="dialogTitle">
          <h2>
            {dialog === 'plans'
              ? '我的方案'
              : dialog === 'criteria'
                ? '调整选购条件'
                : selected?.name + ' · 服务手册'}
          </h2>
          <button aria-label="关闭" onClick={() => modal.current?.close()}>
            ×
          </button>
        </div>
        {dialog === 'plans' ? (
          <>
            {plans.map((p) => (
              <Selection key={p.id} item={p} remove={() => toggle(p)} />
            ))}
            {!plans.length ? (
              <p>点击机型价格旁的「＋」添加商品。清单保存在当前浏览器。</p>
            ) : (
              <>
                <p>
                  商品合计 <b>{money(total)}</b>，另计安装及材料费。
                </p>
                <button className="primary" onClick={download}>
                  导出选购清单
                </button>
              </>
            )}
            {error && <p>{error}</p>}
          </>
        ) : dialog === 'source' ? (
          topicList.map((t, i) => (
            <section key={t} className={'source ' + (t === topic ? 'current' : '')}>
              <b>
                § 0{i + 1}　{topics[t]}
              </b>
              <p>{selected?.manual[t]}</p>
            </section>
          ))
        ) : (
          <form
            className="fields"
            key={JSON.stringify(state)}
            onSubmit={(e) => {
              e.preventDefault()
              const data = new FormData(e.currentTarget)
              const fresh = {
                ...state,
                budget: Number(data.get('budget')),
                width: Number(data.get('width')),
                dry: data.has('dry'),
                free: data.has('free'),
                selected: '',
                topic: undefined,
              }
              modal.current?.close()
              send(
                '筛选' +
                  kinds[state.kind] +
                  '，' +
                  (fresh.budget ? '预算 ' + fresh.budget + ' 元' : '不限预算') +
                  '，' +
                  (fresh.width ? '宽度 ' + fresh.width + ' cm' : '不限宽度') +
                  (fresh.dry ? '，要烘干' : '') +
                  (fresh.free ? '，只看包安装' : ''),
                fresh,
              )
            }}
          >
            <label>
              最高预算（元）
              <input
                name="budget"
                type="number"
                defaultValue={state.budget || ''}
                placeholder="不限"
                min="1"
                max="100000"
              />
            </label>
            <label>
              机身宽度上限（cm）
              <input
                name="width"
                type="number"
                defaultValue={state.width || ''}
                placeholder="不限"
                min="1"
                max="1000"
                step="0.1"
              />
            </label>
            {state.kind === 'washer' && (
              <label>
                <input type="checkbox" name="dry" defaultChecked={state.dry} /> 需要烘干
              </label>
            )}
            <label>
              <input type="checkbox" name="free" defaultChecked={state.free} /> 仅显示标准安装免费
            </label>
            <button className="primary">应用条件</button>
          </form>
        )}
      </dialog>
    </div>
  )
}
