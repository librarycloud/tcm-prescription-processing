import { getLegalDocs } from '../api/auth';

export function parseLegalMarkdown(markdown) {
  const raw = String(markdown || '').trim();
  if (!raw) return [];
  const lines = raw.split(/\r?\n/);
  const blocks = [];
  lines.forEach((line) => {
    const trimmed = line.trim();
    if (!trimmed) return;
    if (/^#{1}\s+/.test(trimmed)) {
      blocks.push({ type: 'title', text: trimmed.replace(/^#\s+/, '') });
    } else if (/^#{2,3}\s+/.test(trimmed)) {
      blocks.push({ type: 'heading', text: trimmed.replace(/^#{2,3}\s+/, '') });
    } else if (/^[-*•]\s+/.test(trimmed)) {
      blocks.push({ type: 'item', text: trimmed.replace(/^[-*•]\s+/, '').replace(/\*\*(.*?)\*\*/g, '$1') });
    } else {
      blocks.push({ type: 'paragraph', text: trimmed.replace(/\*\*(.*?)\*\*/g, '$1') });
    }
  });
  return blocks;
}

export async function loadRemoteLegalBlocks(fieldKey) {
  try {
    const data = await getLegalDocs();
    const content = data?.[fieldKey] || '';
    return parseLegalMarkdown(content);
  } catch (e) {
    return [];
  }
}
