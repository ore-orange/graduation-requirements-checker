import { Controller } from "@hotwired/stimulus"

// 全学期の一覧で、押したマスの区分と学期に科目を追加する小窓を開く。
// 小窓は区分と前期・後期ごとに1つで、学期（何年のどちらか）と、追加したときの状態（ボタンの文字）は開くときに差し込む。
export default class extends Controller {
  static targets = ["dialog"]

  // 箱の計画表の一覧は、小窓を1つだけ置き、区分（node）も開くときに差し込む。
  open({ params: { row, semester, term, termLabel, submitLabel, node, nodeName } }) {
    const dialog = this.dialogTargets.find((target) => target.dataset.row === row && target.dataset.semester === semester)

    this.fill(dialog, "[data-term-field]", (field) => { field.value = term })
    this.fill(dialog, "[data-term-name]", (element) => { element.textContent = termLabel })
    this.fill(dialog, "[type=submit]", (button) => { button.value = submitLabel })
    if (node !== undefined) {
      this.fill(dialog, "[data-node-field]", (field) => { field.value = node })
      this.fill(dialog, "[data-node-name]", (element) => { element.textContent = nodeName })
    }
    dialog.showModal()
  }

  // 小窓の中に同じ欄が複数あるとき（講義を選ぶ欄と、自分で足す欄）も、すべてに入れる。
  fill(dialog, selector, set) {
    dialog.querySelectorAll(selector).forEach(set)
  }

  close({ target }) {
    target.closest("dialog").close()
  }

  closeOnBackdrop({ target }) {
    if (target.tagName === "DIALOG") target.close()
  }
}
