// How often a broken HLS stream may be picked up again: a few times in one spot, then it's an
// error on the screen. Playing on well past the last failure starts the count over.
export function recovery(limit, away = 60) {
  let tries = 0, last = null
  /** Whether to try again at [pos] seconds. */
  return (pos) => {
    if (last !== null && Math.abs(pos - last) > away) tries = 0
    last = pos
    return ++tries <= limit
  }
}
