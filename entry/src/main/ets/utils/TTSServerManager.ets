import socket from '@ohos.net.socket';
import audio from '@ohos.multimedia.audio';

import { ttsServerLogger } from './Logger'


export class TTSPlayerService {
  private SERVER_PORT: number = 9999;
  private server: socket.TCPSocketServer | null = null;
  private client: socket.TCPSocketConnection | null = null;

  // 音频播放相关
  private audioRenderer: audio.AudioRenderer | null = null;

  // 音频数据缓冲队列
  private audioQueue: ArrayBuffer[] = [];
  // 标记是否正在写入（防止并发）
  private isProcessingQueue: boolean = false;

  // 配置
  private readonly SAMPLE_RATE: audio.AudioSamplingRate = audio.AudioSamplingRate.SAMPLE_RATE_24000;
  private readonly CHANNEL: audio.AudioChannel = audio.AudioChannel.CHANNEL_1;

  constructor() {
    this.initTCPServer();
  }

  /**
   * 初始化 TCP 服务器
   * 严格参考了提供的 Socket 代码结构
   */
  private initTCPServer(): void {
    try {
      // 1. 使用工厂方法创建 Server 实例 (参考代码写法)
      this.server = socket.constructTCPSocketServerInstance();

      // 2. 监听端口
      // 注意：API 22 使用 NetAddress 接口
      const address: socket.NetAddress = {
        address: '0.0.0.0',
        port: this.SERVER_PORT
      };

      this.server.listen(address).then(() => {
        ttsServerLogger.info(`Server listening on port ${this.SERVER_PORT}`);
      }).catch((err: Error) => {
        ttsServerLogger.error(`Server listen failed: ${err.message}`);
      });

      // 3. 监听连接事件
      this.server.on('connect', (connection: socket.TCPSocketConnection) => {
        this.handleConnection(connection);
      });

    } catch (err) {
      ttsServerLogger.error(`Server init error: ${err}`);
    }
  }

  /**
   * 处理客户端连接
   * @param connection - TCPSocketConnection 实例
   */
  private handleConnection(connection: socket.TCPSocketConnection): void {
    this.client = connection;
    ttsServerLogger.info('Client connected, clientId:', connection.clientId);

    // 初始化播放器
    this.initAudioRenderer();

    // 监听数据接收
    this.client.on('message', (info: socket.SocketMessageInfo) => {
      this.onSocketMessage(info);
    });

    // 监听客户端关闭
    this.client.on('close', () => {
      ttsServerLogger.info('Client disconnected');
    });
  }

  /**
   * 初始化 AudioRenderer
   */
  private async initAudioRenderer(): Promise<void> {
    try {
      // 1. 配置流信息
      let streamInfo: audio.AudioStreamInfo = {
        samplingRate: this.SAMPLE_RATE, // 直接使用 Enum
        channels: this.CHANNEL,         // 直接使用 Enum
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
      };

      // 2. 配置播放器信息
      let rendererInfo: audio.AudioRendererInfo = {
        usage: audio.StreamUsage.STREAM_USAGE_VOICE_ASSISTANT,
        content: audio.ContentType.CONTENT_TYPE_SPEECH, // 兼容旧字段名
        rendererFlags: 0
      };

      // 3. 组装选项
      let options: audio.AudioRendererOptions = {
        streamInfo: streamInfo,
        rendererInfo: rendererInfo
      };

      // 4. 创建实例 (注意：API 22 使用 createAudioRenderer 函数)
      this.audioRenderer = await audio.createAudioRenderer(options);

      // 5. 监听状态变化
      this.audioRenderer.on('stateChange', (state: audio.AudioState) => {
        ttsServerLogger.info(`AudioRenderer State: ${state}`);
      });

      // 6. 开始播放
      await this.audioRenderer.start();
      ttsServerLogger.info('AudioRenderer started');

    } catch (error) {
      ttsServerLogger.error(`Create AudioRenderer failed: ${error}`);
    }
  }

  /**
   * Socket 消息回调处理
   * 严格遵循 SocketMessageInfo 接口定义
   * 不再直接写入，而是推入队列
   * @param info - SocketMessageInfo
   */
  private onSocketMessage(info: socket.SocketMessageInfo): void {
    if (!info.message || !(info.message instanceof ArrayBuffer)) {
      return;
    }

    // 1. 将数据推入队列
    this.audioQueue.push(info.message);

    // 2. 尝试处理队列
    this.processAudioQueue();
  }

  /**
   * 串行处理队列
   * 确保上一个 Buffer 完全写入后，再写下一个
   */
  private async processAudioQueue(): Promise<void> {
    // 如果正在处理中，或者队列为空，直接返回
    if (this.isProcessingQueue || this.audioQueue.length === 0) {
      return;
    }

    this.isProcessingQueue = true;

    try {
      // 循环直到队列清空
      while (this.audioQueue.length > 0) {
        // 取出队头数据 (注意：这里的 shift 可能性能一般，但对于音频流足够了)
        // 如果追求高性能，可以用一个指针索引
        const data = this.audioQueue.shift();
        if (data) {
          await this.writeAudioData(data);
        }
      }
    } catch (error) {
      ttsServerLogger.error(`Queue processing error: ${error}`);
    } finally {
      this.isProcessingQueue = false;
    }
  }

  /**
   * 写入音频数据
   * 修正了 write 接口的返回值处理
   * @param data - ArrayBuffer
   */
  private async writeAudioData(data: ArrayBuffer): Promise<void> {
    if (!this.audioRenderer) return;

    try {
      // API 22: write 接口返回 Promise<number>
      // 返回值: 0 成功, -1 失败
      const result = await this.audioRenderer.write(data);

      if (result === -1) {
        ttsServerLogger.error('AudioRenderer write failed');
      } else {
        ttsServerLogger.info(`Wrote ${data.byteLength} bytes to AudioRenderer`);
      }
    } catch (error) {
      ttsServerLogger.error(`Write error: ${error}`);
    }
  }

  public async stop(): Promise<void> {
    try {
      // 1. 停止播放器
      if (this.audioRenderer) {
        try {
          // 检查状态，只有在运行状态才 stop
          if (this.audioRenderer.state === audio.AudioState.STATE_RUNNING) {
            await this.audioRenderer.stop();
          }
          await this.audioRenderer.release();
        } catch (error) {
          console.error(`Audio release error: ${error}`);
        }
        this.audioRenderer = null;
      }

      // 2. 关闭客户端连接
      if (this.client) {
        try {
          // 移除监听器防止内存泄漏
          this.client.off('message');
          this.client.off('close');
          await this.client.close();
        } catch (error) {
          console.error(`Client close error: ${error}`);
        }
        this.client = null;
      }

      // 3. 关闭服务器
      if (this.server) {
        try {
          this.server.off('connect');
          await this.server.close();
        } catch (error) {
          console.error(`Server close error: ${error}`);
        }
        this.server = null;
      }

      console.info('TTS Player Service Stopped');

    } catch (error) {
      console.error(`Stop error: ${error}`);
    }
  }
}