import { Controller } from "@hotwired/stimulus"

// 行をそろえる高さ。欄の上からの割合で、送り始めは上のほう、送り終わりは下のほうにする。
// 1か所に決めると、表の最初や最後の行をそこまで動かせず、PDFの端が見えないままになる。
const LINE_AT_START = 0.2
const LINE_AT_END = 0.9
// 表の先頭にいる間、PDFの最初の行の上に残す余白(px)。配当表の列の見出しが見えるようにする。表を送るにつれて無くす。
const HEADING_ROOM = 130
const HEADING_FADE = 200 // 余白を無くし終わるまでに、表を送る量(px)

// 取り込みの確認画面で、PDFと表のスクロールを連動させる。
// 表は、大きい画面では欄(table)の中で、せまい画面では画面全体で動く。どちらで動くかは scroller() が見分ける。
// 行の data-pdf-page と data-pdf-y(ページの高さに対する割合)を手がかりに、同じ行を同じ高さにそろえる。行の間は前後の行から割り出す。
// 位置の無い行(手で追加した行)は手がかりに使わないだけで、前後の行に合わせて動く。
export default class extends Controller {
  static targets = ["pane", "scroll", "page", "table", "head", "row", "toggle"]

  connect() {
    this.onTableScroll = this.onTableScroll.bind(this)
    this.onMorph = this.onMorph.bind(this)
    // 欄の中のスクロールは上に伝わらないので、capture で受け取る
    window.addEventListener("scroll", this.onTableScroll, { passive: true, capture: true })
    document.addEventListener("turbo:morph", this.onMorph)
    this.align()
  }

  disconnect() {
    window.removeEventListener("scroll", this.onTableScroll, { capture: true })
    document.removeEventListener("turbo:morph", this.onMorph)
  }

  // 連動を入れ直したときは、表に合わせる
  switch() {
    this.align()
  }

  // 自分が動かしたぶんの知らせ(seen と同じ位置)では動かさない。両側が互いを動かし続けるのを防ぐ。
  onTableScroll() {
    if (Math.abs(this.scroller().scrollTop - this.seenTable) < 1) return

    this.align()
  }

  onPdfScroll() {
    const top = this.scrollTarget.scrollTop
    if (Math.abs(top - this.seenPdf) < 1) return

    this.seenPdf = top
    if (this.working()) this.moveTable()
  }

  // PDFでページを指定して移ったときは、そのページの最初の行でそろえる
  onPage({ detail: { page } }) {
    this.seenPdf = this.scrollTarget.scrollTop
    if (!this.working()) return

    const { pdfTop, pdfHeight } = this.view()
    const first = this.anchors().find((anchor) => anchor.page === page)
    const line = first && (first.pdf - this.seenPdf - pdfTop) / pdfHeight
    this.moveTable(line >= 0 && line <= 1 ? line : undefined)
  }

  // 表で選んだ行の印がPDFの欄の外にあれば、見えるところまでPDFだけを送る。連動を切っている間は動かさない。
  reveal({ detail: { marker } }) {
    if (!this.working()) return

    const pane = this.scrollTarget.getBoundingClientRect()
    const mark = marker.getBoundingClientRect()
    if (mark.top >= pane.top && mark.bottom <= pane.top + this.scrollTarget.clientHeight) return

    this.scrollTarget.scrollTop += mark.top + mark.height / 2 - pane.top - this.scrollTarget.clientHeight / 2
    this.seenPdf = this.scrollTarget.scrollTop
    this.pdfLeads = true
  }

  // 確認済みにしたあとなど、更新で行の高さが変わることがある。PDFを自分で送ったあとなら、見ているところを動かさない。
  onMorph() {
    if (!this.pdfLeads) this.align(this.line)
  }

  // 倍率の変更や画像の読み込みでPDFの高さが変わったときに、表に合わせ直す。
  // 表に無いところ(目次のページや、ページの境目の余白)をPDFで見ている間は、そこから動かさない。
  realign() {
    this.seenPdf = this.scrollTarget.scrollTop
    if (!this.offRows) this.align(this.line)
  }

  // 表に合わせてPDFを動かす。line はそろえる高さで、省くと表の進み具合から決める。
  align(line) {
    const scroller = this.scroller()
    this.seenTable = scroller.scrollTop
    if (!this.working()) return

    const view = this.view()
    const top = Math.max(scroller.scrollTop, view.stickAt)
    const end = scroller.scrollHeight - scroller.clientHeight
    this.line = line ?? this.lineAt((top - view.stickAt) / (end - view.stickAt))
    this.offRows = false
    this.pdfLeads = false

    const at = top + view.tableTop + this.line * view.tableHeight
    const [before, next] = this.around(at, "table")
    // ページの境目は、表では隣の行でも、PDFでは余白が長いことがある。間を割り出すと余白だけが映るので、近いほうの行に合わせる。
    const onPdf = before.page === next.page ? this.between(before, next, at, "table", "pdf")
      : this.beside(at - before.table < next.table - at ? before : next, at, "table", "pdf")
    const room = HEADING_ROOM * Math.max(0, 1 - scroller.scrollTop / HEADING_FADE)
    this.scrollTarget.scrollTop = onPdf - view.pdfTop - this.line * view.pdfHeight - room
    this.seenPdf = this.scrollTarget.scrollTop
  }

