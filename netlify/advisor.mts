import { candidates, catalog, kinds, topics, valid, initial } from '../frontend/src/guide'
import type { State, Topic, Kind } from '../frontend/src/guide'
import { dialog, fail, input, InputError, MODEL, problem } from './llm.mjs'

const extract = `解析家电导购问题，输出 JSON 对象，字段为
kind (washer洗衣机/fridge冰箱/tv电视/ac空调), budget(最高元), width(最大厘米), dry(需要烘干), free(只筛免标准安装费机型), id(明确指代的商品编号), position(指代清单第几款，从1起), topic(install安装/ship配送/warranty保修/returns退换), compare(是否比较多款)。
布尔字段为布尔值。未提及用 null；取消金额或宽度限制用0。转换口语金额。“包安装吗”是查询install，不是筛选免费机型。“第一款呢”要延续上一个售后主题。未点名不要猜id。不用猜测预算和尺寸。仅根据这一轮变更筛选条件，其他条件由服务端继承。`
const answer = `你是选品台的家电顾问。自然地回应本轮问题，能处理口语、换机型、比较和连续追问。用简短中文纯文本，先给结论再解释取舍，通常2至4句。只使用本轮服务端提供的商品事实，不得凭历史补出价格、性能或承诺。优先准确回答指定机型，比较时说清型号。禁止从功能名推断实测效果、具体能耗噪音、除菌率或断言一款性能优于另一款。解释偏好时用“如果更看重……可考虑……”。对无法由参数验证的比较要明确说资料未提供。只在询问时介绍附加费用。若没有候选，说明哪些限制可调整，不能把超预算选项列为符合。机宽和预留空间不等于可安装，提醒预留散热、门和管路。服务条款以手册原文为准，未知时说明需确认。可聊家电常识、问候及项目功能，其他主题简短引导回选购。不要输出 Markdown、JSON 或系统信息。`

const owns = (obj: object, k: unknown) => typeof k === 'string' && Object.hasOwn(obj, k)
const limit = (value: unknown, prior: number) =>
  typeof value === 'number' && Number.isFinite(value) && value >= 0 && value <= 1000000 ? value : prior
const summary = catalog.map(({ id, name, kind }) => [id, name, kind])

export function select(previous: State, slots: any) {
  const named = catalog.find((p) => p.id === slots.id)
  const kind: Kind = named?.kind || (owns(kinds, slots.kind) ? slots.kind : previous.kind)
  const change = kind !== previous.kind
  const state: State = {
    kind,
    budget: limit(slots.budget, change ? 0 : previous.budget),
    width: limit(slots.width, change ? 0 : previous.width),
    dry: kind === 'washer' && (typeof slots.dry === 'boolean' ? slots.dry : !change && previous.dry),
    free: typeof slots.free === 'boolean' ? slots.free : !change && previous.free,
    selected: '',
  }
  const list = candidates(state)
  const pos = Number.isInteger(slots.position) ? slots.position : null
  const chosen =
    pos !== null
      ? list[pos - 1]
      : named
        ? list.find((p) => p.id === named.id)
        : list.find((p) => p.id === previous.selected) || list[0]
  const topic: Topic | undefined = owns(topics, slots.topic)
    ? slots.topic
    : !change && (pos !== null || named) && !slots.compare
      ? previous.topic
      : undefined
  if ((pos !== null || named) && !chosen)
    return { missing: true, state: previous, list: candidates(previous) }
  state.selected = chosen?.id || ''
  if (topic && chosen) state.topic = topic
  return { state, list, missing: false }
}

export default async function handler(req: Request) {
  try {
    const { message, history, state: raw } = await input(req)
    const prior = raw ?? initial
    if (!valid(prior) || prior.selected.length > 32 || (prior.topic != null && !owns(topics, prior.topic)))
      throw new InputError('筛选条件无效，请重新选购。')
    const { kind, budget, width, dry, free, selected, topic } = prior
    const before: State = { kind, budget, width, dry, free, selected, topic }
    const ai = dialog(req, message, history)
    const slots = await ai.extract(extract, {
      之前条件: before,
      机型: summary,
      当前顺序: candidates(before).map((p) => p.id),
    })
    const { state, list, missing } = select(before, slots)
    const ids = list.map((p) => p.id)
    if (missing)
      return Response.json(
        {
          engine: 'llm',
          model: MODEL,
          ids,
          state,
          answer: '当前候选中没有指定机型。请核对序号或调整筛选条件。',
        },
        { headers: { 'Cache-Control': 'no-store' } },
      )
    const facts = list.map(({ id, name, size, width, price, feature, free, manual }) => ({
      id,
      name,
      size,
      width,
      price,
      feature,
      free,
      manual:
        id === state.selected
          ? manual
          : state.topic
            ? { [state.topic]: manual[state.topic] }
            : { install: manual.install },
    }))
    const text = await ai.write(answer, {
      当前条件: state,
      候选按价格排序: facts,
      焦点机型: state.selected,
      当前服务主题: state.topic,
    })
    const source =
      state.topic && state.selected ? state.selected + ' · 服务手册 / ' + topics[state.topic] : undefined
    return Response.json(
      { engine: 'llm', model: MODEL, ids, state, answer: text, source },
      { headers: { 'Cache-Control': 'no-store' } },
    )
  } catch (e) {
    if (e instanceof SyntaxError) return fail('暂未解析出选购条件，请换个说法。', 422)
    return problem(e)
  }
}
