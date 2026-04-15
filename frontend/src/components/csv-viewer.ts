import { LitElement, html, css, nothing } from 'lit';
import { customElement, property, state } from 'lit/decorators.js';

interface Row { cells: string[]; }

@customElement('locker-csv-viewer')
export class LockerCsvViewer extends LitElement {
  @property() src = '';
  @property() data = '';

  @state() private _headers: string[] = [];
  @state() private _rows: Row[] = [];
  @state() private _filteredRows: Row[] = [];
  @state() private _sortCol = -1;
  @state() private _sortAsc = true;
  @state() private _search = '';
  @state() private _page = 0;
  @state() private _loading = true;

  private _pageSize = 100;

  static styles = css`
    :host { display: block; font-family: -apple-system, system-ui, sans-serif; color: #e5e5e5; }
    .toolbar {
      display: flex; align-items: center; gap: 8px; padding: 8px 12px;
      background: #1e1e1e; border-radius: 8px 8px 0 0; border: 1px solid #2a2a2a;
      font-size: 13px;
    }
    .toolbar input {
      flex: 1; padding: 6px 10px; background: #141414; border: 1px solid #3a3a3a;
      border-radius: 4px; color: #e5e5e5; font-size: 13px; min-width: 120px;
    }
    .toolbar button {
      padding: 4px 10px; background: #2a2a2a; border: 1px solid #3a3a3a;
      border-radius: 4px; color: #e5e5e5; cursor: pointer; font-size: 13px;
    }
    .toolbar button:hover { background: #3a3a3a; }
    .toolbar button:disabled { opacity: 0.4; cursor: default; }
    .table-wrap {
      overflow: auto; max-height: 60vh;
      border: 1px solid #2a2a2a; border-top: none; border-radius: 0 0 8px 8px;
    }
    table { width: 100%; border-collapse: collapse; font-size: 13px; }
    th {
      position: sticky; top: 0; background: #1e1e1e; padding: 8px 12px;
      text-align: left; border-bottom: 2px solid #2a2a2a; cursor: pointer;
      user-select: none; white-space: nowrap;
    }
    th:hover { background: #2a2a2a; }
    .sort-indicator { margin-left: 4px; font-size: 10px; }
    td {
      padding: 6px 12px; border-bottom: 1px solid #1e1e1e;
      max-width: 300px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
    }
    tr:hover td { background: #1e1e1e; }
    .row-num { color: #525252; font-size: 11px; width: 40px; text-align: right; }
    .info { color: #737373; font-size: 12px; }
  `;

  async connectedCallback() {
    super.connectedCallback();
    if (this.data) {
      this._parseCSV(this.data);
    } else if (this.src) {
      const resp = await fetch(this.src);
      const text = await resp.text();
      this._parseCSV(text);
    }
  }

  private _parseCSV(text: string) {
    const lines = text.split('\n').filter(l => l.trim());
    if (lines.length === 0) { this._loading = false; return; }

    this._headers = this._parseLine(lines[0]);
    this._rows = lines.slice(1).map(line => ({ cells: this._parseLine(line) }));
    this._filteredRows = [...this._rows];
    this._loading = false;
  }

  private _parseLine(line: string): string[] {
    const cells: string[] = [];
    let current = '';
    let inQuotes = false;
    for (const ch of line) {
      if (ch === '"') { inQuotes = !inQuotes; }
      else if (ch === ',' && !inQuotes) { cells.push(current.trim()); current = ''; }
      else { current += ch; }
    }
    cells.push(current.trim());
    return cells;
  }

  private _sort(colIndex: number) {
    if (this._sortCol === colIndex) {
      this._sortAsc = !this._sortAsc;
    } else {
      this._sortCol = colIndex;
      this._sortAsc = true;
    }
    this._applyFilter();
  }

  private _onSearch(e: Event) {
    this._search = (e.target as HTMLInputElement).value;
    this._page = 0;
    this._applyFilter();
  }

  private _applyFilter() {
    let rows = this._rows;
    if (this._search) {
      const q = this._search.toLowerCase();
      rows = rows.filter(r => r.cells.some(c => c.toLowerCase().includes(q)));
    }
    if (this._sortCol >= 0) {
      const col = this._sortCol;
      const dir = this._sortAsc ? 1 : -1;
      rows = [...rows].sort((a, b) => {
        const av = a.cells[col] || '';
        const bv = b.cells[col] || '';
        const an = parseFloat(av), bn = parseFloat(bv);
        if (!isNaN(an) && !isNaN(bn)) return (an - bn) * dir;
        return av.localeCompare(bv) * dir;
      });
    }
    this._filteredRows = rows;
  }

  private get _pageRows() {
    const start = this._page * this._pageSize;
    return this._filteredRows.slice(start, start + this._pageSize);
  }

  private get _totalPages() {
    return Math.ceil(this._filteredRows.length / this._pageSize);
  }

  render() {
    if (this._loading) return html`<div style="padding:40px;text-align:center;color:#737373">Loading CSV...</div>`;

    return html`
      <div class="toolbar">
        <input type="text" placeholder="Search rows..." @input=${this._onSearch} .value=${this._search}>
        <span class="info">${this._filteredRows.length} rows</span>
        <span style="color:#525252">·</span>
        <button @click=${() => { this._page = Math.max(0, this._page - 1); }} ?disabled=${this._page === 0}>← Prev</button>
        <span class="info">${this._page + 1} / ${this._totalPages || 1}</span>
        <button @click=${() => { this._page = Math.min(this._totalPages - 1, this._page + 1); }} ?disabled=${this._page >= this._totalPages - 1}>Next →</button>
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th class="row-num">#</th>
              ${this._headers.map((h, i) => html`
                <th @click=${() => this._sort(i)}>
                  ${h}
                  ${this._sortCol === i
                    ? html`<span class="sort-indicator">${this._sortAsc ? '▲' : '▼'}</span>`
                    : nothing}
                </th>
              `)}
            </tr>
          </thead>
          <tbody>
            ${this._pageRows.map((row, i) => html`
              <tr>
                <td class="row-num">${this._page * this._pageSize + i + 1}</td>
                ${row.cells.map(c => html`<td title=${c}>${c}</td>`)}
              </tr>
            `)}
          </tbody>
        </table>
      </div>
    `;
  }
}
