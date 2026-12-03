import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["main", "library", "activity", "context"]

  connect() {
    this.columns = window.matchMedia("(min-width: 721px)")
    this.update = this.placeContextCards.bind(this)
    this.update()
    this.columns.addEventListener("change", this.update)
  }

  disconnect() {
    this.columns.removeEventListener("change", this.update)
  }

  placeContextCards() {
    const cards = [this.libraryTarget, this.activityTarget]
    const destination = this.columns.matches ? this.contextTarget : this.mainTarget
    if (cards.every(card => card.parentElement === destination)) return

    const active = document.activeElement
    const focused = cards.some(card => card.contains(active)) ? active : null
    if (this.columns.matches) destination.prepend(...cards)
    else destination.append(...cards)

    focused?.focus({ preventScroll: true })
  }
}
