import { LitElement, html, css } from 'lit';
import { customElement, property, state } from 'lit/decorators.js';

interface UploadFile {
  file: File;
  id: string;
  progress: number;
  status: 'pending' | 'uploading' | 'done' | 'error';
  error?: string;
  xhr?: XMLHttpRequest;
}

@customElement('locker-upload-zone')
export class LockerUploadZone extends LitElement {
  /** POST URL for file upload */
  @property() action = '';
  /** Optional folder ID to upload into */
  @property({ attribute: 'folder-id' }) folderId = '';
  /** Max file size in bytes (default 100MB) */
  @property({ type: Number, attribute: 'max-size' }) maxSize = 104857600;

  @state() private _files: UploadFile[] = [];
  @state() private _dragOver = false;
  @state() private _uploading = false;

  static styles = css`
    :host { display: block; font-family: -apple-system, system-ui, sans-serif; color: #e5e5e5; }
    .zone {
      border: 2px dashed #2a2a2a; border-radius: 12px; padding: 40px 24px;
      text-align: center; transition: all 0.2s; cursor: pointer;
      background: #0a0a0a;
    }
    .zone.active { border-color: #3b82f6; background: rgba(59,130,246,0.05); }
    .zone:hover { border-color: #3a3a3a; }
    .zone-icon { font-size: 36px; margin-bottom: 12px; }
    .zone-text { font-size: 14px; color: #737373; }
    .zone-hint { font-size: 12px; color: #525252; margin-top: 4px; }
    input[type="file"] { display: none; }
    .file-list { margin-top: 16px; }
    .file-item {
      display: flex; align-items: center; gap: 12px; padding: 10px 14px;
      background: #141414; border: 1px solid #2a2a2a; border-radius: 8px;
      margin-bottom: 6px; font-size: 13px;
    }
    .file-name { flex: 1; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .file-size { color: #737373; font-size: 12px; flex-shrink: 0; }
    .progress-bar { flex: 0 0 100px; height: 4px; background: #2a2a2a; border-radius: 2px; overflow: hidden; }
    .progress-fill { height: 100%; background: #3b82f6; transition: width 0.2s; }
    .status-done { color: #22c55e; }
    .status-error { color: #ef4444; font-size: 12px; }
    .btn {
      padding: 8px 20px; border-radius: 6px; font-size: 14px; font-weight: 500;
      cursor: pointer; border: none;
    }
    .btn-primary { background: #3b82f6; color: white; }
    .btn-primary:hover { background: #2563eb; }
    .btn-primary:disabled { opacity: 0.5; cursor: default; }
    .btn-cancel { background: #2a2a2a; color: #e5e5e5; border: 1px solid #3a3a3a; }
    .actions { display: flex; gap: 8px; margin-top: 16px; justify-content: center; }
  `;

  private _onDragOver(e: DragEvent) {
    e.preventDefault();
    this._dragOver = true;
  }

  private _onDragLeave() { this._dragOver = false; }

  private _onDrop(e: DragEvent) {
    e.preventDefault();
    this._dragOver = false;
    if (e.dataTransfer?.files) {
      this._addFiles(e.dataTransfer.files);
    }
  }

  private _onFileInput(e: Event) {
    const input = e.target as HTMLInputElement;
    if (input.files) this._addFiles(input.files);
    input.value = '';
  }

  private _addFiles(fileList: FileList) {
    const newFiles: UploadFile[] = Array.from(fileList).map(file => ({
      file,
      id: crypto.randomUUID(),
      progress: 0,
      status: file.size > this.maxSize ? 'error' : 'pending',
      error: file.size > this.maxSize ? `Exceeds max size (${this._fmtSize(this.maxSize)})` : undefined,
    }));
    this._files = [...this._files, ...newFiles];
  }

  private _removeFile(id: string) {
    const f = this._files.find(f => f.id === id);
    if (f?.xhr) f.xhr.abort();
    this._files = this._files.filter(f => f.id !== id);
  }

