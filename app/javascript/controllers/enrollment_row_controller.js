import { Controller } from "@hotwired/stimulus"

// 履修時間割表の確認画面の1科目。科目名はそのままで、右側だけを3つのうちのどれかに切り替える。
//   show    … ふだん（「変更」「削除」）
//   edit    … 「変更」を押したあと（科目を選ぶ欄と「キャンセル」）
//   removed … 「削除」を押したあと（「元に戻す」）
// decided は、登録する科目が決まっているか。PDFの科目が講義登録された科目に見つからなければ、選ぶまで false。
// added は「科目を足す」で足した行。はじめから選ぶ欄を出し、キャンセル・削除で行ごと消す（消すのは enrollment_form_controller.js）。
// 成績表の確認画面（transcript_imports/_row）でも使う。成績表は学期をまたぐので、足す行では学期も選ぶ（termField）。
// 学期を変えると、科目の候補（datalist）がその学期のものに替わる。
// undecided は、科目を決めずに残した行だけで送る印。成績表では決まっていない行を残したまま「完了」できる。
export default class extends Controller {
  static targets = ["show", "edit", "removed", "name", "note", "credits", "field", "error",
                    "node", "changeButton", "restoreButton", "register", "undecided", "courseId", "courseText", "termField", "termLabel"]
  static values = { mode: { type: String, default: "show" }, decided: Boolean, credits: Number, added: Boolean }

  connect() {
    if (this.addedValue && !this.decidedValue) this.edit()
  }

  edit() {
    this.fieldTarget.value = ""
    this.switchTo("edit")
    this.fieldTarget.focus()
  }

  cancel() {
    if (this.addedValue && !this.decidedValue) return this.dispatch("discard")

    // 学期を変えたが科目を選ばずにやめたときは、選んであった科目の学期にもどす
    if (this.hasTermFieldTarget && this.termFieldTarget.value !== this.decidedTerm) {
      this.termFieldTarget.value = this.decidedTerm
      this.showTerm()
    }
    this.switchTo("show")
    this.changeButtonTarget.focus()
  }

  remove() {
    if (this.addedValue) return this.dispatch("discard")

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

  // 足す行で学期を選び直したとき。候補をその学期のものにして、科目を選び直してもらう
  changeTerm() {
    this.showTerm()
    this.fieldTarget.value = ""
    this.errorTarget.hidden = true
    this.fieldTarget.focus()
  }

  showTerm() {
    const option = this.termFieldTarget.selectedOptions[0]
    this.fieldTarget.setAttribute("list", option.dataset.list)
    this.termLabelTarget.textContent = option.text
  }

  // Esc で「キャンセル」と同じにする
  escape(event) {
    if (this.realKey(event)) this.cancel()
  }

  // Enter でも決められる。打った文字に当てはまる候補が1つのときだけ
  enter(event) {
    // 日本語の変換を確定する Enter は無視する
    if (!this.realKey(event) || event.isComposing || event.keyCode === 229) return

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
    // 卒業区分は科目ごとに選ぶので、決まっていた科目を別の科目に替えたら選び直してもらう
    if (this.hasNodeTarget && this.decidedValue && this.nameTarget.textContent !== label) {
      this.nodeTarget.querySelector("select").value = ""
    }
    this.decidedValue = true
    if (this.hasTermFieldTarget) this.decidedTerm = this.termFieldTarget.value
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
    if (this.hasNodeTarget) this.nodeTarget.hidden = mode === "removed"
    this.errorTarget.hidden = true
    // 学期を選ぶ欄を出している間は、同じ学期を二重に出さない
    if (this.hasTermFieldTarget) this.termLabelTarget.hidden = mode === "edit"
    this.nameTarget.classList.toggle("line-through", mode === "removed")
    this.nameTarget.classList.toggle("text-slate-400", mode === "removed")
    this.nameTarget.classList.toggle("text-slate-900", mode !== "removed")
    // disabled の欄は送られないので、この科目は登録されない
    this.registerTarget.disabled = mode === "removed" || !this.decidedValue
    if (this.hasUndecidedTarget) this.undecidedTarget.disabled = mode === "removed" || this.decidedValue
    this.dispatch("changed")
  }

  // Chrome は候補をクリックで選んだときにも keydown を送ってくる。キーの情報がない（KeyboardEvent でない）ので、
  // Stimulus の .enter / .esc の絞り込みを通り抜けてしまう。本当にキーを押したときだけ受け付ける
  realKey(event) {
    return event instanceof KeyboardEvent
  }

  options() {
    return Array.from(this.fieldTarget.list.options)
  }

  // 全角・半角と大文字・小文字と空白の違いは区別しない
  normalize(text) {
    return text.normalize("NFKC").toLowerCase().replace(/\s/g, "")
  }
}
