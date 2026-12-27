import { Controller } from "@hotwired/stimulus"

// How many films' times are loaded ahead at once.
const AT_ONCE = 2
// Pixels kept above a poster scrolled to the top, for the ring around it.
const RING = 5

// Opens a film's times in a row under its poster, one film at a time. Without it
// a poster is a plain link to the film's own page. Times for posters on screen are
// loaded ahead of the click, once the page has finished loading.
export default class extends Controller {
  static targets = ["link", "problem"]

  initialize() {
    // Frames waiting for a reply, and the one whose poster was clicked last.
    this.loading = new Set()
    this.chosen = null
    // Frames to load ahead, in the order their posters came on screen.
    this.queue = []
    this.refused = false
  }

  connect() {
    if (document.readyState === "complete" && !this.isPreview) this.watch()
  }

  disconnect() {
    this.leave()
  }

  linkTargetConnected(link) {
    link.setAttribute("aria-expanded", "false")
  }

  // Also called when the window has loaded.
  watch() {
    if (this.observer || this.refused || navigator.connection?.saveData) return

    this.observer = new IntersectionObserver((entries) => this.seen(entries))
    this.linkTargets.forEach((link) => this.observer.observe(link))
  }

  stopWatching() {
    this.observer?.disconnect()
    this.observer = null
    this.queue = []
  }

  seen(entries) {
    entries.filter((entry) => entry.isIntersecting).forEach(({ target }) => {
      this.observer.unobserve(target)
      this.queue.push(this.frameFor(target))
    })
    this.loadAhead()
  }

  loadAhead() {
    if (this.loading.has(this.chosen)) return

    while (this.loading.size < AT_ONCE && this.queue.length > 0) {
      const frame = this.queue.shift()
      // One that failed for a click waits to be tried again.
      if (frame !== this.chosen) this.load(frame)
    }
  }

  choose(event) {
    // Leave these to the browser: a new tab, a new window or a download.
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return
    // Nothing loads in a preview, so there a poster is still a plain link.
    if (this.isPreview) return

    event.preventDefault()
    this.toggle(event.currentTarget)
  }

  toggle(link) {
    const frame = this.frameFor(link)
    if (this.isOpen(frame)) return this.shut()

    const loaded = this.isLoaded(frame)
    const { top } = link.getBoundingClientRect()
    this.shut()
    this.chosen = frame
    if (loaded) this.open(frame)
    // Shutting a panel above moves this poster up, which not every browser makes up for.
    window.scrollBy({ top: link.getBoundingClientRect().top - top, behavior: "instant" })
    this.scrollWas = window.scrollY
    if (loaded) return this.scrollTo(frame)

    link.setAttribute("aria-busy", "true")
    this.loadAlone(frame)
  }

  close() {
    const link = this.linkFor(this.chosen)
    this.shut()
    link.focus()
  }

  // The same as closing the row and clicking its poster again.
  retry() {
    const link = this.linkFor(this.chosen)
    this.close()
    this.toggle(link)
  }

  // For a click: at once, with any being loaded ahead put back in the queue until
  // it's answered. Signing in returns to the last film refused, which must be this one.
  loadAlone(frame) {
    this.loading.forEach((other) => {
      if (other === frame) return

      this.giveUp(other)
      if (this.observer) this.queue.unshift(other)
    })
    this.load(frame)
  }

  async load(frame) {
    if (this.loading.has(frame) || this.isLoaded(frame)) return

    this.loading.add(frame)
    frame.src = this.linkFor(frame).href
    await frame.loaded
    this.finish(frame)
  }

  // Turbo never settles a frame whose reply is cut off part way, so that's
  // noticed here.
  async replied({ target, detail }) {
    try {
      await detail.fetchResponse.responseHTML
    } catch (error) {
      // An abort is one given up on, which may be loading again.
      if (error.name !== "AbortError") this.finish(target)
    }
  }

  finish(frame) {
    // Given up on, or already finished.
    if (!this.loading.delete(frame)) return

    // Without its address a failed frame is as it was, so a click tries again.
    if (!this.isLoaded(frame)) frame.removeAttribute("src")
    this.loadAhead()
    if (frame !== this.chosen) return

    // Read before the row opens, as a browser may scroll to make up for that.
    const stayed = window.scrollY === this.scrollWas
    // Added now, rather than unhidden, so screen readers announce it.
    if (!this.isLoaded(frame)) frame.after(this.problemTarget.content.cloneNode(true))
    this.open(frame)
    // Someone who scrolled on while waiting is left where they are.
    if (stayed) this.scrollTo(frame)
  }

  // The reply was a page without a film's times, such as the sign-in page or an
  // error. Only a click may lead to it, and never to an error, which finish() says
  // instead. Others would likely get the same, so nothing more is loaded ahead.
  missing(event) {
    event.preventDefault()
    this.refused = true
    this.stopWatching()
    const { response, visit } = event.detail
    if (!response.ok) return

    // The film's own days load in a frame inside its one.
    if (!this.chosen?.contains(event.target)) return

    this.shut()
    visit(response)
  }

  open(frame) {
    const link = this.linkFor(frame)
    frame.parentElement.hidden = false
    link.setAttribute("aria-expanded", "true")
    link.removeAttribute("aria-busy")
  }

  // Scrolls just enough to show a poster, ring included, with its opened panel. If
  // they don't fit in the window together, puts the poster at the top.
  scrollTo(frame) {
    const top = this.linkFor(frame).getBoundingClientRect().top - RING
    const { bottom } = frame.parentElement.getBoundingClientRect()
    let distance = 0
    if (top < 0 || bottom - top > window.innerHeight) distance = top
    else if (bottom > window.innerHeight) distance = bottom - window.innerHeight
    if (distance === 0) return

    const calm = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    window.scrollBy({ top: distance, behavior: calm ? "instant" : "smooth" })
  }

  shut() {
    if (!this.chosen) return

    const link = this.linkFor(this.chosen)
    const panel = this.chosen.parentElement
    panel.hidden = true
    panel.querySelector("[role=alert]")?.remove()
    link.setAttribute("aria-expanded", "false")
    link.removeAttribute("aria-busy")
    this.chosen = null
    this.dispatch("shut")
  }

  // Turbo keeps a copy of the page for going back to, which should have nothing
  // open or half loaded.
  leave() {
    this.stopWatching()
    this.shut()
    this.loading.forEach((frame) => this.giveUp(frame))
  }

  giveUp(frame) {
    this.loading.delete(frame)
    frame.removeAttribute("src")
  }

  // Turbo shows its copy of a page until the page itself arrives.
  get isPreview() {
    return document.documentElement.hasAttribute("data-turbo-preview")
  }

  isOpen(frame) {
    return !frame.parentElement.hidden
  }

  // A frame is empty until its times arrive.
  isLoaded(frame) {
    return frame.childElementCount > 0
  }

  frameFor(link) {
    return document.getElementById(link.getAttribute("aria-controls"))
  }

  linkFor(frame) {
    return this.linkTargets.find((link) => link.getAttribute("aria-controls") === frame.id)
  }
}