  // PDFに合わせて表を動かす。line は align と同じ
  moveTable(line) {
    this.pdfLeads = true
    const view = this.view()
    const { scrollTop, scrollHeight, clientHeight } = this.scrollTarget
    this.line = line ?? this.lineAt(scrollTop / (scrollHeight - clientHeight))

    const at = scrollTop + view.pdfTop + this.line * view.pdfHeight
    const [before, next] = this.around(at, "pdf")
    this.offRows = before === next || before.page !== next.page

    const top = this.between(before, next, at, "pdf", "table") - view.tableTop - this.line * view.tableHeight
    const scroller = this.scroller()
    // せまい画面でPDFが上に貼り付く前の範囲では、画面全体を送っても行の高さは変わらないので、そこまでは戻さない
    if (top > view.stickAt || scroller.scrollTop > view.stickAt) {
      scroller.scrollTo({ top: Math.max(top, view.stickAt), behavior: "instant" })
    }
    this.seenTable = scroller.scrollTop
  }

  working() {
    return this.hasToggleTarget && this.toggleTarget.checked && this.scrollTarget.clientHeight > 0 && this.anchors().length > 0
  }

  lineAt(progress) {
    const within = Number.isFinite(progress) ? Math.min(1, Math.max(0, progress)) : 0
    return LINE_AT_START + (LINE_AT_END - LINE_AT_START) * within
  }

  // 表を動かすときにスクロールするもの
  scroller() {
    return this.scrollsInside() ? this.tableTarget : document.scrollingElement
  }

  scrollsInside() {
    return getComputedStyle(this.tableTarget).overflowY === "auto"
  }

  // それぞれの欄の見えている範囲。せまい画面では、PDFと表の見出しが上に貼り付いたあとの位置で測る。
  // tableTop は窓の上から、pdfTop はPDFの欄の上からの距離。stickAt は貼り付き始めるスクロール位置。
  view() {
    const pane = this.paneTarget.getBoundingClientRect()
    const scroll = this.scrollTarget.getBoundingClientRect()
    const inside = this.scrollsInside()
    const paneTop = inside ? pane.top : parseFloat(getComputedStyle(this.paneTarget).top)
    const stickAt = inside ? 0 : Math.max(0, this.element.getBoundingClientRect().top + window.scrollY - paneTop)

    const area = this.tableTarget.getBoundingClientRect()
    const tableTop = this.headTarget.offsetHeight + (inside ? area.top : parseFloat(getComputedStyle(this.headTarget).top))
    const tableBottom = inside ? area.bottom : document.getElementById("action-bar").getBoundingClientRect().top
    const pdf = { top: paneTop + scroll.top - pane.top, height: this.scrollTarget.clientHeight }
    const table = { top: tableTop, height: tableBottom - tableTop }

    // 左右に並んでいれば、重なっている範囲を使って、同じ行が画面の同じ高さに来るようにする。上下に並んでいれば、それぞれの範囲を使う。
    const top = Math.max(pdf.top, table.top)
    const height = Math.min(pdf.top + pdf.height, table.top + table.height) - top
    if (height <= 0) return { stickAt, tableTop, tableHeight: table.height, pdfTop: 0, pdfHeight: pdf.height }

    return { stickAt, tableTop: top, tableHeight: height, pdfTop: top - pdf.top, pdfHeight: height }
  }

  // 行ごとの、表の中での位置(窓の上からの距離に、送った量を足したもの)と、PDFの中での位置(PDFの先頭から)
  anchors() {
    const pdfOrigin = this.scrollTarget.getBoundingClientRect().top + this.scrollTarget.clientTop - this.scrollTarget.scrollTop
    const tableScroll = this.scroller().scrollTop
    return this.rowTargets.flatMap((row) => {
      const page = Number(row.dataset.pdfPage)
      const pageImage = this.pageTargets[page - 1]
      if (!pageImage) return []

      const line = row.rows[0].getBoundingClientRect()
      const image = pageImage.getBoundingClientRect()
      return {
        page,
        table: line.top + line.height / 2 + tableScroll,
        pdf: image.top - pdfOrigin + Number(row.dataset.pdfY) * image.height
      }
    })
  }

  // at をはさむ前後の行。最初の行より上と最後の行より下では、その行を2つ返す。
  around(at, side) {
    const anchors = this.anchors()
    const index = anchors.findIndex((anchor) => anchor[side] >= at)
    const next = index === -1 ? anchors.at(-1) : anchors[index]
    return [index > 0 ? anchors[index - 1] : next, next]
  }

  // 片方の位置を、前後の行の間の割合で、もう片方の位置に直す
  between(before, next, at, from, to) {
    if (before === next) return this.beside(next, at, from, to)

    return before[to] + (next[to] - before[to]) * (at - before[from]) / (next[from] - before[from])
  }

  // 片方の位置を、行から同じ距離だけ離れた、もう片方の位置に直す
  beside(anchor, at, from, to) {
    return anchor[to] + at - anchor[from]
  }
}
