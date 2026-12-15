import { Controller } from "@hotwired/stimulus"

// 卒業要件の区分の樹形図で、区分を足す・消す。画面の中だけで行い、保存は「保存する」でまとめて送る。
// - 足した区分は "new-…" のキーで送り、親のキーも一緒に送る(サーバーが親から順に作る)。
// - 消した保存済みの区分は destroy_ids[] で送る。下の区分はサーバーがまとめて消す。
export default class extends Controller {
  static targets = ["template", "root", "destroyed"]

  connect() {
    this.count = 0
  }

  // 親のキーが無ければ一番上に足す。
  add({ params: { parent } }) {
    const key = `new-${Date.now().toString(36)}${(this.count++).toString(36)}`
    const parentKey = parent === undefined ? "" : String(parent)
    const html = this.templateTarget.innerHTML
      .replaceAll("__KEY__", key)
      .replaceAll("__PARENT__", parentKey)
    const list = parentKey
      ? this.element.querySelector(`#requirement_node_${CSS.escape(parentKey)} > ul`)
      : this.rootTarget
    list.insertAdjacentHTML("beforeend", html)
    list.lastElementChild.querySelector(".requirement-node-name")?.select()
  }

  remove(event) {
    const item = event.currentTarget.closest("li")
    const id = item.dataset.nodeId
    if (id) {
      const input = document.createElement("input")
      input.type = "hidden"
      input.name = "destroy_ids[]"
      input.value = id
      this.destroyedTarget.append(input)
    }
    item.remove()
  }
}
