import { beforeEach, describe, expect, it, vi } from 'vitest'
import * as jf from '../src/api/jellyfin.js'

// A small universe in the universe job's format (server/universes.py, "HevyfinStory"): a
// film, a show's season as a mini series, a cut of another season with its own poster, and a
// film the list doesn't mention yet.
const story = [
  { ids: ['m1'], title: 'Film One', date: '2010-05-01', group: 'Phase One' },
  { series: 's1', kind: 'season', ids: ['e1', 'e2'], title: 'Leviathan', code: 'Season 1', date: '2015-01-06', mini: true, previously: 'Earlier on…', group: 'TV' },
  { series: 's1', kind: 'cut', ids: ['e3'], title: 'The Cut', code: 'S2 · E1', date: '2005-02-01', art: { id: 'e3', tag: 'box' } },
]
const box = { Id: 'box', Name: 'Test Universe', Type: 'BoxSet', ProviderIds: { HevyfinStory: JSON.stringify(story) } }
const films = [
  { Id: 'm1', Name: 'Film One', Type: 'Movie', PremiereDate: '2010-05-01' },
  { Id: 's1', Name: 'Show', Type: 'Series', PremiereDate: '2004-01-01' },
  { Id: 'm2', Name: 'Film Two', Type: 'Movie', PremiereDate: '2020-01-01', Tags: ['group:Test Universe:Phase Two'] },
]
const items = {
  e1: { Id: 'e1', SeasonId: 'season1', Type: 'Episode', UserData: { Played: true } },
  e2: { Id: 'e2', SeasonId: 'season1', Type: 'Episode', UserData: { Played: false } },
  e3: { Id: 'e3', SeasonId: 'season2', Type: 'Episode' },
  season1: { Id: 'season1', Type: 'Season', Overview: 'Season one.' },
  season2: { Id: 'season2', Type: 'Season' },
}

beforeEach(() => {
  globalThis.fetch = vi.fn(async (url) => {
    const ids = new URL(url).searchParams.get('ids')?.split(',') || []
    return { ok: true, status: 200, text: async () => JSON.stringify({ Items: ids.map((i) => items[i]).filter(Boolean) }) }
  })
})

