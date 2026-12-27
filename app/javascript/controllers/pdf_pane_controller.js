import { Controller } from "@hotwired/stimulus"

// 配当表のうち、画面の項目と見比べる列(講義コード〜受講年次)がある範囲。ページの幅に対する割合。
// 2024〜2026年度の工学部・共通教育の配当表で測ると、左端は6%、右端は44〜57%だった。
const COLUMNS_LEFT = 0.05
const COLUMNS_RIGHT = 0.58

// 取り込んだPDFを見比べるペイン。自分でスクロールして見る。
// 初期倍率は、見比べる列が欄いっぱいになる大きさ。「初期倍率に戻す」でここに戻る。倍率を変えても、まん中に見えていたところがまん中に残る。
// 倍率は入力欄に持ち、ペインは data-turbo-permanent で残るので、turbo:morph が来ても困らない。
export default class extends Controller {
  static targets = ["pane", "hidden", "scroll", "page", "zoom", "zoomValue", "pageNumber", "previous", "next"]
  // ページ画像の実寸(横幅px)。画像の読み込みを待たずに倍率を決められるよう、サーバーから受け取る。
  static values = { pageWidth: Number }

  connect() {
    this.wentTo = null
    this.fitColumns()
    // 欄の幅が変わったら、選んでいる合わせ方でやり直す。自分で倍率を決めたあとは変えない。
    this.observer = new ResizeObserver(() => this.refit())
    this.observer.observe(this.scrollTarget)
    // せまい画面では上のメニューが折り返して高くなる。その下に止められるように、高さをCSSに渡す。
    // この要素に付けると更新(turbo:morph)で消えるので、html に付ける
    this.nav = document.querySelector("header.sticky")
    this.navObserver = new ResizeObserver(() => document.documentElement.style.setProperty("--nav-height", `${this.nav.offsetHeight}px`))
    this.navObserver.observe(this.nav)
  }

  disconnect() {
    this.observer.disconnect()
    this.navObserver.disconnect()
  }

  // 見比べる列だけを、欄いっぱいに出す
  fitColumns() {
    this.setZoom(this.scrollTarget.clientWidth / (this.pageWidth() * (COLUMNS_RIGHT - COLUMNS_LEFT)))
    this.scrollTarget.scrollLeft = COLUMNS_LEFT * this.pageWidth() * this.zoom()
    this.fitted = "fitColumns"
  }

  // ページ全体の幅を、欄に収める
  fitWidth() {
    this.setZoom(this.scrollTarget.clientWidth / this.pageWidth())
    this.fitted = "fitWidth"
  }

  refit() {
    // 隠している間は幅が0になる
    if (this.fitted && this.scrollTarget.clientWidth > 0) this[this.fitted]()
  }

  zoomIn() {
    this.setZoom(this.zoom() + 0.05)
  }

  zoomOut() {
    this.setZoom(this.zoom() - 0.05)
  }

  slide() {
    this.setZoom(this.zoomTarget.value / 100)
  }

  type() {
    this.setZoom(this.zoomValueTarget.value / 100)
  }

  previousPage() {
    this.goTo(this.currentPage - 1)
  }

  nextPage() {
    this.goTo(this.currentPage + 1)
  }

  // 数でないものは今のページに戻し、範囲の外の数はいちばん近いページにする
  typePage() {
    this.goTo(Math.round(this.pageNumberTarget.valueAsNumber) || this.currentPage)
  }

  goTo(number) {
    const page = Math.min(this.pageTargets.length, Math.max(1, number))
    this.scrollTarget.scrollTop = this.pageTargets[page - 1].offsetTop - this.pageTargets[0].offsetTop
    this.wentTo = this.scrollTarget.scrollTop
    this.showPage(page)
    this.dispatch("went", { detail: { page } })
  }

  // スクロールした先のページを出す。ページを指定して移ったあとは、そこから動くまで指定したページのままにする。
  // (最後のほうのページは欄の上端まで送れず、位置だけでは手前のページに見えることがある)
  updatePage() {
    if (this.wentTo !== null && Math.abs(this.scrollTarget.scrollTop - this.wentTo) < 1) return

    this.wentTo = null
    this.showPage(this.visiblePage())
  }

  // 欄の上から3分の1の高さにあるページ
  visiblePage() {
    const line = this.scrollTarget.scrollTop + this.scrollTarget.clientHeight / 3 + this.pageTargets[0].offsetTop
    const after = this.pageTargets.findIndex((page) => page.offsetTop > line)
    return after === -1 ? this.pageTargets.length : Math.max(1, after)
  }

  showPage(page) {
    this.currentPage = page
    this.pageNumberTarget.value = page
    this.previousTarget.disabled = page === 1
    this.nextTarget.disabled = page === this.pageTargets.length
  }

  hide() {
    this.paneTarget.hidden = true
    this.hiddenTarget.hidden = false
  }

  show() {
    this.hiddenTarget.hidden = true
    this.paneTarget.hidden = false
    this.dispatch("resized")
  }

  setZoom(next) {
    const zoom = Math.min(2.5, Math.max(0.1, next))
    const centerRatio = this.centerRatio()
    this.pageTargets.forEach((page) => { page.style.width = `${Math.floor(this.pageWidth() * zoom)}px` })

    const percent = Math.round(zoom * 100)
    this.zoomTarget.value = percent
    this.zoomValueTarget.value = percent
    this.scrollTarget.scrollLeft = centerRatio * this.scrollTarget.scrollWidth - this.scrollTarget.clientWidth / 2
    this.fitted = null
    // 高さが変わったことを、スクロールの連動(scroll-sync)に知らせる
    this.dispatch("resized")
    this.updatePage()
  }

  zoom() {
    return Number(this.zoomValueTarget.value) / 100
  }

  // ページの実寸。受け取れていなければ、等倍として扱う。
  pageWidth() {
    return this.pageWidthValue || this.scrollTarget.clientWidth
  }

  centerRatio() {
    const { scrollLeft, clientWidth, scrollWidth } = this.scrollTarget
    return (scrollLeft + clientWidth / 2) / scrollWidth
  }
}
