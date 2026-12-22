import { Controller } from "@hotwired/stimulus"

// 学期の表で、固定した見出しの高さを CSS に渡す（--plan-heading-height）。
// 見出しの高さは、確認のメッセージや文字の折り返しで変わる。列の見出しと区分の区切りを、そのすぐ下に止めるために使う。
// 固定する位置そのものは application.css（.plan-table）で決める。
export default class extends Controller {
  static targets = ["heading"]

  connect() {
    this.observer = new ResizeObserver(() => this.update())
    this.observer.observe(this.headingTarget)
    this.update()
  }

  disconnect() {
    this.observer.disconnect()
  }

  update() {
    // 端数は切り捨てる。切り上げると、見出しとの間にすき間ができて下の行が見える
    const height = Math.floor(this.headingTarget.getBoundingClientRect().height)
    this.element.style.setProperty("--plan-heading-height", `${height}px`)
  }
}
