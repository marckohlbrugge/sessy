import { Controller } from "@hotwired/stimulus"
import "chart.js"

// Emails per day as stacked columns: what was delivered in a quiet neutral,
// what bounced in the danger color on top, so a bad day stands out from the
// volume around it. Colors come from the page's CSS variables and follow the
// color scheme.
export default class extends Controller {
  static values = {
    labels: Array,
    sent: Array,
    delivered: Array,
    bounced: Array
  }

  connect() {
    if (!window.Chart) return

    this.scheme = window.matchMedia("(prefers-color-scheme: dark)")
    this.render = this.render.bind(this)
    this.scheme.addEventListener("change", this.render)
    this.render()
  }

  disconnect() {
    this.scheme?.removeEventListener("change", this.render)
    this.chart?.destroy()
    this.chart = null
  }

  render() {
    this.chart?.destroy()

    const token = (name) => getComputedStyle(document.documentElement).getPropertyValue(name).trim()
    const [ canvas, ink, muted, line, delivered, bounced ] =
      [ "--canvas", "--ink", "--ink-3", "--line-soft", "--ink-4", "--danger" ].map(token)
    const font = { family: getComputedStyle(document.body).fontFamily, size: 11 }

    this.chart = new window.Chart(this.element.getContext("2d"), {
      type: "bar",
      data: {
        labels: this.labelsValue,
        datasets: [
          this.dataset("Delivered", this.deliveredValue, delivered, (index) => this.bouncedValue[index] > 0 ? 0 : 3),
          { ...this.dataset("Bounced", this.bouncedValue, bounced, () => 3), borderColor: canvas, borderWidth: { bottom: 1 } }
        ]
      },
      options: {
        maintainAspectRatio: false,
        responsive: true,
        animation: false,
        interaction: { mode: "index", intersect: false },
        plugins: {
          legend: { display: false },
          tooltip: {
            backgroundColor: ink,
            titleColor: canvas,
            bodyColor: canvas,
            footerColor: canvas,
            titleFont: { ...font, size: 12, weight: 500 },
            bodyFont: { ...font, size: 12 },
            footerFont: { ...font, size: 12, weight: 400 },
            cornerRadius: 8,
            padding: 10,
            boxWidth: 8,
            boxHeight: 8,
            boxPadding: 6,
            caretSize: 0,
            callbacks: {
              beforeBody: (items) => `Sent: ${this.format(this.sentValue[items[0].dataIndex])}`,
              label: (context) => `${context.dataset.label}: ${this.format(context.parsed.y)}`,
              labelColor: (context) => ({ backgroundColor: context.dataset.backgroundColor, borderColor: "transparent", borderRadius: 2 }),
              footer: (items) => this.bounceRate(items[0].dataIndex)
            }
          }
        },
        scales: {
          x: {
            stacked: true,
            grid: { display: false },
            border: { color: line },
            ticks: { color: muted, font, maxRotation: 0, autoSkipPadding: 24 }
          },
          y: {
            stacked: true,
            beginAtZero: true,
            grid: { color: line },
            border: { display: false },
            ticks: { color: muted, font, maxTicksLimit: 4, precision: 0, callback: (value) => this.format(value, true) }
          }
        }
      }
    })
  }

  dataset(label, data, color, radius) {
    return {
      label,
      data,
      backgroundColor: color,
      hoverBackgroundColor: color,
      maxBarThickness: 24,
      categoryPercentage: 0.8,
      barPercentage: 0.9,
      borderSkipped: false,
      borderRadius: (context) => ({ topLeft: radius(context.dataIndex), topRight: radius(context.dataIndex) })
    }
  }

  bounceRate(index) {
    const sent = this.sentValue[index]
    if (!sent) return ""

    return `Bounce rate: ${(this.bouncedValue[index] / sent * 100).toFixed(1)}%`
  }

  format(value, compact = false) {
    const options = compact && value >= 10000 ? { notation: "compact" } : {}
    return new Intl.NumberFormat(undefined, options).format(value || 0)
  }
}
