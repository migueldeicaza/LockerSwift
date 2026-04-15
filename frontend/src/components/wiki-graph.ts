import { LitElement, html, css } from 'lit';
import { customElement, property, state } from 'lit/decorators.js';
import { forceSimulation, forceLink, forceManyBody, forceCenter, forceCollide } from 'd3-force';

interface GraphNode {
  id: string;
  label: string;
  x?: number;
  y?: number;
  vx?: number;
  vy?: number;
  fx?: number | null;
  fy?: number | null;
}

interface GraphLink {
  source: string | GraphNode;
  target: string | GraphNode;
}

@customElement('locker-wiki-graph')
export class LockerWikiGraph extends LitElement {
  /** JSON string: { nodes: [{id, label}], links: [{source, target}] } */
  @property() data = '';

  @state() private _hoveredNode: GraphNode | null = null;

  private _nodes: GraphNode[] = [];
  private _links: GraphLink[] = [];
  private _simulation: any = null;
  private _canvas!: HTMLCanvasElement;
  private _ctx!: CanvasRenderingContext2D;
  private _transform = { x: 0, y: 0, k: 1 };
  private _dragNode: GraphNode | null = null;
  private _width = 800;
  private _height = 500;

  static styles = css`
    :host { display: block; }
    .container { position: relative; border: 1px solid #2a2a2a; border-radius: 8px; overflow: hidden; background: #0a0a0a; }
    canvas { display: block; cursor: grab; }
    canvas:active { cursor: grabbing; }
    .tooltip {
      position: absolute; padding: 6px 12px; background: #1e1e1e; border: 1px solid #3a3a3a;
      border-radius: 6px; font-size: 13px; color: #e5e5e5; pointer-events: none;
      font-family: -apple-system, system-ui, sans-serif;
    }
    .legend {
      position: absolute; bottom: 8px; left: 8px; font-size: 11px; color: #525252;
      font-family: -apple-system, system-ui, sans-serif;
    }
  `;

  connectedCallback() {
    super.connectedCallback();
    this._parseData();
  }

  firstUpdated() {
    this._canvas = this.shadowRoot!.querySelector('canvas')!;
    this._ctx = this._canvas.getContext('2d')!;
    this._initSimulation();
  }

  private _parseData() {
    if (!this.data) return;
    try {
      const parsed = JSON.parse(this.data);
      this._nodes = (parsed.nodes || []).map((n: any) => ({ ...n }));
      this._links = (parsed.links || []).map((l: any) => ({ ...l }));
    } catch { /* ignore parse errors */ }
  }

  private _initSimulation() {
    if (!this._nodes.length) return;

    this._simulation = forceSimulation(this._nodes as any)
      .force('link', forceLink(this._links as any).id((d: any) => d.id).distance(80))
      .force('charge', forceManyBody().strength(-200))
      .force('center', forceCenter(this._width / 2, this._height / 2))
      .force('collide', forceCollide(30))
      .on('tick', () => this._draw());
  }

