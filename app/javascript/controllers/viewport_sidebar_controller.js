import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    this.content = this.element.closest(".ui-content")
    const page = this.content.parentElement
    this.footer = page.querySelector(":scope > .ui-footer")

    this.observer = new ResizeObserver(this.update)
    this.observer.observe(this.element)
    for (const region of page.querySelectorAll(":scope > :is(.ui-page-header, .ui-content, .ui-footer)")) {
      this.observer.observe(region)
    }

    window.addEventListener("resize", this.update)
    this.update()
  }

  disconnect() {
    window.removeEventListener("resize", this.update)
    this.observer.disconnect()
  }

  update = () => {
    if (!this.element.getClientRects().length) return

    const top = this.element.getBoundingClientRect().top + window.scrollY
    const footerHeight = this.footer.getBoundingClientRect().height
    const bottomInset = parseFloat(getComputedStyle(this.content).paddingBlockEnd)
    const reservedSpace = `${Math.ceil(top + footerHeight + bottomInset)}px`
    if (this.element.style.getPropertyValue("--viewport-sidebar-reserved-space") !== reservedSpace) {
      this.element.style.setProperty("--viewport-sidebar-reserved-space", reservedSpace)
    }
  }
}
