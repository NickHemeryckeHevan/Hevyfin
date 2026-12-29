import { beforeEach, describe, expect, it, vi } from 'vitest'

// Two people on one browser, the first with a PIN; [server] answers per path.
let s, jf, seerr, dlg, rows, calls, server
const reply = (body = {}, status = 200) => ({ ok: status < 400, status, text: async () => JSON.stringify(body) })
const tick = () => new Promise((r) => setTimeout(r))
const asked = (path) => calls.filter((c) => c.path.endsWith(path))

async function open(profiles = ['u1', 'u2'], current = 'u1', pins = { u1: '1234' }) {
  vi.resetModules()
  s = await import('../src/state/session.js')
  jf = await import('../src/api/jellyfin.js')
  seerr = await import('../src/api/seerr.js')
  dlg = await import('../src/dialog.js')
  rows = await import('../src/state/rows.js')
  localStorage.setItem('hevyfin.imported', 'true')
  localStorage.setItem('hevyfin.profiles', JSON.stringify(profiles.map((id) => ({ id, name: `Name ${id}`, token: `t-${id}`, ...(pins[id] ? { pin: s.hashPin(id, pins[id]) } : {}) }))))
  if (current) localStorage.setItem('hevyfin.session', JSON.stringify({ userId: current, userName: `Name ${current}`, token: `t-${current}` }))
  await s.start()
  await tick()
}
const type = (value, ok = true) => {
  dlg.dialog.value.value = value
  dlg.answer(ok)
}

beforeEach(() => {
  localStorage.clear()
  calls = []
  server = {}
  globalThis.fetch = vi.fn(async (url, { method, headers } = {}) => {
    const path = new URL(url).pathname
    calls.push({ path, method, auth: headers?.Authorization || '' })
    const hit = Object.keys(server).find((p) => path.endsWith(p))
    return hit ? server[hit](url) : reply({ Items: [] })
  })
})

describe('PIN', () => {
  it('no way back past the picker at the start, or into a locked profile', async () => {
    await open()
    expect(s.choosing.value).toBe(true)
    expect(s.canGoBack.value).toBe(false)
    await s.switchTo(s.profiles.value[0]) // PIN given
    s.choosing.value = true // "Switch profile"
    expect(s.canGoBack.value).toBe(false)
    await s.switchTo(s.profiles.value[1])
    s.choosing.value = true
    expect(s.canGoBack.value).toBe(true) // open already, and not locked
  })

  it('a reload asks again, also with one profile', async () => {
    await open(['u1'])
    expect(s.choosing.value).toBe(true)
    expect(s.canGoBack.value).toBe(false)
    await open(['u1'], 'u1', {})
    expect(s.choosing.value).toBe(false)
  })

  it('is hidden while typing, and only the right one counts', async () => {
    await open()
    const p = s.profiles.value[0]
    for (const [pin, ok, result] of [['1234', true, true], ['9999', true, false], ['', true, false], ['1234', false, false]]) {
      const given = s.pinGiven(p, 'PIN')
      expect(dlg.dialog.value.secret).toBe(true)
      type(pin, ok)
      expect(await given).toBe(result)
    }
    expect(await s.pinGiven(s.profiles.value[1], 'PIN')).toBe(true) // none set
  })

  it('an empty answer removes it; elsewhere empty still means cancelled', async () => {
    await open()
    let a = dlg.ask({ title: 'PIN', value: '', secret: true, empty: true })
    type(' ')
    expect(await a).toBe('')
    s.setPin(s.profiles.value[0], '')
    expect(s.profiles.value[0].pin).toBeUndefined()
    a = dlg.ask({ title: 'PIN', value: '', empty: true })
    type('', false)
    expect(await a).toBeNull()
    a = dlg.ask({ title: 'Name', value: '' })
    type('')
    expect(await a).toBeNull()
  })
})

