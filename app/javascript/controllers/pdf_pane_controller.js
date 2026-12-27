import { Controller } from "@hotwired/stimulus"

// 配当表のうち、画面の項目と見比べる列(講義コード〜受講年次)がある範囲。ページの幅に対する割合。
// 2024〜2026年度の工学部・共通教育の配当表で測ると、左端は6%、右端は44〜57%だった。
const COLUMNS_LEFT = 0.05
const COLUMNS_RIGHT = 0.58

// 取り込んだPDFを見比べるペイン。自分でスクロールして見る。
// 初期倍率は、見比べる列が欄いっぱいになる大きさ。「初期倍率に戻す」でここに戻る。倍率を変えても、まん中に見えていたところがまん中に残る。
// 倍率は入力欄に持ち、ペインは data-turbo-permanent で残るので、turbo:morph が来ても困らない。
export default class extends Controller {
  static targets = ["pane", "hidden", "scroll", "page", "zoom", "zoomValue"]
  // ページ画像の実寸(横幅px)。画像の読み込みを待たずに倍率を決められるよう、サーバーから受け取る。
  static values = { pageWidth: Number }

  connect() {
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

  jump(event) {
    const page = this.pageTargets[Number(event.currentTarget.dataset.page) - 1]
    if (page) this.scrollTarget.scrollTop = page.offsetTop - this.pageTargets[0].offsetTop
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
