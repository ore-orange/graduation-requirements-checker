import { Controller } from "@hotwired/stimulus"

// 全学期の一覧で、押したマスの区分と学期に科目を追加する小窓を開く。
// 小窓は区分と前期・後期ごとに1つで、学期（何年のどちらか）と、追加したときの状態（ボタンの文字）は開くときに差し込む。
// 選べる科目は学年で違うので、学年も渡し、対象年次が上の学年の科目を course-filter に外してもらう。
export default class extends Controller {
  static targets = ["dialog"]

  open({ params: { row, semester, term, grade, termLabel, submitLabel } }) {
    const dialog = this.dialogTargets.find((target) => target.dataset.row === row && target.dataset.semester === semester)

    dialog.querySelector("[data-term-field]").value = term
    dialog.querySelector("[data-term-name]").textContent = termLabel
    dialog.querySelector("[type=submit]").value = submitLabel
    dialog.querySelector("form").dataset.courseFilterGradeValue = grade
    dialog.showModal()
  }

  close({ target }) {
    target.closest("dialog").close()
  }

  closeOnBackdrop({ target }) {
    if (target.tagName === "DIALOG") target.close()
  }
}
