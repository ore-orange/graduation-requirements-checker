import { Controller } from "@hotwired/stimulus"

// 履修時間割表の確認画面の全体。件数と単位の合計を出し、登録してよいかを確かめる。
// 1科目ごとの動きは enrollment_row_controller.js。
export default class extends Controller {
  static targets = ["summary", "error"]

  // どれかの科目が変わったとき。同じ科目が2つあれば1つと数える
  update() {
    this.errorTarget.hidden = true
    const courses = new Map()
    this.remaining().filter((row) => row.decidedValue)
      .forEach((row) => courses.set(row.nameTarget.textContent, row.creditsValue))
    const credits = Array.from(courses.values()).reduce((sum, value) => sum + value, 0)
    this.summaryTarget.textContent = `${courses.size}件・${credits}単位`
  }

  // 「登録する」を押したとき。決まっていない科目があれば、登録を止めて知らせる
  check(event) {
    const rows = this.remaining()
    const editing = rows.find((row) => row.modeValue === "edit")
    const undecided = rows.find((row) => !row.decidedValue)

    if (editing) this.stop(event, `${editing.nameTarget.textContent}が変更中です。科目を選ぶか、キャンセルしてください。`)
    else if (undecided) this.stop(event, `${undecided.nameTarget.textContent}の科目が決まっていません。科目を選ぶか、削除してください。`)
    else if (rows.length === 0) this.stop(event, "登録する科目がありません。")
  }

  stop(event, message) {
    event.preventDefault()
    this.errorTarget.textContent = message
    this.errorTarget.hidden = false
  }

  // 削除していない科目
  remaining() {
    return Array.from(this.element.querySelectorAll("[data-controller='enrollment-row']"))
      .map((element) => this.application.getControllerForElementAndIdentifier(element, "enrollment-row"))
      .filter((row) => row && row.modeValue !== "removed")
  }
}
