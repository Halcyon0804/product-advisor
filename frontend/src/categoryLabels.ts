export const CATEGORY_LABELS: Record<string, string> = {
  fridge: '冰箱',
  ac: '百万空调',
  washer: '洗衣机',
  tv: '电视',
};

export function formatCategoryLabel(value: unknown): string {
  if (value === null || value === undefined) return '商品';
  const key = String(value);
  return CATEGORY_LABELS[key] ?? key;
}
