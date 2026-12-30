import assert from 'node:assert/strict'
import fs from 'node:fs'
import test from 'node:test'
import vm from 'node:vm'

const source = fs.readFileSync(new URL('./openHelioEverywhere.js', import.meta.url), 'utf8')
const context = { URL, Set }
vm.runInNewContext(source, context)
const { buildHelioRedirectURL, isRedirectableRedditHost } = context

test('accepts standard, legacy, mobile, np, and language reddit.com subdomains', () => {
  for (const host of ['reddit.com', 'www.reddit.com', 'old.reddit.com', 'new.reddit.com', 'm.reddit.com', 'np.reddit.com', 'de.reddit.com']) {
    assert.equal(isRedirectableRedditHost(host), true, host)
  }
  assert.equal(buildHelioRedirectURL('https://np.reddit.com/r/swift/comments/abc123/title/?sort=new#c1'), 'helioapp://reddit.com/r/swift/comments/abc123/title/?sort=new#c1')
  assert.equal(buildHelioRedirectURL('https://de.reddit.com/r/swift/comments/abc123/title/'), 'helioapp://reddit.com/r/swift/comments/abc123/title/')
})

test('routes redd.it short links and /s/ share links while keeping media hosts in Safari', () => {
  assert.equal(buildHelioRedirectURL('https://redd.it/abc123'), 'helioapp://redd.it/abc123')
  assert.equal(buildHelioRedirectURL('https://de.reddit.com/r/swift/s/shareToken'), 'helioapp://reddit.com/r/swift/s/shareToken')
  assert.equal(
    buildHelioRedirectURL('https://www.reddit.com/r/swift/s/shareToken?utm_source=share'),
    'helioapp://reddit.com/r/swift/s/shareToken?utm_source=share',
  )
  for (const url of [
    'https://i.redd.it/abc123.jpg',
    'https://v.redd.it/abc123',
    'https://preview.redd.it/abc123.png',
  ]) {
    assert.equal(buildHelioRedirectURL(url), null, url)
  }
})

test('keeps explicit browser handoffs in Safari without changing ordinary redirects', () => {
  const wiki = 'https://www.reddit.com/r/swift/wiki/index?q=one#section'
  assert.equal(buildHelioRedirectURL(wiki + ':~:open-in-browser'), null)
  assert.equal(buildHelioRedirectURL(wiki + ':~:text=Swift&open-in-browser'), null)
  assert.equal(buildHelioRedirectURL('https://www.reddit.com/r/swift/#:~:open-in-browser'), null)
  assert.equal(buildHelioRedirectURL(wiki), 'helioapp://reddit.com/r/swift/wiki/index?q=one#section')
})

function navigationHarness() {
  const listeners = {}
  const event = name => ({ addListener(fn) { listeners[name] = fn } })
  const updates = []
  const browser = {
    webNavigation: {
      onBeforeNavigate: event('navigate'),
      onCommitted: event('commit'),
      onCompleted: event('complete'),
      onErrorOccurred: event('error'),
    },
    tabs: {
      onRemoved: event('remove'),
      update(tabId, { url }) { updates.push([tabId, url]) },
    },
  }
  vm.runInNewContext(source, { browser, URL })
  return { listeners, updates }
}

test('keeps Reddit’s canonical redirects in the tab that received the browser handoff', () => {
  const { listeners, updates } = navigationHarness()
  const wiki = 'https://www.reddit.com/r/iosprogramming/wiki/index'
  const handoff = { tabId: 1, frameId: 0, url: wiki + '#section:~:open-in-browser' }
  const redirect = { tabId: 1, frameId: 0, url: wiki + '/' }
  const appLink = 'helioapp://reddit.com/r/iosprogramming/wiki/index/'

  listeners.navigate(handoff)
  listeners.navigate({ ...redirect, tabId: 2 })
  listeners.commit?.({ ...redirect, url: wiki + '/#section' })
  listeners.complete({ ...redirect, frameId: 1 })
  listeners.navigate(redirect)
  listeners.navigate({ ...redirect, url: 'https://www.reddit.com/r/iOSProgramming/wiki/index/' })
  assert.deepEqual(updates, [[2, appLink]])

  for (const finish of [listeners.complete, listeners.error, () => listeners.remove(1)]) {
    updates.length = 0
    listeners.navigate(handoff)
    finish(redirect)
    listeners.navigate(redirect)
    assert.deepEqual(updates, [[1, appLink]])
  }

  updates.length = 0
  listeners.navigate(handoff)
  listeners.navigate({ ...redirect, url: 'https://www.reddit.com/r/iosprogramming/' })
  listeners.navigate(redirect)
  assert.deepEqual(updates, [[1, 'helioapp://reddit.com/r/iosprogramming/'], [1, appLink]])
})

