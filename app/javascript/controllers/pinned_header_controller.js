import { Controller } from "@hotwired/stimulus"

// 履修計画表の表で、固定した見出し（heading）と列の見出し（columns）の高さと、上に残る学期ボタン列の下端を CSS に渡す。
// 高さは、確認のメッセージや文字の折り返し、ボタン列に出るスクロールバーで変わる。列の見出しと区分の区切りを、そのすぐ下に止めるために使う。
// 固定する位置そのものは application.css（.plan-table）で決める。
export default class extends Controller {
  static targets = ["heading", "columns"]

  connect() {
    this.switcher = document.querySelector("[data-term-switcher]")
    this.observer = new ResizeObserver(() => this.update())
    for (const element of [this.headingTarget, this.columnsTarget, this.switcher]) this.observer.observe(element, { box: "border-box" })
    this.update()
  }

  disconnect() {
    this.observer.disconnect()
  }

  update() {
    this.set("--plan-heading-height", this.headingTarget.getBoundingClientRect().height)
    this.set("--plan-columns-height", this.columnsTarget.getBoundingClientRect().height)
    // せまい画面ではボタン列が上に残らず、top が auto になる。そのときは表も固定しないので渡さなくてよい
    const switcherTop = parseFloat(getComputedStyle(this.switcher).top)
    if (!Number.isNaN(switcherTop)) this.set("--plan-switcher-bottom", switcherTop + this.switcher.getBoundingClientRect().height)
  }

  // 端数は切り捨てる。切り上げると、上の見出しとの間にすき間ができて下の行が見える
  set(name, pixels) {
    this.element.style.setProperty(name, `${Math.floor(pixels)}px`)
  }
}
