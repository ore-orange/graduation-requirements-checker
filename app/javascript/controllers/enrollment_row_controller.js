import { Controller } from "@hotwired/stimulus"

// 履修時間割表の確認画面の1科目。科目名はそのままで、右側だけを3つのうちのどれかに切り替える。
//   show    … ふだん（「変更」「削除」）
//   edit    … 「変更」を押したあと（科目を選ぶ欄と「キャンセル」）
//   removed … 「削除」を押したあと（「元に戻す」）
// decided は、登録する科目が決まっているか。PDFの科目が便覧に見つからなければ、選ぶまで false。
export default class extends Controller {
  static targets = ["show", "edit", "removed", "name", "note", "credits", "field", "error",
                    "changeButton", "restoreButton", "register", "courseId", "courseText"]
  static values = { mode: { type: String, default: "show" }, decided: Boolean, credits: Number }

  edit() {
    this.fieldTarget.value = ""
    this.switchTo("edit")
    this.fieldTarget.focus()
  }

  cancel() {
    this.switchTo("show")
    this.changeButtonTarget.focus()
  }

  remove() {
    this.switchTo("removed")
    this.restoreButtonTarget.focus()
  }

  restore() {
    this.switchTo("show")
    this.changeButtonTarget.focus()
  }

  // 入力欄に打ったとき。候補を押して選んだときだけ決める（打っている途中では決めない）
  type(event) {
    this.errorTarget.hidden = true
    if (event.inputType && event.inputType !== "insertReplacementText") return

    const option = this.options().find((candidate) => candidate.value === this.fieldTarget.value)
    if (option) this.chooseText(option)
  }

  // Enter でも決められる。打った文字に当てはまる候補が1つのときだけ
  enter(event) {
    // 日本語の変換を確定する Enter は無視する
    if (event.isComposing || event.keyCode === 229) return

    event.preventDefault()
    const text = this.normalize(this.fieldTarget.value)
    const exact = this.options().filter((option) => this.normalize(option.value) === text)
    const matched = exact.length > 0 ? exact : this.options().filter((option) => this.normalize(option.value).includes(text))
    if (text !== "" && matched.length === 1) return this.chooseText(matched[0])

    this.errorTarget.hidden = false
  }

  // 候補が複数の科目の選択欄で選んだとき
  select() {
    const option = this.fieldTarget.selectedOptions[0]
    if (!option.value) return

    this.courseIdTarget.value = option.value
    this.decide(option.text, option.dataset.credits)
  }

  chooseText(option) {
    this.courseTextTarget.value = option.value
    this.decide(option.value, option.dataset.credits)
  }

  decide(label, credits) {
    this.decidedValue = true
    this.creditsValue = Number(credits) || 0
    this.nameTarget.textContent = label
    this.creditsTarget.textContent = credits ? `${Number(credits)} 単位` : "未確認"
    this.changeButtonTarget.textContent = "変更"
    // 自動で決まった科目についての説明なので、選び直したら隠す
    this.noteTarget.hidden = true
    this.cancel()
  }

  switchTo(mode) {
    this.modeValue = mode
    this.showTarget.hidden = mode !== "show"
    this.editTarget.hidden = mode !== "edit"
    this.removedTarget.hidden = mode !== "removed"
    this.errorTarget.hidden = true
    this.nameTarget.classList.toggle("line-through", mode === "removed")
    this.nameTarget.classList.toggle("text-slate-400", mode === "removed")
    this.nameTarget.classList.toggle("text-slate-900", mode !== "removed")
    // disabled の欄は送られないので、この科目は登録されない
    this.registerTarget.disabled = mode === "removed" || !this.decidedValue
    this.dispatch("changed")
  }

  options() {
    return Array.from(this.fieldTarget.list.options)
  }

  // 全角・半角と大文字・小文字と空白の違いは区別しない
  normalize(text) {
    return text.normalize("NFKC").toLowerCase().replace(/\s/g, "")
  }
}
