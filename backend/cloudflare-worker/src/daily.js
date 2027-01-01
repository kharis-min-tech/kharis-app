// A suggested calendar only. The app always reads Studio first.
// Keep yesterday and 89 earlier picks, and publish a month ahead.
export function dailyCalendar(messages, previous = {}, now = new Date()) {
  const day = 86400000;
  const today = Math.floor(now.getTime() / day);
  const key = n => new Date(n * day).toISOString().slice(0, 10);
  const full = messages.filter(m => m && m.id && m.title?.trim?.() &&
    (!m.duration || Number(m.duration) >= 180) && !/#short/i.test(m.title));
  const latest = [...full].sort((a,b) => String(b.date_preached || '').localeCompare(String(a.date_preached || '')))[0];
  const ids = [...new Set(full.filter(m => m.id !== latest?.id &&
    /^https?:\/\/[^/\s]+\//i.test(m.audio_url || '')).map(m => String(m.id)))].sort();
  if (!ids.length) return {};
  const calendar = {};
  const recent = [];
  for (let n = today - 90; n <= today + 31; n++) {
    const date = key(n);
    let id = previous?.[date];
    if (n >= today) {
      const blocked = new Set(recent.slice(-Math.min(90, ids.length - 1)));
      if (!ids.includes(id) || blocked.has(id)) {
        const stride = ids.length % 97 ? 97 : 1;
        const start = (n - Date.UTC(2026,0,1)/day) * stride;
        for (let i=0; i<ids.length; i++) {
          const next = ids[((start + i) % ids.length + ids.length) % ids.length];
          if (!blocked.has(next)) { id = next; break; }
        }
      }
    }
    if (typeof id === 'string') { calendar[date] = id; recent.push(id); }
  }
  return calendar;
}
