const EXCLUDED_PATH_PREFIXES = [
  '/prefs/apps',
  '/api/v1/authorize',
  '/login',
  '/register',
  '/account/login',
  '/account/register',
  '/account/sso',
  '/auth',
]

const EXCLUDED_REDDIT_SUBDOMAINS = new Set([
  'accounts',
  'ads',
  'api',
  'business',
  'chat',
  'events',
  'gql',
  'gql-fed',
  'i',
  'mod',
  'oauth',
  'out',
  'preview',
  'sh',
  'ssl',
  'support',
  'v',
])

function isRedirectableRedditHost(hostname) {
  const lower = (hostname || '').toLowerCase()
  if (lower === 'reddit.com') {
    return true
  }
  if (!lower.endsWith('.reddit.com')) {
    return false
  }
  const sub = lower.slice(0, -'.reddit.com'.length)
  if (!sub || sub.includes('.') || EXCLUDED_REDDIT_SUBDOMAINS.has(sub)) {
    return false
  }
  return /^[a-z0-9-]+$/.test(sub)
}

function isExcludedPath(pathname) {
  const lowerPath = (pathname || '').toLowerCase()
  return EXCLUDED_PATH_PREFIXES.some(
    (prefix) => lowerPath === prefix || lowerPath.startsWith(`${prefix}/`) || lowerPath.startsWith(`${prefix}.`),
  )
}

const browserHandoffs = new Map()

function buildHelioRedirectURL(rawUrl, tabId) {
  const previousPage = browserHandoffs.get(tabId)
  browserHandoffs.delete(tabId)

  let url
  try {
    url = new URL(rawUrl)
  } catch {
    return null
  }

  if (url.protocol !== 'http:' && url.protocol !== 'https:') {
    return null
  }

  if (url.username || url.password || url.port) {
    return null
  }

  const host = url.hostname.toLowerCase()
  if (host === 'redd.it' || host === 'www.redd.it') {
    const cleanPath = url.pathname.replace(/^\/+|\/+$/g, '')
    if (cleanPath && !cleanPath.includes('/') && !cleanPath.includes('.')) {
      return `helioapp://redd.it/${cleanPath}${url.search}${url.hash}`
    }
    return null
  }

  if (!isRedirectableRedditHost(url.hostname)) {
    return null
  }

  const path = url.pathname.replace(/^\/r\/[^/]+/i, prefix => prefix.toLowerCase())
  const page = host.replace(/^www\./, '') + path.replace(/\/$/, '') + url.search
  const directives = url.hash.split(':~:')[1]
  if (directives?.split('&').includes('open-in-browser') || previousPage === page) {
    if (tabId != null) {
      browserHandoffs.set(tabId, page)
    }
    return null
  }

  if (isExcludedPath(url.pathname)) {
    return null
  }

  return `helioapp://reddit.com${url.pathname}${url.search}${url.hash}`
}

if (typeof browser !== 'undefined' && browser.webNavigation?.onBeforeNavigate) {
  const finishHandoff = ({ frameId, tabId }) => {
    if (frameId === 0) {
      browserHandoffs.delete(tabId)
    }
  }
  browser.webNavigation.onCompleted.addListener(finishHandoff)
  browser.webNavigation.onErrorOccurred.addListener(finishHandoff)
  browser.tabs.onRemoved.addListener(tabId => browserHandoffs.delete(tabId))

  browser.webNavigation.onBeforeNavigate.addListener((details) => {
    if (details.frameId !== 0 || details.tabId == null) {
      return
    }

    const redirectUrl = buildHelioRedirectURL(details.url, details.tabId)
    if (!redirectUrl) {
      return
    }

    browser.tabs.update(details.tabId, { url: redirectUrl })
  })
}
