import { execFile } from 'node:child_process';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';

export const name = 'dsh-ratio-screenshot';
const route = '/' + name;
const run = promisify(execFile);
const source = fileURLToPath(new URL('./native/capture.m', import.meta.url));

export function apply(ctx) {
  let capturing = false;

  ctx.inject(['webServer'], (scope) => {
    scope.effect(() => scope.webServer.register({
      kind: 'prefix',
      path: route,
      async handler(req, res) {
        const send = (status, payload) => {
          res.writeHead(status, {
            'content-type': 'application/json; charset=utf-8',
            'cache-control': 'no-store',
          });
          res.end(JSON.stringify(payload));
        };
        const path = new URL(req.url, 'http://localhost').pathname;
        const match = path.match(/^\/dsh-ratio-screenshot\/capture\/(?:([0-5])|custom\/([1-9]\d{0,3}):([1-9]\d{0,3}))$/);
        if (req.method !== 'POST' || !match) return send(404, {});
        if (req.headers['x-dsh-ratio-screenshot'] !== '1' ||
            req.headers['sec-fetch-site'] === 'cross-site') return send(403, {});
        if (!match[1] && (Number(match[2]) > 1000 || Number(match[3]) > 1000)) {
          return send(400, { message: '宽高比请分别输入 1–1000 的整数。' });
        }
        const captureArgs = match[1] ? [match[1]] : ['custom', match[2] + ':' + match[3]];
        if (process.platform !== 'darwin') return send(400, { message: '此版本需要 macOS。' });
        if (capturing) return send(409, { message: '已有截图框打开。' });

        capturing = true;
        let directory;
        try {
          directory = await mkdtemp(join(tmpdir(), 'dsh-ratio-screenshot-'));
          const binary = join(directory, 'capture');
          try {
            await run('/usr/bin/xcrun', ['clang', '-fobjc-arc', '-framework', 'AppKit', '-framework', 'ScreenCaptureKit',
              source, '-o', binary], { timeout: 60_000 });
          } catch {
            return send(500, { message: '无法编译截图组件。请确认已安装 Xcode 命令行工具（xcode-select --install）。' });
          }
          const result = await run(binary, captureArgs, { timeout: 300_000 });
          return send(200, { filename: result.stdout.trim() });
        } catch (error) {
          if (error.code === 3) return send(200, { cancelled: true });
          return send(500, { message: error.stderr?.trim() || '截图未完成，请重试。' });
        } finally {
          capturing = false;
          if (directory) await rm(directory, { recursive: true, force: true }).catch(() => {});
        }
      },
    }), '比例截图');
  });
}
