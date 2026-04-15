import { LitElement, html, css, nothing } from 'lit';
import { customElement, property, state } from 'lit/decorators.js';
import { Marked } from 'marked';
import { unsafeHTML } from 'lit/directives/unsafe-html.js';

const marked = new Marked();

@customElement('locker-chat-message')
export class LockerChatMessage extends LitElement {
  @property() role: 'user' | 'assistant' | 'system' | 'tool' = 'user';
  @property() content = '';
  @property() model = '';
  /** If true, content is still streaming — show cursor */
  @property({ type: Boolean }) streaming = false;

  @state() private _copiedBlock = -1;

  static styles = css`
    :host { display: block; margin-bottom: 16px; font-family: -apple-system, system-ui, sans-serif; }
    .message { max-width: 85%; }
    .user { text-align: right; }
    .user .bubble { background: #3b82f6; color: white; display: inline-block; }
    .assistant .bubble { background: #1e1e1e; color: #e5e5e5; }
    .tool .bubble { background: #1a1a2e; color: #a3a3a3; border: 1px solid #2a2a3a; font-size: 13px; }
    .bubble {
      padding: 12px 16px; border-radius: 12px; text-align: left;
      font-size: 14px; line-height: 1.6; word-wrap: break-word;
    }
    .model-tag { font-size: 11px; color: #525252; margin-top: 2px; }
    .cursor { animation: blink 1s infinite; }
    @keyframes blink { 0%,50% { opacity: 1; } 51%,100% { opacity: 0; } }

    /* Markdown styles */
    .bubble p { margin: 0 0 8px; }
    .bubble p:last-child { margin-bottom: 0; }
    .bubble ul, .bubble ol { margin: 4px 0; padding-left: 20px; }
    .bubble h1, .bubble h2, .bubble h3 { margin: 12px 0 6px; }
    .bubble h1 { font-size: 18px; } .bubble h2 { font-size: 16px; } .bubble h3 { font-size: 15px; }
    .bubble a { color: #60a5fa; }
    .bubble blockquote {
      border-left: 3px solid #3a3a3a; margin: 8px 0; padding: 4px 12px; color: #a3a3a3;
    }
    .bubble table { border-collapse: collapse; margin: 8px 0; font-size: 13px; }
    .bubble th, .bubble td { border: 1px solid #3a3a3a; padding: 4px 8px; }
    .bubble th { background: #1a1a1a; }

    /* Code blocks */
    .code-block { position: relative; margin: 8px 0; }
    .code-header {
      display: flex; justify-content: space-between; align-items: center;
      padding: 6px 12px; background: #0a0a0a; border-radius: 6px 6px 0 0;
      border: 1px solid #2a2a2a; border-bottom: none; font-size: 12px; color: #737373;
    }
    .code-header button {
      padding: 2px 8px; background: #2a2a2a; border: 1px solid #3a3a3a;
      border-radius: 4px; color: #a3a3a3; cursor: pointer; font-size: 11px;
    }
    .code-header button:hover { background: #3a3a3a; }
    pre {
      margin: 0; padding: 12px; background: #0a0a0a; border: 1px solid #2a2a2a;
      border-radius: 0 0 6px 6px; overflow-x: auto; font-size: 13px;
      font-family: 'SF Mono', 'Menlo', 'Consolas', monospace; line-height: 1.5;
    }
    .bubble code:not(pre code) {
      padding: 2px 6px; background: #2a2a2a; border-radius: 4px;
      font-size: 13px; font-family: 'SF Mono', monospace;
    }
    .wrap pre { white-space: pre-wrap; word-break: break-all; }
  `;

  private _renderMarkdown(): string {
    if (this.role === 'user') {
      return this.content
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/\n/g, '<br>');
    }

    let rendered = marked.parse(this.content) as string;

    // Wrap code blocks with header (copy button + lang label)
    let blockIndex = 0;
    rendered = rendered.replace(/<pre><code(?:\s+class="language-(\w+)")?>([\s\S]*?)<\/code><\/pre>/g,
      (_match, lang, code) => {
        const idx = blockIndex++;
        const langLabel = lang || 'code';
        return `<div class="code-block" data-idx="${idx}">
          <div class="code-header">
            <span>${langLabel}</span>
            <button data-copy="${idx}">Copy</button>
          </div>
          <pre><code>${code}</code></pre>
        </div>`;
      });

    return rendered;
  }

  private _handleClick(e: Event) {
    const target = e.target as HTMLElement;
    if (target.hasAttribute('data-copy')) {
      const idx = parseInt(target.getAttribute('data-copy')!);
      const block = this.shadowRoot!.querySelector(`.code-block[data-idx="${idx}"] code`);
      if (block) {
        navigator.clipboard.writeText(block.textContent || '');
        this._copiedBlock = idx;
        target.textContent = 'Copied!';
        setTimeout(() => {
          this._copiedBlock = -1;
          target.textContent = 'Copy';
        }, 2000);
      }
    }
  }

  render() {
    const renderedHTML = this._renderMarkdown();

    return html`
      <div class="message ${this.role}" @click=${this._handleClick}>
        <div class="bubble">
          ${unsafeHTML(renderedHTML)}
          ${this.streaming ? html`<span class="cursor">▊</span>` : nothing}
        </div>
        ${this.model ? html`<div class="model-tag">${this.model}</div>` : nothing}
      </div>
    `;
  }
}
