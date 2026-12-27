import { Controller } from "@hotwired/stimulus"

// 計画表の追加ボックスで、便覧の科目を科目名・科目番号で絞り込む。
// 一覧にある科目からしか選べない。一覧にない値を打ち込む欄ではない。
export default class extends Controller {
  static targets = ["query", "select", "empty", "submit"]
  // 追加先の学年。全学期の一覧の小窓だけが使う(学期の画面では、選べる科目だけがサーバーから届く)
  static values = { grade: Number }

  // option を隠すだけでは Safari で消えないので、元の一覧を取っておいて入れ替える。
  connect() {
    this.options = Array.from(this.selectTarget.options)
  }

  gradeValueChanged() {
    if (this.options && this.hasGradeValue) this.filter()
  }

  filter() {
    const query = this.normalize(this.queryTarget.value)
    const matched = this.options.filter((option) => this.openToGrade(option) && this.normalize(option.dataset.search).includes(query))

    this.selectTarget.replaceChildren(...matched)
    if (matched.length > 0) this.selectTarget.selectedIndex = 0
    this.emptyTarget.hidden = matched.length > 0
    this.submitTarget.disabled = matched.length === 0
  }

  // 対象年次より下の学年では選べない。対象年次の無い科目(空文字は0になる)は、どの学年でも選べる
  openToGrade(option) {
    return !this.hasGradeValue || Number(option.dataset.firstGrade) <= this.gradeValue
  }

  // 全角・半角と大文字・小文字の違いは区別しない（「３２６」でも「326」でも当たる）。
  normalize(text) {
    return (text || "").normalize("NFKC").toLowerCase().trim()
  }
}
