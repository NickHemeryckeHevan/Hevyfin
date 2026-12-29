import { describe, expect, it, vi } from 'vitest'
import { pager } from '../src/lib/pages.js'
import { recovery } from '../src/lib/recover.js'

const settle = () => new Promise((r) => setTimeout(r, 5))
const opts = { key: (x) => x, room: () => true }

describe('pages of a grid', () => {
  it('stop on an error until asked again, keeping what is there', async () => {
    let broken = true
    const load = vi.fn(async (n) => {
      if (n === 2 && broken) throw new Error('No answer')
      return n > 3 ? [] : [n, n + 1]
    })
    const p = pager(load, opts)
    p.more()
    await settle()
    expect(load).toHaveBeenCalledTimes(2)
    expect(p.error.value).toBe('No answer')
    expect(p.loading.value).toBe(false)
    expect(p.items.value).toEqual([1, 2])
    broken = false
    p.more()
    await settle()
    expect(p.error.value).toBe('')
    expect(p.items.value).toEqual([1, 2, 3, 4]) // each once
    expect(load).toHaveBeenLastCalledWith(4)
  })

  it('start over: a late answer from before is dropped', async () => {
    let answer
    const p = pager(vi.fn().mockReturnValueOnce(new Promise((r) => (answer = r))).mockResolvedValueOnce(['new']).mockResolvedValue([]), opts)
    p.more()
    p.reset()
    p.more()
    answer(['old'])
    await settle()
    expect(p.items.value).toEqual(['new'])
  })
})

it('a broken stream is picked up a few times in one spot, then no more', () => {
  const again = recovery(3, 60)
  expect([again(100), again(100), again(110), again(110)]).toEqual([true, true, true, false])
  expect(again(500)).toBe(true) // it played on since
})
