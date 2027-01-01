import products from './catalog.json'

export const kinds = { washer: '洗衣机', fridge: '冰箱', tv: '电视', ac: '空调' }
export const topics = { install: '安装收费', returns: '退换条件', ship: '配送范围', warranty: '保修期限' }
export type Product = (typeof products)[number]
export type Kind = keyof typeof kinds
export type Topic = keyof typeof topics
export type Filters = { kind: Kind; budget: number; width: number; dry: boolean; free: boolean }
export type State = Filters & { selected: string; topic?: Topic }
export type Result = { state: State; ids: string[]; answer: string; source?: string; engine?: string; model?: string }
export const initial: State = {
  kind: 'washer',
  budget: 4000,
  width: 60,
  dry: true,
  free: false,
  selected: 'W10',
}
export const amount = (n: number) => n.toLocaleString('zh-CN')
export const catalog = products
export const byId = (id: string) => products.find((p) => p.id === id)!
export const valid = (s: State) =>
  s &&
  Object.prototype.hasOwnProperty.call(kinds, s.kind) &&
  typeof s.selected === 'string' &&
  typeof s.dry === 'boolean' &&
  typeof s.free === 'boolean' &&
  [s.budget, s.width].every((n) => Number.isFinite(n) && n >= 0 && n <= 1000000) &&
  (!s.topic || Object.prototype.hasOwnProperty.call(topics, s.topic))

export function candidates(s: Filters) {
  return products
    .filter(
      (p) =>
        p.kind === s.kind &&
        (!s.budget || p.price <= s.budget) &&
        (!s.width || p.width <= s.width) &&
        (!s.free || p.free) &&
        (!s.dry || p.feature.includes('洗烘')),
    )
    .sort((a, b) => a.price - b.price)
    .slice(0, 3)
}

export function interpret(raw: string, prev: State) {
  const q = raw
    .normalize('NFKC')
    .replace(/[\s,，]/g, '')
    .replace(/三千五/g, '3500')
    .replace(/四千/g, '4000')
    .replace(/三千/g, '3000')
    .replace(/五千/g, '5000')
  const kind: Kind | undefined = /冰箱|冷藏/.test(q)
    ? 'fridge'
    : /电视|TV/i.test(q)
      ? 'tv'
      : /空调/.test(q)
        ? 'ac'
        : /洗衣|洗烘|烘干/.test(q)
          ? 'washer'
          : undefined
  const topic: Topic | undefined = /退货|退换|换货|能退|退吗|退回/.test(q)
    ? 'returns'
    : /保修|维修|质保|报修/.test(q)
      ? 'warranty'
      : /安装|材料|管费|排水|挂架|铜管/.test(q)
        ? 'install'
        : /送货|配送|运费|上楼|包邮/.test(q)
          ? 'ship'
          : undefined
  const pos = q.match(/第([一二两三四五六七八九\d]+)/)?.[1]
  const index = pos
    ? /^\d+$/.test(pos)
      ? Number(pos)
      : '一二三四五六七八九'.indexOf(pos.replace('两', '二')) + 1
    : undefined
  const width = q.match(/(\d+(?:\.\d+)?)(?:厘米|公分|cm)/i)?.[1]
  const budget = q.replace(/\d+(?:\.\d+)?(?:厘米|cm|公分)/gi, '').match(/(\d{3,7})(?!\d)/)?.[1]
  const clear = /不限条件|全部|清除条件|所有/.test(q)
  const explicitBudget = q.match(/(?:预算|不超过|低于)(\d{1,2})元/)?.[1]
  const changed = kind && kind !== prev.kind
  const freeOnly = /只看.*(包安装|免费安装)|只要.*包安装|免安装费的/.test(q)
  const update = Boolean(
    clear ||
      changed ||
      budget ||
      width ||
      freeOnly ||
      /推荐|找一|改成|不需要烘干|想买|换一批|要烘干|筛选/.test(q),
  )
  const next: State = {
    ...prev,
    kind: kind || prev.kind,
    budget:
      budget || explicitBudget
        ? Number(budget || explicitBudget)
        : clear || changed || q.includes('不限预算')
          ? 0
          : prev.budget,
    width: width ? Number(width) : clear || changed || q.includes('不限宽度') ? 0 : prev.width,
    dry:
      (kind || prev.kind) === 'washer' &&
      !/不用烘干|不需要烘干|单洗/.test(q) &&
      (/洗烘|烘干/.test(q) || (!clear && prev.dry)),
    free: freeOnly || (!clear && !changed && prev.free),
  }
  const items = candidates(next)
  const named = items.find(
    (p) => q.includes(p.name.replace(/\s/g, '')) || new RegExp('\\b' + p.id + '\\b', 'i').test(q),
  )
  const chosen =
    index !== undefined
      ? items[index - 1]
      : named || (!update && items.find((p) => p.id === prev.selected)) || items[0]
  const intent = /转人工|找人工|投诉/.test(q)
    ? 'handoff'
    : /你好|谢谢|再见|您好/.test(q) && q.length < 6
      ? 'social'
      : freeOnly
        ? 'search'
        : topic
          ? 'clause'
          : index !== undefined || named
            ? prev.topic
              ? 'clause'
              : 'detail'
            : /对比|区别|哪款便宜|比较/.test(q)
              ? 'compare'
              : update || kind || /预算|看看|选购|筛选/.test(q)
                ? 'search'
                : 'unknown'
  return {
    intent,
    state: {
      ...next,
      selected: chosen?.id || '',
      topic: intent === 'clause' ? topic || prev.topic : undefined,
    },
    index,
  }
}

