// A grid that fills page by page: more() loads the next one, and straight on while there is
// still room on the screen. An error stops it until more() is asked for again.
import { ref } from 'vue'

export function pager(load, { key, room, max = 10 }) {
  const items = ref([]), loading = ref(false), error = ref('')
  let page = 0, done = false, seen = new Set(), run = 0

  async function more() {
    if (loading.value || done) return
    const mine = run
    loading.value = true
    error.value = ''
    try {
      const next = await load(page + 1)
      if (mine !== run) return
      page++
      if (!next.length || page >= max) done = true
      for (const m of next) if (!seen.has(key(m))) seen.add(key(m)), items.value.push(m)
    } catch (e) {
      if (mine === run) error.value = e.message || String(e)
    }
    if (mine !== run) return
    loading.value = false
    if (!error.value && !done && room()) more()
  }

  function reset() {
    run++
    page = 0
    done = false
    seen = new Set()
    items.value = []
    loading.value = false
    error.value = ''
  }
  return { items, loading, error, more, reset }
}
