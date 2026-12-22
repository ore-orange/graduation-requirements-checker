import { Controller } from "@hotwired/stimulus"

// 親の選択(学部)に合わせて、子の選択肢(学科)を絞る。
// 子には全学科を <optgroup label="学部名"> で出しておき、選ばれた学部のものだけ残す。
export default class extends Controller {
  static targets = ["parent", "child"]
  // 親を選んだのに合う子が1つも無いとき、子の空の選択肢に出す文字。指定が無ければ変えない。
  static values = { noneLabel: String }

  connect() {
    this.filter()
  }

  filter() {
    const selected = this.parentTarget.selectedOptions[0]?.text
    let visible = 0

    for (const group of this.childTarget.querySelectorAll("optgroup")) {
      const matches = group.label === selected
      group.hidden = !matches
      group.disabled = !matches
      if (matches) visible += group.children.length
    }

    // 隠れた学部の学科が選ばれたままにならないようにする
    const chosen = this.childTarget.selectedOptions[0]
    if (!chosen || chosen.parentElement.hidden) this.childTarget.value = ""
    this.childTarget.disabled = visible === 0
    this.labelBlank(visible === 0 && this.parentTarget.value !== "")
  }

  // 選べないのに「選んでください」と出たままにならないよう、空の選択肢の文字を変える。
  // 元の文字は要素に残す(画面が戻るボタンなどで復元されたときも、元に戻せるように)。
  labelBlank(none) {
    const blank = this.childTarget.options[0]
    if (!this.hasNoneLabelValue || !blank || blank.value !== "") return

    blank.dataset.label ||= blank.text
    blank.text = none ? this.noneLabelValue : blank.dataset.label
  }
}