export function consult(message: string, previous: State): Result {
  const { intent, state } = interpret(message, previous)
  const list = candidates(state),
    ids = list.map((p) => p.id)
  const keep = (answer: string): Result => ({
    state: previous,
    ids: candidates(previous).map((p) => p.id),
    answer,
  })
  if (intent === 'social') return keep('你好。告诉我家电品类、预算和预留宽度，我可以帮你筛选。')
  if (intent === 'unknown')
    return keep('请补充家电品类或具体条件。可以问「4000 元以内的洗烘一体机」或「第二款包安装吗？」')
  if (intent === 'handoff')
    return keep('请在商家订单页联系人工客服。可以把当前方案导出，附上机型和条款编号。')
  if (!list.length)
    return { state, ids, answer: '没有同时满足条件的在售机型。请放宽预算或宽度，或选择「不限条件」。' }
  if (!state.selected) return keep('当前清单只有 ' + list.length + ' 款，请按清单序号选择。')
  const p = byId(state.selected)
  if (intent === 'clause' && state.topic) {
    const key = state.topic
    return {
      state,
      ids,
      answer: p.name + ' 的' + topics[key] + '如下。' + p.manual[key],
      source: p.id + ' · 服务手册 / ' + topics[key],
    }
  }
  if (intent === 'detail')
    return {
      state,
      ids,
      answer:
        p.name +
        ' 售价 ¥' +
        amount(p.price) +
        '，机身宽 ' +
        p.width +
        ' cm，' +
        p.size +
        '，' +
        p.feature +
        '。还想了解安装还是退换？',
    }
  if (intent === 'compare')
    return {
      state,
      ids,
      answer:
        list
          .map(
            (x) =>
              x.name +
              ' ' +
              x.size +
              '，¥' +
              amount(x.price) +
              (x.free ? '，免标准安装费' : '，标准安装另收 80 元'),
          )
          .join('；') + '。',
    }
  return {
    state,
    ids,
    answer:
      '找到 ' +
      list.length +
      ' 款' +
      kinds[state.kind] +
      '，按价格从低到高排列。' +
      list[0].name +
      ' 价格最低，¥' +
      amount(list[0].price) +
      '。' +
      (list.find((x) => x.free)
        ? '如果想省下标准安装费，可选 ' + list.find((x) => x.free)!.name + '。'
        : ''),
  }
}
