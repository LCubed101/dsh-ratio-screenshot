import { execFile } from 'node:child_process';
import { constants } from 'node:fs';
import { mkdtemp, open, rm } from 'node:fs/promises';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';

export const name = 'dsh-ratio-screenshot';
const route = '/' + name;
const run = promisify(execFile);
const recentFile = join(homedir(), 'Library/Application Support/比例截图/Recent/Latest.png');
const pngSignature = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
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
        if (path === route + '/recent' && req.method === 'POST') {
          if (!['127.0.0.1', '::1', '::ffff:127.0.0.1'].includes(req.socket?.remoteAddress) ||
              req.headers['x-dsh-ratio-screenshot'] !== '1' ||
              req.headers['sec-fetch-site'] === 'cross-site') return send(403, {});
          let file;
          try {
            file = await open(recentFile, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
            const info = await file.stat();
            if (!info.isFile() || info.size > 128 * 1024 * 1024) {
              return send(413, { message: '截图太大，请从桌面直接拖入对话框。' });
            }
            const bytes = await file.readFile();
            if (!bytes.subarray(0, 8).equals(pngSignature)) {
              return send(422, { message: '最近的截图文件无法读取，请重新截图。' });
            }
            res.writeHead(200, { 'content-type': 'image/png', 'cache-control': 'no-store',
              'x-content-type-options': 'nosniff', 'content-length': bytes.length });
            res.end(bytes);
          } catch (error) {
            if (error.code === 'ENOENT') return send(404, { message: '还没有最近截图，请先截一张。' });
            return send(500, { message: '无法读取最近截图，请从桌面拖入。' });
          } finally {
            if (file) await file.close().catch(() => {});
          }
          return;
        }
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
            await run('/usr/bin/xcrun', ['clang', '-fobjc-arc', '-framework', 'AppKit', '-framework', 'ScreenCaptureKit', '-framework', 'ApplicationServices',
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
