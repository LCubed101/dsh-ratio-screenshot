window.__ModuleLoader__.load({
  id: 'dsh-ratio-screenshot',
  factory(require) {
    const { createElement: h, useEffect, useState } = require('react');
    const panel = 'dsh-ratio-screenshot';
    const sidebarLabel = '📸 小红书比例截图';
    const presets = ['3:4 小红书', '1:1 方形', '4:3 横版', '9:16 竖版', '16:9 横版', '长截图', '自定义比例'];
    const preferenceKey = 'dsh-ratio-screenshot:ratio';
    const preferenceEvent = 'dsh-ratio-screenshot:ratio-change';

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
          preset: /^[0-6]$/.test(stored?.preset) ? String(stored.preset) : '0',
          ratio: typeof stored?.ratio === 'string' ? normalizeRatio(stored.ratio) || '3:4' : '3:4',
        };
      } catch {
        return { preset: '0', ratio: '3:4' };
      }
    }

    function storePreference(value) {
      try { window.localStorage.setItem(preferenceKey, JSON.stringify(value)); } catch {}
      window.dispatchEvent(new CustomEvent(preferenceEvent, { detail: value }));
    }

    function CaptureButton() {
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
        setMessage(preset === '5' ? '自由框选后点「开始长截图」' : '拖动框选，双击框内或按 Enter 截图，Esc 取消');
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

      return h('div', { style: { display: 'inline-flex', alignItems: 'center', gap: 6, position: 'relative' } },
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
        h('button', { type: 'button', disabled: busy, onClick: capture }, busy ? '截图中…' : '截图'),
        message && h('span', {
          role: 'status',
          onClick: () => setMessage(''),
          style: { position: 'absolute', bottom: '100%', left: 0, minWidth: 215, pointerEvents: 'auto',
            zIndex: 20, background: 'Canvas', color: 'CanvasText', border: '1px solid GrayText',
            borderRadius: 6, padding: 6, fontSize: 12 },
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
          }, () => h('button', {
            type: 'button',
            onClick: () => scope.layout.selectPanel(panel),
            style: { border: 0, background: 'transparent', color: 'inherit',
              textAlign: 'left', padding: '8px 12px', cursor: 'pointer' },
          }, sidebarLabel)));

          scope.slots.inject('main', () => scope.slots.register({
            name: 'main',
            key: panel,
            inject: () => ({}),
          }, () => h('main', { style: { padding: 24 } },
            h('h1', null, '小红书比例截图'),
            h('p', null, '框好后可直接拖动框内。按住空格滚动网页，松开继续拖框。点「截图」或按 Enter 保存 PNG。'),
            h(CaptureButton))));
        });

        ctx.slots.inject('conversation.input.left', () => ctx.slots.register({
          name: 'conversation.input.left',
          id: 'dsh-ratio-screenshot',
          order: 21,
          label: () => '小红书比例截图',
        }, () => h(CaptureButton)));
      },
    };
  },
});
