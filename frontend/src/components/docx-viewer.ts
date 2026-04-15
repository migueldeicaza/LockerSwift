import { LitElement, html, css } from 'lit';
import { customElement, property, state } from 'lit/decorators.js';

@customElement('locker-docx-viewer')
export class LockerDocxViewer extends LitElement {
  @property() src = '';
  @property() filename = '';

  @state() private _loading = true;
  @state() private _error = '';
  @state() private _scale = 1.0;
  @state() private _htmlContent = '';

  static styles = css`
    :host { display: block; font-family: -apple-system, system-ui, sans-serif; color: #e5e5e5; }
    .toolbar {
      display: flex; align-items: center; gap: 8px; padding: 8px 12px;
      background: #1e1e1e; border-radius: 8px 8px 0 0; border: 1px solid #2a2a2a;
      font-size: 13px;
    }
    .toolbar button {
      padding: 4px 10px; background: #2a2a2a; border: 1px solid #3a3a3a;
      border-radius: 4px; color: #e5e5e5; cursor: pointer; font-size: 13px;
    }
    .toolbar button:hover { background: #3a3a3a; }
    .viewer {
      height: 70vh; overflow-y: auto; background: white;
      border: 1px solid #2a2a2a; border-top: none; border-radius: 0 0 8px 8px;
      padding: 24px;
    }
    .doc-content {
      transform-origin: top left; color: #1a1a1a;
      font-family: 'Calibri', 'Times New Roman', serif;
      line-height: 1.5; max-width: 800px; margin: 0 auto;
    }
    .loading, .error { padding: 60px; text-align: center; color: #737373; }
    .error { color: #ef4444; }
  `;

  async connectedCallback() {
    super.connectedCallback();
    if (this.src) await this._loadDocument();
  }

  private async _loadDocument() {
    this._loading = true;
    try {
      // Dynamically import docx-preview only when needed
      const { renderAsync } = await import('docx-preview') as any;
      const response = await fetch(this.src);
      const data = await response.arrayBuffer();

      // Render to a temporary container
      const container = document.createElement('div');
      await renderAsync(data, container, undefined, {
        className: 'docx-content',
        inWrapper: false,
      });
      this._htmlContent = container.innerHTML;
      this._loading = false;
    } catch (e: any) {
      // Fallback: offer download
      this._error = 'DOCX preview requires docx-preview library. ';
      this._loading = false;
    }
  }

  private _zoomIn() { this._scale = Math.min(2, this._scale + 0.1); }
  private _zoomOut() { this._scale = Math.max(0.5, this._scale - 0.1); }

  render() {
    if (this._loading) return html`<div class="loading">Loading document...</div>`;

    if (this._error) {
      return html`
        <div class="error">
          <p>${this._error}</p>
          <a href=${this.src} style="color: #3b82f6;">Download file instead</a>
        </div>
      `;
    }

    return html`
      <div>
        <div class="toolbar">
          <span>${this.filename || 'Document'}</span>
          <span style="color:#737373">·</span>
          <button @click=${this._zoomOut}>−</button>
          <span>${Math.round(this._scale * 100)}%</span>
          <button @click=${this._zoomIn}>+</button>
        </div>
        <div class="viewer">
          <div class="doc-content" style="transform: scale(${this._scale})"
               .innerHTML=${this._htmlContent}></div>
        </div>
      </div>
    `;
  }
}