describe('signing in', () => {
  it('a wrong password leaves the current profile signed in', async () => {
    await open()
    server['/AuthenticateByName'] = () => reply({}, 401)
    await expect(s.login('new', 'wrong')).rejects.toThrow('Wrong username or password')
    expect(s.session.value.userId).toBe('u1')
    expect(s.profiles.value).toHaveLength(2)
    expect(asked('/AuthenticateByName')[0].auth).not.toContain('Token')
  })

  it('a late "signed out" for the last profile does not sign out the next', async () => {
    await open()
    let answer
    server['/slow'] = () => new Promise((r) => (answer = r))
    const old = jf.get('/slow').catch((e) => e)
    await tick()
    await s.switchTo(s.profiles.value[1])
    answer(reply({}, 401))
    expect((await old).status).toBe(401)
    expect(s.session.value.userId).toBe('u2')
    server['/now'] = () => reply({}, 401)
    await jf.get('/now').catch(() => {})
    expect(s.session.value).toBeNull() // its own still does
  })
})

describe('Seerr', () => {
  it('stays signed in when you pick yourself, not when it is someone else', async () => {
    server['/auth/me'] = () => reply({ jellyfinUserId: 'U-1' })
    await open()
    expect(seerr.seerrReady.value).toBe(true)
    await s.switchTo(s.profiles.value[0])
    expect(asked('/auth/logout')).toHaveLength(0)
    expect(s.choosing.value).toBe(false)
    await s.switchTo(s.profiles.value[1])
    expect(asked('/auth/logout')).toHaveLength(1)
    expect(seerr.seerrReady.value).toBe(false)
  })

  it('a session left by another profile is ended, not used', async () => {
    server['/auth/me'] = () => reply({ jellyfinUserId: 'u2' })
    await open()
    await tick()
    expect(seerr.seerrReady.value).toBe(false)
    expect(asked('/auth/logout')).toHaveLength(1)
  })

  it('a check from before a switch does not sign anyone in', async () => {
    let answer
    server['/auth/me'] = () => new Promise((r) => (answer = r))
    await open()
    await s.switchTo(s.profiles.value[1])
    answer(reply({ jellyfinUserId: 'u1' }))
    await tick()
    expect(seerr.seerrReady.value).toBe(false)
  })

  it('what needs it runs once it is ready', async () => {
    await open()
    seerr.seerrReady.value = false
    const fn = vi.fn()
    seerr.whenReady(fn)
    expect(fn).not.toHaveBeenCalled()
    seerr.seerrReady.value = true
    await tick()
    expect(fn).toHaveBeenCalledTimes(1)
  })
})

describe('each profile its own', () => {
  it('collections: not the last profile’s, also when they arrive after the switch', async () => {
    let late
    server['/Items'] = (url) => {
      const u = new URL(url).searchParams
      if (u.get('userId') === 'u1' && (u.get('includeItemTypes') || '').includes('BoxSet')) return new Promise((r) => (late = () => r(reply({ Items: [{ Id: 'one', Name: 'One Collection', Type: 'BoxSet' }] }))))
      return reply({ Items: [{ Id: 'two', Name: 'Two Collection', Type: 'BoxSet' }] })
    }
    await open()
    const first = jf.collections()
    await tick()
    await s.switchTo(s.profiles.value[1])
    late()
    expect((await first).map((c) => c.Id)).toEqual(['one'])
    expect((await jf.collections()).map((c) => c.Id)).toEqual(['two'])
  })

  it('a Home row that loaded for the last profile is not kept for this one', async () => {
    await open()
    rows.keep('resume', [{ Id: 'a' }], 'u1')
    await s.switchTo(s.profiles.value[1])
    rows.keep('resume', [{ Id: 'late' }], 'u1')
    expect(rows.cached('resume')).toBeNull()
    expect(JSON.parse(localStorage.getItem('hevyfin.rows.u1')).resume).toEqual([{ Id: 'a' }])
  })
})

describe('a closing page', () => {
  it('reports the stop and ends the conversion at once', async () => {
    await open()
    calls = []
    globalThis.fetch = vi.fn((url, o) => (calls.push({ path: new URL(url).pathname, method: o.method, keepalive: o.keepalive }), new Promise(() => {})))
    jf.reportStop('i', { source: { Id: 'i', TranscodingUrl: '/x' }, playSessionId: 'p', transcode: true }, 5, true)
    expect(calls.map((c) => [c.method, c.keepalive])).toEqual([['POST', true], ['DELETE', true]])
  })
})
