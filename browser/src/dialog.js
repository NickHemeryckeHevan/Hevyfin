// The app's own small dialogs instead of the browser's prompt() and confirm():
//   if (await ask({ title: 'Delete?', ok: 'Delete', danger: true })) …
//   const name = await ask({ title: 'Rename', value: 'Old name' })   // null when cancelled
// [secret] hides what's typed (a PIN); [empty] lets OK answer '' instead of counting as cancelled.
import { ref } from 'vue'

export const dialog = ref(null)

export function ask({ title, text = '', value = null, ok = 'OK', danger = false, secret = false, empty = false }) {
  return new Promise((resolve) => {
    dialog.value = { title, text, value, ok, danger, secret, empty, resolve }
  })
}

/** Closes the dialog with OK or Cancel. */
export function answer(ok) {
  const d = dialog.value
  dialog.value = null
  if (d.value === null) return d.resolve(ok)
  const typed = d.value.trim()
  d.resolve(ok && (typed || d.empty) ? typed : null)
}
