import { Controller } from "@hotwired/stimulus"

// A button that opens a panel of links and buttons below it. Closes on a
// click outside, on Escape, and when focus leaves; arrow keys move through
// the items.
export default class extends Controller {
  static targets = [ "button", "panel" ]

  connect() {
    this.closeOnOutsidePress = (event) => {
      if (!this.element.contains(event.target)) this.close()
    }
  }

  disconnect() {
    this.close()
  }

  toggle() {
    this.panelTarget.hidden ? this.open() : this.close()
  }

  open() {
    this.panelTarget.hidden = false
    this.buttonTarget.setAttribute("aria-expanded", "true")
    document.addEventListener("pointerdown", this.closeOnOutsidePress)
    this.element.addEventListener("keydown", this.keydown)
    this.element.addEventListener("focusout", this.focusout)
  }

  close() {
    if (this.panelTarget.hidden) return

    this.panelTarget.hidden = true
    this.buttonTarget.setAttribute("aria-expanded", "false")
    document.removeEventListener("pointerdown", this.closeOnOutsidePress)
    this.element.removeEventListener("keydown", this.keydown)
    this.element.removeEventListener("focusout", this.focusout)
  }

  keydown = (event) => {
    const items = this.items
    const index = items.indexOf(document.activeElement)

    switch (event.key) {
      case "Escape":
        this.close()
        this.buttonTarget.focus()
        break
      case "ArrowDown":
        event.preventDefault()
        items[(index + 1) % items.length]?.focus()
        break
      case "ArrowUp":
        event.preventDefault()
        items[(index - 1 + items.length) % items.length]?.focus()
        break
      case "Home":
        event.preventDefault()
        items[0]?.focus()
        break
      case "End":
        event.preventDefault()
        items[items.length - 1]?.focus()
        break
    }
  }

  focusout = (event) => {
    if (event.relatedTarget && !this.element.contains(event.relatedTarget)) this.close()
  }

  get items() {
    return Array.from(this.panelTarget.querySelectorAll("[role=menuitem]"))
  }
}
