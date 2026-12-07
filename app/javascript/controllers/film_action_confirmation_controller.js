import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["title", "film"]

  preview(event) {
    if (event.defaultPrevented || this.element.open || !this.touchActivation(event)) return

    const control = event.target.closest("a[data-film-confirmation-title], button[type='submit']")
    if (!control || control.disabled) return

    const subject = control.matches("a") ? control : control.form
    if (!subject?.hasAttribute("data-film-confirmation-title")) return

    event.preventDefault()
    this.control = control
    this.returnPopover = control.closest("[popover]:popover-open")
    this.titleTarget.textContent = subject.dataset.filmConfirmationTitle
    this.filmTarget.textContent = subject.dataset.filmConfirmationFilm
    this.element.showModal()
  }

  touchActivation(event) {
    if (event.detail === 0) return false
    if (event.pointerType) return event.pointerType === "touch"
    if (event.sourceCapabilities) return event.sourceCapabilities.firesTouchEvents

    // Some browsers expose tap-generated clicks as MouseEvents.
    return window.matchMedia("(hover: none) and (pointer: coarse)").matches
  }

  stopPropagation(event) {
    event.stopPropagation()
  }

  close(event) {
    if (event?.type === "turbo:before-cache") this.returnPopover = null
    this.element.close()
  }

  reset() {
    if (this.element.open) return

    const control = this.control
    const popover = this.returnPopover
    this.control = null
    this.returnPopover = null
    if (popover?.isConnected && popover.hasAttribute("popover") && !popover.matches(":popover-open")) {
      popover.showPopover()
      control?.focus({ preventScroll: true })
    }
  }

  confirm() {
    const control = this.control
    this.returnPopover = null
    this.close()
    if (!control?.isConnected || control.disabled) return

    if (control.matches("a")) control.click()
    else control.form?.requestSubmit(control)
  }
}
