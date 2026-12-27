import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// Marks a film's day as chosen while Turbo swaps in its times, and says so if they
// don't come. Without it each day is a plain link to the film's page for that day.
export default class extends Controller {
  static targets = ["link", "frame", "day", "heading", "problem", "announcement"]
  // Whether this is the film's own page, rather than a panel on the wall.
  static values = { ownPage: Boolean }

  // Turbo's copy of a page can have been taken part way through a swap.
  connect() {
    this.settle()
  }

  choose(event) {
    // Leave these to the browser: a new tab, a new window or a download.
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return

    const link = event.currentTarget
    // Nothing loads in a preview, so there a day is a plain link.
    if (this.isPreview) return link.setAttribute("data-turbo-frame", "_top")
    if (!this.waiting && link === this.shownLink) {
      event.preventDefault()
      return this.settle()
    }

    // Stops any other day still loading, and has Turbo ask even for the same address.
    this.frameTarget.removeAttribute("src")
    this.settle()
    this.waiting = link
    this.visit = Turbo.session.history.restorationIdentifier
    this.mark(link)
    this.dim()
  }

  retry() {
    const link = this.failed
    // The button is about to go. The page stays where it is.
    link.focus({ preventScroll: true })
    link.click()
  }

  // Turbo never settles a frame whose reply is cut off part way, so that's
  // noticed here, as is an error page or one with nothing in it.
  async replied(event) {
    const { fetchResponse } = event.detail
    const link = this.waiting
    if (!this.isAwaited(fetchResponse)) return event.preventDefault()
    if (fetchResponse.failed) {
      event.preventDefault()
      return this.fail()
    }

    try {
      if (await fetchResponse.responseHTML) return
    } catch (error) {
      // An abort is one given up on, which may be loading again.
      if (error.name === "AbortError") return
    }
    if (link === this.waiting) this.fail()
  }

  // The request got no reply at all.
  errored({ detail: { request } }) {
    if (request.url.href === this.waiting?.href) this.fail()
  }

  // The reply was a page without the film's days, such as the sign-in page. On the
  // wall, that's for the wall to visit.
  missing(event) {
    this.settle()
    if (!this.ownPageValue) return

    event.preventDefault()
    event.detail.visit(event.detail.response)
  }

  // Turbo can't stop a day it has begun to put in place, so one picked before the
  // last may still come first.
  arrived({ detail: { fetchResponse } }) {
    if (this.waiting && !this.isAwaited(fetchResponse)) {
      this.dim()
    } else {
      this.settle()
      this.announcementTarget.textContent = this.headingTarget.textContent
    }
    // Last, so that if a new version of Turbo breaks it the rest is still done.
    if (this.ownPageValue) this.follow()
  }

  // Puts the shown day in the address, for reloading and coming back. Not left to
  // Turbo's data-turbo-action, after which it no longer manages scrolling.
  follow() {
    const { history, view } = Turbo.session
    const { day } = this.dayTarget.dataset
    // Going back changes the address before the page.
    if (!day || history.restorationIdentifier !== this.visit) return

    const address = new URL(this.linkTarget.href)
    address.searchParams.set("day", day)
    // The same entry as before, so its scroll position is kept.
    history.replace(address, this.visit)
    // Where Turbo keeps its copy of the page.
    view.lastRenderedLocation = address
  }

  // The panel closed: as it was, for when it's opened again.
  abandon() {
    if (this.waiting) this.frameTarget.removeAttribute("src")
    this.settle()
  }

  fail() {
    this.failed = this.waiting
    // Without its address the frame can be asked for the same day again.
    this.frameTarget.removeAttribute("src")
    this.settle()
    // Added now, rather than unhidden, so screen readers announce it.
    this.frameTarget.before(this.problemTarget.content.cloneNode(true))
  }

  // Nothing is loading, so the row marks the day that's shown. That may not be the
  // one picked: if it has run out, the reply is for the film's first day left.
  settle() {
    this.waiting = null
    this.element.querySelector("[role=alert]")?.remove()
    // Emptied so that the same words again are still a change, and read out.
    this.announcementTarget.textContent = ""
    this.dayTarget.removeAttribute("aria-busy")
    this.mark(this.shownLink)
  }

  mark(chosen) {
    this.linkTargets.forEach((link) => {
      if (link === chosen) link.setAttribute("aria-current", "true")
      else link.removeAttribute("aria-current")
    })
  }

  // Kept on the times, which are replaced, as Turbo changes the frame's own.
  dim() {
    this.dayTarget.setAttribute("aria-busy", "true")
  }

  // Whether a reply is for the day picked last. Being sent elsewhere, to sign in,
  // goes for any day.
  isAwaited({ response }) {
    return this.waiting && (response.redirected || response.url === this.waiting.href)
  }

  get shownLink() {
    return this.linkTargets.find((link) => link.dataset.day === this.dayTarget.dataset.day)
  }

  // Turbo shows its copy of a page until the page itself arrives.
  get isPreview() {
    return document.documentElement.hasAttribute("data-turbo-preview")
  }
}