for (const event of ['complete', 'error']) {
  test(`ignores a late ${event} event from an older page in the same tab`, () => {
    const { listeners, updates } = navigationHarness()
    const frame = { tabId: 1, frameId: 0 }
    const wiki = 'https://www.reddit.com/r/iosprogramming/wiki/index'
    const canonical = { ...frame, url: 'https://reddit.com/r/iOSProgramming/wiki/index/?q=two' }

    listeners.navigate({ ...frame, url: wiki + '?q=one#:~:open-in-browser' })
    listeners.navigate({ ...frame, url: wiki + '?q=two#section:~:open-in-browser' })
    listeners[event]({ ...frame, url: wiki + '?q=one' })
    listeners.navigate(canonical)
    assert.deepEqual(updates, [])

    listeners[event](canonical)
    listeners.navigate(canonical)
    assert.deepEqual(updates, [[1, 'helioapp://reddit.com/r/iOSProgramming/wiki/index/?q=two']])
  })
}

test('OpenInHelioBanner mounts cleanly without undeclared url and updates on SPA navigation', () => {
  const bannerSource = fs.readFileSync(new URL('./OpenInHelioBanner/openInHelio.js', import.meta.url), 'utf8')
  let insertedHTML = ''
  const linkAttrs = {}
  const linkListeners = {}
  const listeners = {}
  const ctx = {
    window: {
      location: {
        href: 'https://www.reddit.com/r/swift/comments/abc123/title/',
        pathname: '/r/swift/comments/abc123/title/',
        search: '',
        hash: '',
      },
      addEventListener(event, fn) {
        listeners[event] = fn
      },
    },
    document: {
      body: {
        insertAdjacentHTML(_pos, html) {
          insertedHTML = html
        },
      },
      documentElement: {},
      getElementById(id) {
        if (id === 'closeBannerButton') {
          return { addEventListener() {} }
        }
        return null
      },
      querySelector(sel) {
        if (sel === '#helioBanner .openInHelioButton') {
          return {
            setAttribute(k, v) {
              linkAttrs[k] = v
            },
            addEventListener(event, fn) {
              linkListeners[event] = fn
            },
          }
        }
        return null
      },
    },
    setTimeout,
  }
  vm.runInNewContext(bannerSource, ctx)
  assert.ok(insertedHTML.includes('href="helioapp://reddit.com/r/swift/comments/abc123/title/"'))
  assert.ok(insertedHTML.includes('<img alt=""'))
  assert.match(insertedHTML, /<button [^>]*aria-label="Close banner"/)

  ctx.window.location.pathname = '/r/apple/'
  ctx.window.location.search = '?sort=new'
  listeners.popstate()
  assert.equal(linkAttrs.href, 'helioapp://reddit.com/r/apple/?sort=new')

  ctx.window.location.pathname = '/r/ios/'
  ctx.window.location.search = ''
  ctx.window.location.hash = '#top'
  listeners.hashchange()
  assert.equal(linkAttrs.href, 'helioapp://reddit.com/r/ios/#top')

  ctx.window.location.pathname = '/r/mac/'
  ctx.window.location.hash = ''
  linkListeners.click()
  assert.equal(linkAttrs.href, 'helioapp://reddit.com/r/mac/')
})

test('rejects excluded auth/API/media hosts, suffix tricks, credentials, custom ports, and auth paths', () => {
  for (const bad of [
    'https://notreddit.com/r/swift',
    'https://evil.reddit.com.example.com/r/swift',
    'https://a.b.reddit.com/r/swift',
    'https://accounts.reddit.com/api/access_token',
    'https://api.reddit.com/r/swift/hot',
    'https://chat.reddit.com/',
    'https://mod.reddit.com/',
    'https://oauth.reddit.com/r/swift/hot',
    'https://i.reddit.com/pic.jpg',
    'https://user:pass@www.reddit.com/r/swift',
    'https://www.reddit.com:8443/r/swift',
    'https://www.reddit.com/login?next=/r/swift',
    'https://www.reddit.com/login.json',
    'https://www.reddit.com/PREFS/APPS',
    'https://www.reddit.com/api/v1/authorize?client_id=abc',
    'https://www.reddit.com/api/v1/authorize.compact?client_id=abc',
    'https://www.reddit.com/api/v1/authorize.json',
    'javascript:alert(1)',
  ]) {
    assert.equal(buildHelioRedirectURL(bad), null, bad)
  }
})
