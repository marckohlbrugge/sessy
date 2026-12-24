import { Controller } from "@hotwired/stimulus"

// Keyboard shortcuts for the whole page. Any element can claim keys with
// data-hotkey="/" or data-hotkey="Meta+k Control+k": pressing one focuses it
// (inputs) or clicks it (links and buttons). Plain keys are ignored while
// typing; combinations with Cmd or Ctrl always work.
export default class extends Controller {
  static targets = [ "modifierLabel" ]

  connect() {
    this.keydown = this.keydown.bind(this)
    document.addEventListener("keydown", this.keydown)
  }

  disconnect() {
    document.removeEventListener("keydown", this.keydown)
  }

  // Shortcut hints say Cmd on Apple devices and Ctrl everywhere else.
  modifierLabelTargetConnected(label) {
    const platform = navigator.userAgentData?.platform ?? navigator.userAgent
    if (!/mac|iphone|ipad/i.test(platform)) label.textContent = label.textContent.replace("⌘", "Ctrl ")
  }

  keydown(event) {
    if (event.defaultPrevented || event.isComposing) return

    const combination = event.metaKey || event.ctrlKey
    if (!combination && (event.altKey || this.typing(event.target))) return

    const key = [ event.metaKey && "Meta", event.ctrlKey && "Control", event.key.length === 1 ? event.key.toLowerCase() : event.key ]
      .filter(Boolean).join("+")
    const element = Array.from(document.querySelectorAll("[data-hotkey]"))
      .find((candidate) => candidate.dataset.hotkey.split(" ").includes(key) && candidate.offsetParent !== null)
    if (!element) return

    event.preventDefault()
    if (element.matches("input, textarea, select")) {
      element.focus()
      element.select?.()
    } else {
      element.click()
    }
  }

  typing(target) {
    return target.isContentEditable || target.matches?.("input, textarea, select")
  }
}
