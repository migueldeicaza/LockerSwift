import { LitElement, html, css } from 'lit';
import { customElement, property, state } from 'lit/decorators.js';
import * as pdfjsLib from 'pdfjs-dist';

// Use bundled worker
pdfjsLib.GlobalWorkerOptions.workerSrc = '';

@customElement('locker-pdf-viewer')
export class LockerPdfViewer extends LitElement {
  @property() src = '';
  @property() filename = '';

  @state() private _pages: Array<{ num: number; rendered: boolean }> = [];
  @state() private _scale = 1.0;
  @state() private _currentPage = 1;
  @state() private _totalPages = 0;
  @state() private _loading = true;
  @state() private _error = '';

  private _pdf: any = null;
  private _containerWidth = 600;

  static styles = css`
    :host { display: block; font-family: -apple-system, system-ui, sans-serif; color: #e5e5e5; }
    .toolbar {
      display: flex; align-items: center; gap: 8px; padding: 8px 12px;
      background: #1e1e1e; border-radius: 8px 8px 0 0; border: 1px solid #2a2a2a;
      font-size: 13px; flex-wrap: wrap;
    }
    .toolbar button {
      padding: 4px 10px; background: #2a2a2a; border: 1px solid #3a3a3a;
      border-radius: 4px; color: #e5e5e5; cursor: pointer; font-size: 13px;
    }
    .toolbar button:hover { background: #3a3a3a; }
    .toolbar input {
      width: 50px; padding: 4px 6px; background: #141414; border: 1px solid #3a3a3a;
      border-radius: 4px; color: #e5e5e5; text-align: center; font-size: 13px;
    }
    .viewer {
      height: 70vh; overflow-y: auto; background: #0a0a0a;
      border: 1px solid #2a2a2a; border-top: none; border-radius: 0 0 8px 8px;
    }
    .page-container {
      display: flex; justify-content: center; padding: 12px;
      border-bottom: 1px solid #1e1e1e;
    }
    canvas { box-shadow: 0 2px 8px rgba(0,0,0,0.4); }
    .loading, .error {
      padding: 60px; text-align: center; color: #737373;
    }
    .error { color: #ef4444; }
  `;

  async connectedCallback() {
    super.connectedCallback();
    if (this.src) await this._loadPDF();
  }

  private async _loadPDF() {
    this._loading = true;
    try {
      const response = await fetch(this.src);
      const data = await response.arrayBuffer();
      this._pdf = await pdfjsLib.getDocument({ data, disableWorker: true }).promise;
      this._totalPages = this._pdf.numPages;
      this._pages = Array.from({ length: this._totalPages }, (_, i) => ({
        num: i + 1, rendered: false,
      }));
      this._loading = false;
      await this.updateComplete;
      this._renderPage(1);
    } catch (e: any) {
      this._error = e.message || 'Failed to load PDF';
      this._loading = false;
    }
  }

  private async _renderPage(pageNum: number) {
    if (!this._pdf || pageNum < 1 || pageNum > this._totalPages) return;
    const page = await this._pdf.getPage(pageNum);
    const canvas = this.shadowRoot?.querySelector(`#page-${pageNum}`) as HTMLCanvasElement;
    if (!canvas) return;

    const viewport = page.getViewport({ scale: this._scale * 2 });
    canvas.width = viewport.width;
    canvas.height = viewport.height;
    canvas.style.width = `${viewport.width / 2}px`;
    canvas.style.height = `${viewport.height / 2}px`;

    const ctx = canvas.getContext('2d')!;
    await page.render({ canvasContext: ctx, viewport }).promise;
    this._pages = this._pages.map(p =>
      p.num === pageNum ? { ...p, rendered: true } : p
    );
  }

  private async _renderVisible() {
    const viewer = this.shadowRoot?.querySelector('.viewer');
    if (!viewer) return;
    const rect = viewer.getBoundingClientRect();
    for (const p of this._pages) {
      if (p.rendered) continue;
      const canvas = this.shadowRoot?.querySelector(`#page-${p.num}`) as HTMLCanvasElement;
      if (!canvas) continue;
      const cr = canvas.getBoundingClientRect();
      if (cr.top < rect.bottom + 200 && cr.bottom > rect.top - 200) {
        await this._renderPage(p.num);
      }
    }
  }

  private _zoomIn() {
    this._scale = Math.min(3, this._scale + 0.25);
    this._rerender();
  }

  private _zoomOut() {
    this._scale = Math.max(0.25, this._scale - 0.25);
    this._rerender();
  }

  private _rerender() {
    this._pages = this._pages.map(p => ({ ...p, rendered: false }));
    this.updateComplete.then(() => this._renderVisible());
  }

  private _goToPage(e: Event) {
    const input = e.target as HTMLInputElement;
    const page = parseInt(input.value, 10);
    if (page >= 1 && page <= this._totalPages) {
      this._currentPage = page;
      const el = this.shadowRoot?.querySelector(`#page-${page}`);
      el?.scrollIntoView({ behavior: 'smooth', block: 'start' });
      if (!this._pages[page - 1].rendered) this._renderPage(page);
    }
  }

  private _handleScroll() {
    this._renderVisible();
  }

  private _handleKeydown(e: KeyboardEvent) {
    if (e.key === '+' || (e.ctrlKey && e.key === '=')) { e.preventDefault(); this._zoomIn(); }
    if (e.key === '-' || (e.ctrlKey && e.key === '-')) { e.preventDefault(); this._zoomOut(); }
  }

  render() {
    if (this._loading) return html`<div class="loading">Loading PDF...</div>`;
    if (this._error) return html`<div class="error">${this._error}</div>`;

    return html`
      <div @keydown=${this._handleKeydown} tabindex="0">
        <div class="toolbar">
          <span>${this.filename || 'PDF'}</span>
          <span style="color:#737373">·</span>
          <button @click=${this._zoomOut}>−</button>
          <span>${Math.round(this._scale * 100)}%</span>
          <button @click=${this._zoomIn}>+</button>
          <span style="color:#737373">·</span>
          <span>Page</span>
          <input type="number" min="1" max=${this._totalPages}
                 .value=${String(this._currentPage)}
                 @change=${this._goToPage}>
          <span>/ ${this._totalPages}</span>
        </div>
        <div class="viewer" @scroll=${this._handleScroll}>
          ${this._pages.map(p => html`
            <div class="page-container">
              <canvas id="page-${p.num}"></canvas>
            </div>
          `)}
        </div>
      </div>
    `;
  }
}
