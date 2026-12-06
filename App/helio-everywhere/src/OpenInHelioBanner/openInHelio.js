function buildBannerHref(locationObj) {
  const path = locationObj.pathname || '/'
  const search = locationObj.search || ''
  const hash = locationObj.hash || ''
  return `helioapp://reddit.com${path}${search}${hash}`
}

function updateBannerHref() {
  const link = document.querySelector('#helioBanner .openInHelioButton')
  if (link) {
    link.setAttribute('href', buildBannerHref(window.location))
  }
}

function mountOpenInHelioBanner() {
  if (!document.body || document.getElementById('helioBanner')) {
    updateBannerHref()
    return
  }

  const href = buildBannerHref(window.location)
  const openInHelioBanner = `<div id="helioBanner"><div class="logoHeyWrapper"> <img src="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 100 100'%3E%3Ccircle cx='50' cy='50' r='19' fill='%23FFC733'/%3E%3Cg stroke='%23FFC733' stroke-width='7' stroke-linecap='round'%3E%3Cpath d='M50 8v12M50 80v12M8 50h12M80 50h12M20.3 20.3l8.5 8.5M71.2 71.2l8.5 8.5M20.3 79.7l8.5-8.5M71.2 28.8l8.5-8.5'/%3E%3C/g%3E%3C/svg%3E"><div>Hey!</div></div><a href="${href}" class="openInHelioButton">Open in Helio!</a><button id="closeBannerButton" style="">X</button></div>`
  document.body.insertAdjacentHTML('beforeend', openInHelioBanner)

  const openLink = document.querySelector('#helioBanner .openInHelioButton')
  if (openLink) {
    openLink.addEventListener('click', updateBannerHref)
    openLink.addEventListener('pointerdown', updateBannerHref)
  }

  const closeButton = document.getElementById('closeBannerButton')
  if (closeButton) {
    closeButton.addEventListener('click', function () {
      const banner = document.getElementById('helioBanner')
      if (banner) {
        banner.remove()
      }
    })
  }
}

mountOpenInHelioBanner()
window.addEventListener('popstate', updateBannerHref)
window.addEventListener('hashchange', updateBannerHref)
if (typeof MutationObserver !== 'undefined' && document.documentElement) {
  let lastHref = window.location.href
  new MutationObserver(() => {
    if (window.location.href !== lastHref) {
      lastHref = window.location.href
      updateBannerHref()
    }
  }).observe(document.documentElement, { childList: true, subtree: true })
}
