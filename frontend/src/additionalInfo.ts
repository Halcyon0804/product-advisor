import type { AdditionalInfo, AdditionalWarranty, AdditionalProduct, ClauseSource } from './types';

export function normalizeAdditionalInfo(raw: unknown): AdditionalInfo[] {
  if (!raw) return [];
  if (Array.isArray(raw)) {
    if (looksLikeWarranties(raw)) return warrantyInfo(raw);
    return productInfo(raw, inferProductTitle(raw));
  }
  if (typeof raw !== 'object') return [];

  const record = raw as Record<string, unknown>;
  const wrappedSources = record.clause_sources ?? record.sources;
  if (wrappedSources) {
    return sourceInfo(wrappedSources);
  }

  const wrappedProducts = record.plan_items ?? record.candidate_products ?? record.candidates_products;
  if (wrappedProducts) {
    return productInfo(wrappedProducts, record.plan_items ? '推荐方案产品' : '候选产品');
  }

  const wrappedWarranties = record.warranties ?? record.warranty_items;
  if (wrappedWarranties) {
    return warrantyInfo(wrappedWarranties);
  }

  if (looksLikeWarranty(record)) {
    return warrantyInfo([record]);
  }

  return sourceInfo(record);
}

function sourceInfo(raw: unknown): AdditionalInfo[] {
  const sources = normalizeSources(raw);
  return sources.length ? [{ type: 'clause_sources', sources }] : [];
}

function productInfo(raw: unknown, title: string): AdditionalInfo[] {
  const products = normalizeProducts(raw);
  return products.length ? [{ type: 'products', title, products }] : [];
}

function warrantyInfo(raw: unknown): AdditionalInfo[] {
  const warranties = normalizeWarranties(raw);
  return warranties.length ? [{ type: 'warranties', title: '质保凭证信息', warranties }] : [];
}

function normalizeSources(raw: unknown): ClauseSource[] {
  const entries: Array<[string | undefined, unknown]> = Array.isArray(raw)
    ? raw.map((item) => [undefined, item])
    : Object.entries(raw as Record<string, unknown>);
  return entries
    .filter((entry): entry is [string | undefined, Record<string, unknown>] =>
      Boolean(entry[1]) && typeof entry[1] === 'object',
    )
    .map(([sourceId, item]) => ({
      ...item,
      source_id: String(item.source_id ?? sourceId ?? ''),
    }))
    .filter((item) => item.source_id);
}

function normalizeProducts(raw: unknown): AdditionalProduct[] {
  if (!Array.isArray(raw)) return [];
  return raw.filter((item): item is AdditionalProduct => Boolean(item) && typeof item === 'object');
}

function normalizeWarranties(raw: unknown): AdditionalWarranty[] {
  if (!Array.isArray(raw)) return [];
  return raw.filter((item): item is AdditionalWarranty =>
    Boolean(item) && typeof item === 'object' && looksLikeWarranty(item as Record<string, unknown>),
  );
}

function looksLikeWarranties(items: unknown[]): boolean {
  return items.some((item) =>
    Boolean(item) && typeof item === 'object' && looksLikeWarranty(item as Record<string, unknown>),
  );
}

function looksLikeWarranty(record: Record<string, unknown>): boolean {
  return Boolean(record.warranty_no || record.effective_at || record.coverage_snapshot || record.warranty_snapshot);
}

function inferProductTitle(items: unknown[]): string {
  const first = items.find((item) => Boolean(item) && typeof item === 'object') as
    | Record<string, unknown>
    | undefined;
  return first?.product_id ? '推荐方案产品' : '候选产品';
}

export function attachInfoToLastAssistantMessage<T extends { role: string; additionalInfo?: AdditionalInfo[] }>(
  messages: T[],
  info: AdditionalInfo[],
): T[] {
  if (info.length === 0) return messages;
  for (let index = messages.length - 1; index >= 0; index -= 1) {
    if (messages[index].role === 'assistant') {
      const next = [...messages];
      next[index] = {
        ...messages[index],
        additionalInfo: [...(messages[index].additionalInfo ?? []), ...info],
      };
      return next;
    }
  }
  return messages;
}