describe('universeStops', () => {
  it('in story order: the list as it goes, then titles it does not mention', async () => {
    const stops = await jf.universeStops(box, films, { story: true })
    expect(stops.map((s) => s.title)).toEqual(['Film One', 'Leviathan', 'The Cut', 'Film Two'])
    expect(stops[3].group).toBe('Phase Two') // from the title's own tag
  })

  it('by release: sorted by each stop’s date', async () => {
    const stops = await jf.universeStops(box, films, { story: false })
    expect(stops.map((s) => s.title)).toEqual(['The Cut', 'Film One', 'Leviathan', 'Film Two'])
  })

  it('a season stop is a mini series of its own episodes; a cut keeps its own poster', async () => {
    const [, season, cut] = await jf.universeStops(box, films, { story: true })
    expect(jf.isPart(season)).toBe(true)
    expect(season).toMatchObject({ mini: true, previously: 'Earlier on…', group: 'TV', box: 'box' })
    expect(season.season.Id).toBe('season1')
    expect(jf.nextPart(season).Id).toBe('e2') // the first one not watched
    expect(jf.stopPlayed(season)).toBe(false)
    expect(jf.stopRoute(season)).toBe('/item/season1?in=box')
    expect(cut.art).toEqual({ id: 'e3', tag: 'box' })
    expect(jf.stopPoster(cut)).toContain('/Items/e3/Images/Box?tag=box')
  })

  it('a collection without a list gets a stop per title', async () => {
    const plain = { ...box, ProviderIds: {} }
    const stops = await jf.universeStops(plain, films)
    expect(stops.map((s) => s.item.Id)).toEqual(['m1', 's1', 'm2'])
    expect(stops.every((s) => !jf.isPart(s))).toBe(true)
  })

  it('an anime by arcs: hundreds of episodes in batches, and each arc opens as its own', async () => {
    const all = { n: { Id: 'n', Name: 'Star Ronin', Type: 'Series' }, ns1: { Id: 'ns1', Type: 'Season' } }
    for (let i = 1; i <= 297; i++) all[`n${i}`] = { Id: `n${i}`, Type: 'Episode', SeriesId: 'n', SeasonId: 'ns1' }
    const arc = (title, a, b) => ({ series: 'n', kind: 'cut', mini: true, title, code: `Episodes ${a}–${b}`, ids: Array.from({ length: b - a + 1 }, (_, i) => `n${a + i}`) })
    const arcs = { Id: 'arcs', Name: 'Star Ronin', Type: 'BoxSet', ProviderIds: { HevyfinStory: JSON.stringify([arc('The Harbour', 1, 19), arc('The Crème Trial', 20, 297)]) } }
    const asked = []
    globalThis.fetch = vi.fn(async (url) => {
      const u = new URL(url), ids = u.searchParams.get('ids')?.split(','), one = u.pathname.match(/\/Items\/(\w+)$/)?.[1]
      if (ids) asked.push(ids.length)
      const body = one ? (one === 'arcs' ? arcs : all[one]) : { Items: ids ? ids.map((i) => all[i]).filter(Boolean) : [all.n] }
      return { ok: true, status: 200, text: async () => JSON.stringify(body) }
    })
    const stops = await jf.universeStops(arcs, [all.n], { story: true })
    expect(stops.map((s) => s.parts.length)).toEqual([19, 278])
    expect(Math.max(...asked)).toBeLessThanOrEqual(100)
    expect(stops.map(jf.stopRoute)).toEqual(['/item/n1?in=arcs', '/item/n20?in=arcs'])
    expect((await jf.onPath(all.n20, 'arcs')).PathStop.title).toBe('The Crème Trial')
    expect(await jf.onPath(all.n21, 'arcs')).toBeNull()
    expect((await jf.nextInUniverse('arcs', all.n19, { story: true })).Id).toBe('n20')
  })

  it('search finds arcs by show, chapter or name, in the show’s place', async () => {
    const arc = (show, title, first, group = show) => ({ arc: true, kind: 'cut', mini: true, ids: [first], series: `id-${show}`, show, title, group, code: 'Episodes 1–2', art: { id: first, tag: 't' } })
    const coll = (Id, stops) => ({ Id, Name: Id, Type: 'BoxSet', Tags: ['franchise'], ProviderIds: { HevyfinStory: JSON.stringify(stops) } })
    const Items = [
      coll('roninbox', [arc('Star Ronin', 'The Crème Trial', 'n20'), arc('Star Ronin Returns', "Rook's Siege", 's152')]),
      coll('frostbox', [arc('Frostblade', 'The Last Frost', 'b367', 'Thousand-Day Winter')]),
      coll('universe', story), // no arcs: its shows stay in the results
    ]
    jf.forget()
    globalThis.fetch = vi.fn(async () => ({ ok: true, status: 200, text: async () => JSON.stringify({ Items }) }))
    const titles = async (q) => (await jf.searchArcs(q)).arcs.map((a) => a.title)
    expect(await titles('star ronin')).toEqual(['The Crème Trial', "Rook's Siege"])
    expect(await titles('Star Ronin Returns')).toEqual(["Rook's Siege"])
    expect(await titles('creme')).toEqual(['The Crème Trial'])
    expect(await titles('rooks siege')).toEqual(["Rook's Siege"])
    expect(await titles('thousand day winter')).toEqual(['The Last Frost'])
    expect(await titles('film one')).toEqual([])
    const { arcs, shows } = await jf.searchArcs('frostblade')
    expect(jf.stopRoute(arcs[0])).toBe('/item/b367?in=frostbox')
    expect(jf.stopPoster(arcs[0])).toContain('/Items/b367/Images/Box')
    expect([...shows]).toEqual(['id-Star Ronin', 'id-Star Ronin Returns', 'id-Frostblade'])
  })
})
