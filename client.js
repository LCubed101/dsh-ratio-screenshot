window.__ModuleLoader__.load({
  id: 'dsh-ratio-screenshot',
  factory(require) {
    const { createElement: h, useEffect, useRef, useState } = require('react');
    const panel = 'dsh-ratio-screenshot';
    const sidebarLabel = '📸 Screenshot';
    const presets = ['3:4 小红书', '1:1 方形', '4:3 横版', '9:16 竖版', '16:9 横版', '长截图', '自定义比例', '自由比例'];
    const freePreset = '7';
    const preferenceKey = 'dsh-ratio-screenshot:ratio';
    const preferenceEvent = 'dsh-ratio-screenshot:ratio-change';

    const styles = `
      .ratio-workspace {
        --ratio-ink: #24243b;
        --ratio-accent: #a53149;
        --ratio-line: #e0d8df;
        --ratio-paper: #fbf7f2;
        --ratio-window: #36364e;
        max-width: 920px;
        margin: 0 auto;
        padding: clamp(16px, 4vw, 44px);
      }
      .ratio-card {
        display: grid;
        grid-template-columns: minmax(0, 1fr) auto;
        align-items: center;
        gap: clamp(16px, 4vw, 48px);
        padding: clamp(22px, 4vw, 44px);
        background: var(--ratio-paper);
        color: var(--ratio-ink);
        border: 1px solid var(--ratio-line);
        border-radius: 24px;
      }
      .ratio-card h1 { margin: 0 0 10px; font-size: clamp(25px, 4vw, 40px); line-height: 1.15; }
      .ratio-card p { margin: 0 0 24px; line-height: 1.65; max-width: 30em; }
      .ratio-figure {
        display: grid;
        place-items: center;
        width: clamp(112px, 18vw, 176px);
        aspect-ratio: 3 / 4;
        border: 2px solid var(--ratio-accent);
        position: relative;
        border-radius: 4px;
      }
      .ratio-figure::before, .ratio-figure::after {
        content: '';
        position: absolute;
        width: 8px;
        height: 8px;
        background: var(--ratio-paper);
        border: 2px solid var(--ratio-accent);
      }
      .ratio-figure::before { top: -5px; left: -5px; }
      .ratio-figure::after { bottom: -5px; right: -5px; }
      .ratio-window {
        width: 100%;
        aspect-ratio: 16 / 10;
        display: grid;
        place-items: center;
        background: var(--ratio-window);
        color: #fff;
        font: 600 26px ui-monospace, monospace;
        box-shadow: inset 0 10px #52526b;
      }
      .ratio-guide { margin: 24px 4px 0; display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 16px; }
      .ratio-guide div { border-top: 1px solid var(--ratio-line); padding-top: 12px; }
      .ratio-guide dt { font-weight: 650; }
      .ratio-guide dd { margin: 6px 0 0; font-size: 13px; line-height: 1.6; }
      .ratio-tools {
        display: inline-flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 5px;
        position: relative;
      }
      .ratio-tools button, .ratio-tools select, .ratio-tools input {
        color: inherit;
        font: inherit;
        font-size: 12px;
        background: transparent;
        border: 1px solid currentColor;
        border-color: color-mix(in srgb, currentColor 23%, transparent);
        border-radius: 7px;
        min-height: 28px;
        padding: 3px 7px;
      }
      .ratio-tools select option { background: Canvas; color: CanvasText; }
      .ratio-tools button { cursor: pointer; white-space: nowrap; }
      .ratio-tools button:disabled { cursor: wait; opacity: .65; }
      .ratio-tools button:hover:not(:disabled) { background: color-mix(in srgb, currentColor 10%, transparent); }
      .ratio-tools button.ratio-primary { color: #fff; background: #a53149; border-color: #a53149; }
      .ratio-tools button.ratio-primary:hover:not(:disabled) { background: #87243a; }
      .ratio-tools :focus-visible, .ratio-sidebar:focus-visible { outline: 2px solid #f27b86; outline-offset: 2px; }
      .ratio-sidebar {
        background: transparent;
        color: inherit;
        border: 0;
        border-radius: 7px;
        padding: 8px 12px;
        text-align: left;
        cursor: pointer;
      }
      .ratio-sidebar:hover { background: color-mix(in srgb, currentColor 8%, transparent); }
      @media (prefers-color-scheme: dark) {
        .ratio-workspace { --ratio-ink: #f3edf3; --ratio-accent: #fc9197; --ratio-line: #4a4251; --ratio-paper: #292432; }
      }
      @media (max-width: 520px) {
        .ratio-card { grid-template-columns: 1fr; }
        .ratio-figure { display: none; }
        .ratio-guide { grid-template-columns: 1fr; }
      }
    `;

    function normalizeRatio(text) {
      const match = text.trim().match(/^(\d{1,4}):(\d{1,4})$/);
      if (!match) return '';
      const width = Number(match[1]), height = Number(match[2]);
      return width >= 1 && width <= 1000 && height >= 1 && height <= 1000 ? width + ':' + height : '';
    }

    function readPreference() {
      try {
        const stored = JSON.parse(window.localStorage.getItem(preferenceKey) || '{}');
        return {
          preset: /^[0-7]$/.test(stored?.preset) ? String(stored.preset) : freePreset,
          ratio: typeof stored?.ratio === 'string' ? normalizeRatio(stored.ratio) || '3:4' : '3:4',
        };
      } catch {
        return { preset: freePreset, ratio: '3:4' };
      }
    }

    function storePreference(value) {
      try { window.localStorage.setItem(preferenceKey, JSON.stringify(value)); } catch {}
      window.dispatchEvent(new CustomEvent(preferenceEvent, { detail: value }));
    }

    function CaptureButton({ composer, pluginContext } = {}) {
      const currentComposer = useRef(null);
      currentComposer.current = composer;
      useEffect(() => () => { currentComposer.current = null; }, []);
      const [preference, setPreference] = useState(readPreference);
      const [customRatio, setCustomRatio] = useState(() => readPreference().ratio);
      const { preset } = preference;

      useEffect(() => {
        const synchronize = (event) => {
          setPreference(event.detail);
          setCustomRatio(event.detail.ratio);
        };
        window.addEventListener(preferenceEvent, synchronize);
        return () => window.removeEventListener(preferenceEvent, synchronize);
      }, []);

      function choosePreset(event) {
        storePreference({ ...preference, preset: event.target.value });
      }
      const [busy, setBusy] = useState(false);
      const [message, setMessage] = useState('');

      async function capture() {
        let selection = preset;
        if (preset === '6') {
          const ratio = normalizeRatio(customRatio);
          if (!ratio) {
            setMessage('请输入宽:高，例如 2:3。宽和高须为 1–1000 的整数。');
            return;
          }
          storePreference({ preset, ratio });
          selection = 'custom/' + ratio;
        }
        setBusy(true);
        const tips = {
          '5': '自由框选后点「开始长截图」，上下滚动可实时拼接。',
          '7': '任意框选，松手后拖四角调整大小，拖框内移动。框上方可切换比例，按 Enter 保存。',
        };
        setMessage(tips[preset] || '拖动框选后按 Enter 截图。点「固定框调窗口」可让框留在原位，继续滚动页面。');
        try {
          const response = await fetch('/dsh-ratio-screenshot/capture/' + selection, {
            method: 'POST',
            headers: { 'x-dsh-ratio-screenshot': '1' },
          });
          const result = await response.json();
          if (!response.ok) throw new Error(result.message || '截图失败');
          setMessage(result.cancelled ? '' : '已保存到桌面并复制：' + result.filename);
        } catch (error) {
          setMessage(error.message);
        } finally {
          setBusy(false);
        }
      }

      async function attachRecentScreenshot() {
        const sessionId = currentComposer.current?.sessionId;
        if (!sessionId || typeof currentComposer.current?.inputActions?.addAttachments !== 'function') {
          setMessage('请先打开一个对话。');
          return;
        }
        setBusy(true);
        let drafts, conversation;
        try {
          const response = await fetch('/dsh-ratio-screenshot/recent', {
            method: 'POST',
            headers: { 'x-dsh-ratio-screenshot': '1' },
          });
          if (!response.ok) {
            const details = await response.json().catch(() => ({}));
            throw new Error(details.message || '无法获取最近截图。');
          }
          const png = await response.blob();
          if (currentComposer.current?.sessionId !== sessionId) return;
          conversation = pluginContext?.get('conversation');
          if (typeof conversation?.createDrafts !== 'function') throw new Error('当前对话不支持添加截图附件。');
          const file = new File([png], 'Screenshot.png', { type: 'image/png' });
          drafts = await conversation.createDrafts(sessionId, [file], true);
          const ids = Array.isArray(drafts) ? drafts.map((draft) => draft?.id).filter((id) => typeof id === 'string') : [];
          const current = currentComposer.current;
          if (current?.sessionId !== sessionId) return;
          if (!ids.length || current.inputActions.addAttachments(ids) !== true) {
            throw new Error('无法添加到当前草稿，可从桌面拖入截图。');
          }
          drafts = null;
          setMessage('已添加到当前对话草稿。');
        } catch (error) {
          if (currentComposer.current?.sessionId === sessionId) setMessage(error.message);
        } finally {
          if (Array.isArray(drafts)) {
            try { await conversation?.releaseDraftAttachments?.(drafts); } catch {}
          }
          if (currentComposer.current) setBusy(false);
        }
      }

      return h('div', { className: 'ratio-tools' },
        h('style', null, styles),
        h('select', {
          'aria-label': '截图比例',
          disabled: busy,
          value: preset,
          onChange: choosePreset,
        }, presets.map((label, index) => h('option', { key: label, value: String(index) }, label))),
        preset === '6' && h('input', {
          'aria-label': '自定义宽高比',
          disabled: busy,
          placeholder: '宽:高',
          value: customRatio,
          style: { width: 58 },
          onChange: (event) => setCustomRatio(event.target.value),
          onBlur: () => {
            const ratio = normalizeRatio(customRatio);
            if (ratio) storePreference({ preset, ratio });
          },
          onKeyDown: (event) => {
            if (event.key === 'Enter') {
              event.preventDefault();
              event.stopPropagation();
              capture();
            }
          },
        }),
        h('button', { type: 'button', className: 'ratio-primary', disabled: busy, onClick: capture }, busy ? '处理中…' : '截图'),
        composer && h('button', {
          type: 'button',
          disabled: busy,
          title: '把最近一张截图添加到当前草稿',
          onClick: attachRecentScreenshot,
        }, '最近截图'),
        message && h('span', {
          role: 'status',
          onClick: () => setMessage(''),
          style: { position: 'absolute', left: 0, width: 'min(290px, 75vw)', bottom: 'calc(100% + 6px)', overflowWrap: 'anywhere', pointerEvents: 'auto',
            zIndex: 20, background: 'Canvas', color: 'CanvasText', border: '1px solid GrayText',
            borderRadius: 8, padding: 9, fontSize: 12 },
        }, message));
    }

    return {
      inject: ['slots'],
      apply(ctx) {
        ctx.inject(['layout'], (scope) => {
          scope.slots.inject('sidebar.footer.action', () => scope.slots.register({
            name: 'sidebar.footer.action',
            id: panel,
            order: 52,
            label: () => sidebarLabel,
            inject: () => ({}),
          }, () => h('div', null,
            h('style', null, styles),
            h('button', {
              type: 'button',
              className: 'ratio-sidebar',
              onClick: () => scope.layout.selectPanel(panel),
            }, sidebarLabel))));

          scope.slots.inject('main', () => scope.slots.register({
            name: 'main',
            key: panel,
            inject: () => ({}),
          }, () => h('main', { className: 'ratio-workspace' },
            h('section', { className: 'ratio-card' },
              h('div', null,
                h('h1', null, 'Screenshot'),
                h('p', null, '选区上方可切换 3:4、1:1、自由比例或长截图。切到长截图后，直接在原框里滚动拼接。'),
                h(CaptureButton)),
              h('div', { className: 'ratio-figure', role: 'img', 'aria-label': '固定的 3:4 截图选区' },
                h('div', { className: 'ratio-window' }, '3:4'))),
            h('dl', { className: 'ratio-guide' },
              h('div', null, h('dt', null, '固定 3:4，继续滚动'), h('dd', null, '点「固定框调窗口」，再滚动网页或调整窗口。标题和正文都进框后，点「截图」。')),
              h('div', null, h('dt', null, '多屏拼成一张长图'), h('dd', null, '在 macOS 14+ 选择「长截图」，自由框选后上下滚动，可边截边看拼接预览。')),
              h('div', null, h('dt', null, '发进对话'), h('dd', null, '在输入框旁点击「最近截图」，把图片添加到草稿。'))))));

        });

        ctx.slots.inject('conversation.input.left', () => ctx.slots.register({
          name: 'conversation.input.left',
          id: 'dsh-ratio-screenshot',
          order: 21,
          label: () => 'Screenshot',
          inject: (sessionId) => ({ sessionId: typeof sessionId === 'string' ? sessionId : undefined }),
        }, (props) => h(CaptureButton, { composer: props, pluginContext: ctx })));
      },
    };
  },
});
