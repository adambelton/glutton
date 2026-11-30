import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["picker", "trigger", "selection"]
  static values = { placeholder: String }

  update(event) {
    this.renderChoice(event.target)
  }

  finishClick(event) {
    if (event.detail > 0) requestAnimationFrame(() => this.dismiss())
  }

  dismiss() {
    if (!this.pickerTarget.open) return

    this.pickerTarget.open = false
    this.triggerTarget.focus()
  }

  dismissOutside(event) {
    if (!this.pickerTarget.contains(event.target)) this.pickerTarget.open = false
  }

  restore() {
    requestAnimationFrame(() => {
      this.renderChoice(this.pickerTarget.querySelector("input:checked"))
      this.pickerTarget.open = false
      this.element.dispatchEvent(new Event("change", { bubbles: true }))
    })
  }

  renderChoice(input) {
    const preview = input?.nextElementSibling
    if (preview) {
      this.selectionTarget.replaceChildren(...preview.cloneNode(true).childNodes)
    } else {
      this.selectionTarget.textContent = this.placeholderValue
    }
  }
}
