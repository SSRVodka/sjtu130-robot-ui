import socket from '@ohos.net.socket';
import media from '@ohos.multimedia.media';
import common from '@ohos.app.ability.common';
import util from '@ohos.util';
import {audioServerLogger} from './Logger';

export const AUDIO_SERVER_PORT = 8888;

export class AudioServerManager {
  private static inst: AudioServerManager | null = null;

  private server: socket.TCPSocketServer | null = null;
  private player: media.AVPlayer | null = null;

  private playing: boolean = false;
  private currentFile: string = '';

  private readonly ctx: common.UIAbilityContext;
  private readonly decoder = util.TextDecoder.create('utf-8');

  private constructor(ctx: common.UIAbilityContext) {
    this.ctx = ctx;
  }

  // ───────────────── Singleton ─────────────────
  static getInstance(ctx?: common.UIAbilityContext): AudioServerManager {
    if (!AudioServerManager.inst) {
      if (!ctx) {
        throw new Error('AudioServerManager: context required on first call');
      }
      AudioServerManager.inst = new AudioServerManager(ctx);
    }
    return AudioServerManager.inst;
  }

  // ───────────────── Lifecycle ─────────────────
  async start(): Promise<void> {
    if (this.server) return;

    this.server = socket.constructTCPSocketServerInstance();

    await this.server.listen({
      address: '0.0.0.0',
      port: AUDIO_SERVER_PORT
    });

    this.server.on('connect', (conn: socket.TCPSocketConnection) => {
      this.handleConn(conn);
    });

    audioServerLogger.info(`listening on :${AUDIO_SERVER_PORT}`);
  }

  async destroy(): Promise<void> {
    await this.releasePlayer();

    if (this.server) {
      this.server.off('connect');
      try {
        await this.server.close();
      } catch (_) {}
      this.server = null;
    }

    AudioServerManager.inst = null;
  }

  // ───────────────── HTTP ─────────────────
  private handleConn(conn: socket.TCPSocketConnection): void {
    conn.on('message', async (info: socket.SocketMessageInfo) => {
      let statusCode = 200;
      let statusText = 'OK';
      let body = '';
      let contentType = 'text/plain';

      try {
        const raw = this.decoder.decodeToString(
          new Uint8Array(info.message)
        );

        const lines = raw.split('\r\n');
        if (lines.length === 0) return;

        const req = lines[0].split(' ');
        if (req.length < 2) return;

        const method = req[0].toUpperCase();
        const fullPath = req[1];

        const path_and_qs = fullPath.split('?');
        const path = path_and_qs[0];
        const qs = path_and_qs.length > 1 ? path_and_qs[1] : "";
        const params = AudioServerManager.parseQS(qs);

        if (method === 'PUT' && path === '/play') {
          const file = params['file'];
          if (!file) {
            statusCode = 400;
            statusText = 'Bad Request';
            body = 'missing file param';
          } else {
            await this.handlePlay(file);
            body = 'ok';
          }
        } else if (method === 'PUT' && path === '/stop') {
          await this.handleStop();
          body = 'ok';
        } else if (method === 'GET' && path === '/status') {
          contentType = 'application/json';
          body = JSON.stringify({
            playing: this.playing,
            file: this.currentFile
          });
        } else {
          statusCode = 404;
          statusText = 'Not Found';
          body = 'not found';
        }
      } catch (e) {
        audioServerLogger.error(`request error: ${JSON.stringify(e)}`);
        statusCode = 500;
        statusText = 'Internal Server Error';
        body = 'server error';
      }

      const resp =
        `HTTP/1.1 ${statusCode} ${statusText}\r\n` +
          `Content-Type: ${contentType}; charset=utf-8\r\n` +
          `Connection: close\r\n\r\n` +
          body;

      try {
        await conn.send({ data: resp });
      } catch (e) {
        audioServerLogger.error(`send failed: ${JSON.stringify(e)}`);
      }

      try {
        await conn.close();
      } catch (_) {}
    });
  }

  // ───────────────── Audio ─────────────────
  private async handlePlay(file: string): Promise<void> {
    if (this.playing || this.player) {
      await this.handleStop();
    }

    await this.playSound(file);
  }

  private async handleStop(): Promise<void> {
    if (this.player && this.playing) {
      try {
        await this.player.stop();
      } catch (_) {}
    }
  }

  private async playSound(file: string): Promise<void> {
    const fd = await this.ctx.resourceManager.getRawFd(file);
    const p = await media.createAVPlayer();
    this.player = p;
    this.currentFile = file;

    p.on('stateChange', async (state: string) => {
      switch (state) {
        case 'initialized':
          await p.prepare();
          break;

        case 'prepared':
          await p.play();
          break;

        case 'playing':
          this.playing = true;
          audioServerLogger.info(`playing: ${file}`);
          break;

        case 'completed':
        case 'stopped':
        case 'error':
          this.playing = false;

          if (this.player) {
            try {
              await this.player.release();
            } catch (e) {
              audioServerLogger.error(`release error: ${JSON.stringify(e)}`);
            }
            this.player = null;
          }
          break;
      }
    });

    p.fdSrc = {
      fd: fd.fd,
      offset: fd.offset,
      length: fd.length
    };
  }

  private async releasePlayer(): Promise<void> {
    const p = this.player;
    this.player = null;
    this.playing = false;
    this.currentFile = '';

    if (p) {
      try { await p.stop(); } catch (_) {}
      try { await p.release(); } catch (_) {}
    }
  }

  // ───────────────── Utils ─────────────────
  private static parseQS(qs: string): Record<string, string> {
    const out: Record<string, string> = {};
    if (!qs) return out;

    const pairs = qs.split('&');
    for (const seg of pairs) {
      if (!seg) continue;
      const kv = seg.split('=');
      const k = decodeURIComponent(kv[0]);
      const v = kv.length > 1 ? decodeURIComponent(kv[1]) : '';
      out[k] = v;
    }
    return out;
  }
}