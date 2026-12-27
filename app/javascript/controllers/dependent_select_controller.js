import { Controller } from "@hotwired/stimulus"

// 親の選択(学部)に合わせて、子の選択肢(学科)を絞る。
// 子には全学科を <optgroup label="学部名"> で出しておき、選ばれた学部の学科だけを入れ直す。
// 隠すだけだと、ブラウザによってはほかの学部の学科がグレーで残るので、欄から取り除く。
export default class extends Controller {
  static targets = ["parent", "child"]
  // 親を選んだのに合う子が1つも無いとき、子の空の選択肢に出す文字。指定が無ければ変えない。
  static values = { noneLabel: String }

  connect() {
    this.groups = Array.from(this.childTarget.querySelectorAll("optgroup"))
      .map((group) => ({ group, options: Array.from(group.children) }))
    // Turbo が戻る操作のために画面を写し取る前に、取り除いた学科を戻す。戻った画面でも選び直せるようにする
    this.restore = this.restore.bind(this)
    document.addEventListener("turbo:before-cache", this.restore)
    this.filter()
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.restore)
    this.restore()
  }

  filter() {
    const faculty = this.parentTarget.selectedOptions[0]?.text
    const options = this.groups.find(({ group }) => group.label === faculty)?.options || []
    const chosen = this.childTarget.value

    this.childTarget.replaceChildren(this.childTarget.options[0], ...options)
    // ほかの学部の学科が選ばれたままにならないようにする
    this.childTarget.value = options.some((option) => option.value === chosen) ? chosen : ""
    this.childTarget.disabled = options.length === 0
    this.labelBlank(options.length === 0 && this.parentTarget.value !== "")
  }

  restore() {
    const chosen = this.childTarget.value
    this.groups.forEach(({ group, options }) => group.replaceChildren(...options))
    this.childTarget.replaceChildren(this.childTarget.options[0], ...this.groups.map(({ group }) => group))
    this.childTarget.value = chosen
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