  private _draw() {
    const ctx = this._ctx;
    const dpr = window.devicePixelRatio || 1;
    const w = this._width;
    const h = this._height;

    ctx.save();
    ctx.clearRect(0, 0, w * dpr, h * dpr);
    ctx.scale(dpr, dpr);

    // Apply transform
    ctx.translate(this._transform.x, this._transform.y);
    ctx.scale(this._transform.k, this._transform.k);

    // Draw links
    ctx.strokeStyle = '#2a2a2a';
    ctx.lineWidth = 1;
    for (const link of this._links) {
      const s = link.source as GraphNode;
      const t = link.target as GraphNode;
      if (s.x == null || t.x == null) continue;

      // Highlight links connected to hovered node
      if (this._hoveredNode && (s.id === this._hoveredNode.id || t.id === this._hoveredNode.id)) {
        ctx.strokeStyle = '#3b82f6';
        ctx.lineWidth = 2;
      } else {
        ctx.strokeStyle = '#2a2a2a';
        ctx.lineWidth = 1;
      }

      ctx.beginPath();
      ctx.moveTo(s.x, s.y!);
      ctx.lineTo(t.x, t.y!);
      ctx.stroke();
    }

    // Draw nodes
    for (const node of this._nodes) {
      if (node.x == null) continue;
      const isHovered = this._hoveredNode?.id === node.id;
      const isNeighbor = this._hoveredNode && this._links.some(l => {
        const s = (l.source as GraphNode).id;
        const t = (l.target as GraphNode).id;
        return (s === this._hoveredNode!.id && t === node.id) ||
               (t === this._hoveredNode!.id && s === node.id);
      });

      const radius = isHovered ? 8 : 6;
      const color = isHovered ? '#3b82f6' : isNeighbor ? '#60a5fa' : '#525252';

      ctx.beginPath();
      ctx.arc(node.x, node.y!, radius, 0, 2 * Math.PI);
      ctx.fillStyle = color;
      ctx.fill();

      // Label
      ctx.fillStyle = isHovered || isNeighbor ? '#e5e5e5' : '#737373';
      ctx.font = `${isHovered ? '13' : '11'}px -apple-system, system-ui, sans-serif`;
      ctx.textAlign = 'center';
      ctx.fillText(node.label, node.x, node.y! + radius + 14);
    }

    ctx.restore();
  }

  private _hitTest(mx: number, my: number): GraphNode | null {
    const { x, y, k } = this._transform;
    const wx = (mx - x) / k;
    const wy = (my - y) / k;
    for (const node of this._nodes) {
      if (node.x == null) continue;
      const dx = wx - node.x;
      const dy = wy - node.y!;
      if (dx * dx + dy * dy < 100) return node;
    }
    return null;
  }

  private _onMouseMove(e: MouseEvent) {
    const rect = this._canvas.getBoundingClientRect();
    const mx = e.clientX - rect.left;
    const my = e.clientY - rect.top;

    if (this._dragNode) {
      const { x, y, k } = this._transform;
      this._dragNode.fx = (mx - x) / k;
      this._dragNode.fy = (my - y) / k;
      this._simulation?.alpha(0.3).restart();
      return;
    }

    const node = this._hitTest(mx, my);
    this._hoveredNode = node;
    this._canvas.style.cursor = node ? 'pointer' : 'grab';
    this._draw();
  }

  private _onMouseDown(e: MouseEvent) {
    const rect = this._canvas.getBoundingClientRect();
    const node = this._hitTest(e.clientX - rect.left, e.clientY - rect.top);
    if (node) {
      this._dragNode = node;
      node.fx = node.x;
      node.fy = node.y;
    }
  }

  private _onMouseUp() {
    if (this._dragNode) {
      this._dragNode.fx = null;
      this._dragNode.fy = null;
      this._dragNode = null;
      this._simulation?.alpha(0.3).restart();
    }
  }

  private _onWheel(e: WheelEvent) {
    e.preventDefault();
    const factor = e.deltaY > 0 ? 0.9 : 1.1;
    const rect = this._canvas.getBoundingClientRect();
    const mx = e.clientX - rect.left;
    const my = e.clientY - rect.top;

    this._transform.k *= factor;
    this._transform.k = Math.max(0.1, Math.min(5, this._transform.k));
    this._transform.x = mx - (mx - this._transform.x) * factor;
    this._transform.y = my - (my - this._transform.y) * factor;
    this._draw();
  }

  render() {
    const dpr = typeof window !== 'undefined' ? window.devicePixelRatio || 1 : 1;
    return html`
      <div class="container">
        <canvas width=${this._width * dpr} height=${this._height * dpr}
                style="width:${this._width}px;height:${this._height}px"
                @mousemove=${this._onMouseMove}
                @mousedown=${this._onMouseDown}
                @mouseup=${this._onMouseUp}
                @mouseleave=${this._onMouseUp}
                @wheel=${this._onWheel}></canvas>
        <div class="legend">Scroll to zoom · Drag nodes · Hover to highlight</div>
      </div>
    `;
  }
}