  private async _uploadAll() {
    this._uploading = true;
    const pending = this._files.filter(f => f.status === 'pending');

    for (const uf of pending) {
      await this._uploadFile(uf);
    }
    this._uploading = false;

    // Auto-reload if all succeeded
    if (this._files.every(f => f.status === 'done')) {
      setTimeout(() => window.location.reload(), 500);
    }
  }

  private _uploadFile(uf: UploadFile): Promise<void> {
    return new Promise(resolve => {
      const xhr = new XMLHttpRequest();
      uf.xhr = xhr;
      uf.status = 'uploading';
      this._files = [...this._files];

      xhr.upload.onprogress = (e) => {
        if (e.lengthComputable) {
          uf.progress = Math.round(e.loaded / e.total * 100);
          this._files = [...this._files];
        }
      };

      xhr.onload = () => {
        uf.status = xhr.status < 400 ? 'done' : 'error';
        uf.error = xhr.status >= 400 ? `HTTP ${xhr.status}` : undefined;
        uf.progress = 100;
        this._files = [...this._files];
        resolve();
      };

      xhr.onerror = () => {
        uf.status = 'error';
        uf.error = 'Network error';
        this._files = [...this._files];
        resolve();
      };

      const form = new FormData();
      form.append('file', uf.file);
      if (this.folderId) form.append('folderId', this.folderId);

      xhr.open('POST', this.action);
      xhr.send(form);
    });
  }

  private _cancelAll() {
    for (const f of this._files) {
      if (f.xhr) f.xhr.abort();
    }
    this._files = [];
    this._uploading = false;
  }

  private _fmtSize(bytes: number): string {
    if (bytes < 1024) return `${bytes} B`;
    if (bytes < 1048576) return `${(bytes / 1024).toFixed(1)} KB`;
    return `${(bytes / 1048576).toFixed(1)} MB`;
  }

  render() {
    return html`
      <div class="zone ${this._dragOver ? 'active' : ''}"
           @dragover=${this._onDragOver}
           @dragleave=${this._onDragLeave}
           @drop=${this._onDrop}
           @click=${() => this.shadowRoot!.querySelector<HTMLInputElement>('#file-input')!.click()}>
        <div class="zone-icon">📂</div>
        <div class="zone-text">Drop files here or click to browse</div>
        <div class="zone-hint">Max ${this._fmtSize(this.maxSize)} per file</div>
        <input id="file-input" type="file" multiple @change=${this._onFileInput}>
      </div>

      ${this._files.length > 0 ? html`
        <div class="file-list">
          ${this._files.map(f => html`
            <div class="file-item">
              <span class="file-name">${f.file.name}</span>
              <span class="file-size">${this._fmtSize(f.file.size)}</span>
              ${f.status === 'uploading' ? html`
                <div class="progress-bar">
                  <div class="progress-fill" style="width:${f.progress}%"></div>
                </div>
              ` : f.status === 'done' ? html`
                <span class="status-done">✓</span>
              ` : f.status === 'error' ? html`
                <span class="status-error">${f.error}</span>
              ` : html`
                <span style="color:#737373">Ready</span>
              `}
              ${f.status !== 'uploading' ? html`
                <button @click=${(e: Event) => { e.stopPropagation(); this._removeFile(f.id); }}
                        style="background:none;border:none;color:#737373;cursor:pointer;font-size:16px;">✕</button>
              ` : ''}
            </div>
          `)}
        </div>
        <div class="actions">
          <button class="btn btn-primary" @click=${this._uploadAll}
                  ?disabled=${this._uploading || !this._files.some(f => f.status === 'pending')}>
            ${this._uploading ? 'Uploading...' : `Upload ${this._files.filter(f => f.status === 'pending').length} file(s)`}
          </button>
          <button class="btn btn-cancel" @click=${this._cancelAll}>Cancel</button>
        </div>
      ` : ''}
    `;
  }
}
