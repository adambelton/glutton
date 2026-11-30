import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["text", "colour", "badge", "url", "copied"]

  connect() {
    if (this.hasBadgeTarget) {
      this.badgeText = this.badgeTarget.querySelector(".reciprocal-referral-badge-text")
      this.placeholder = this.badgeTarget.dataset.placeholder
    }
  }

  update() {
    const colour = this.colourTarget.value
    const channels = colour.slice(1).match(/../g).map(pair => {
      const channel = parseInt(pair, 16) / 255
      return channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4
    })
    const luminance = channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722

    this.badgeText.textContent = this.textTarget.value.trim() || this.placeholder
    this.badgeTarget.style.setProperty("--referral-colour", colour)
    this.badgeTarget.style.setProperty("--referral-ink", luminance > 0.179 ? "#000000" : "#ffffff")
  }

  async copy() {
    if (navigator.clipboard) {
      try {
        await navigator.clipboard.writeText(this.urlTarget.value)
        this.copiedTarget.hidden = false
        return
      } catch {
        // Leave the URL selected when the browser denies clipboard access.
      }
    }
    this.urlTarget.focus()
    this.urlTarget.select()
  }
}
