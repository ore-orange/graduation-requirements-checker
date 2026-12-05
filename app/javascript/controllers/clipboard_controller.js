import { Controller } from "@hotwired/stimulus"

// 文字をクリップボードに写す。押したボタンの文言を少しのあいだ「コピーしました」にして、写せたことを伝える。
export default class extends Controller {
  static targets = ["source", "button"]

  async copy() {
    const label = this.buttonTarget.textContent
    try {
      await navigator.clipboard.writeText(this.sourceTarget.value)
      this.buttonTarget.textContent = "コピーしました"
    } catch {
      // 写せない環境では、選んだ状態にして手でコピーしてもらう。
      this.sourceTarget.select()
      this.buttonTarget.textContent = "選んだ文字をコピーしてください"
    }
    setTimeout(() => { this.buttonTarget.textContent = label }, 2000)
  }
}
