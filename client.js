window.__ModuleLoader__.load({
  id: 'dsh-ratio-screenshot',
  factory(require) {
    const { createElement: h, useState } = require('react');
    const panel = 'dsh-ratio-screenshot';
    const sidebarLabel = '📸 小红书比例截图';
    const presets = ['3:4 小红书', '1:1 方形', '4:3 横版', '9:16 竖版', '16:9 横版', '长截图'];

    function CaptureButton() {
      const [preset, setPreset] = useState('0');
      const [busy, setBusy] = useState(false);
      const [message, setMessage] = useState('');

      async function capture() {
        setBusy(true);
        setMessage(preset === '5' ? '自由框选后点「开始长截图」' : '拖动框选，双击框内或按 Enter 截图，Esc 取消');
        try {
          const response = await fetch('/dsh-ratio-screenshot/capture/' + preset, {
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
          onChange: (event) => setPreset(event.target.value),
        }, presets.map((label, index) => h('option', { key: label, value: String(index) }, label))),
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
