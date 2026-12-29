import http from '@ohos.net.http';
import promptAction from '@ohos.promptAction';
import window from '@ohos.window';
import { common } from '@kit.AbilityKit';
import { media } from '@kit.MediaKit';
import fs from '@ohos.file.fs';
import logger from '../utils/Logger';

// NOT needed for now
// import sttdemo from 'libentry.so';

// ==================== 全局常量 ====================
const POLL_INTERVAL_MS = 3000; // 状态轮询间隔

export class STTResp {
  text: string | null = null;
}

export class DEST_ITEM {
  value: string = "";
  target: string = "";
};
const DEST_LIST: DEST_ITEM[] = [
  { value: "欢迎词（初始位置）", target: "00" },
  { value: "序章（位置不变）"  , target: "01" },
  { value: "总书记回信"  , target: "02" },
  { value: "何以交大视频"  , target: "03" },
  { value: "整体介绍"  , target: "04" },
  { value: "第一篇章"  , target: "05" },
  { value: "改革先锋"  , target: "06" },
  { value: "第二篇章"  , target: "07" },
  { value: "面向国家重大需求"  , target: "08" },
  { value: "挖泥船"  , target: "09" },
  { value: "服务海洋强国战略"  , target: "10" },
  { value: "深远海大设施"  , target: "11" },
  { value: "服务制造强国战略"  , target: "12" },
  { value: "面向世界科技前沿（论文墙）"  , target: "13" },
  { value: "量子科技成果"  , target: "14" },
  { value: "核聚变成果"  , target: "15" },
  { value: "人工智能"  , target: "16" },
  { value: "DeepRare成果"  , target: "17" },
  { value: "面向人民生命健康"  , target: "18" },
  { value: "人体模型成果"  , target: "19" },
  { value: "瑞金医院成果"  , target: "20" },
  { value: "仁济医院成果", target: "21" },
  { value: "面向经济主战场"  , target: "22" },
  { value: "孙浩团队成果"  , target: "23" },
  { value: "李俊团队成果"  , target: "24" },
  { value: "材料展台"  , target: "25" },
  { value: "丁文江团队成果"  , target: "26" },
  { value: "打卡拍照点"  , target: "27" },
  { value: "文科智慧"  , target: "28" },
  { value: "vr互动"  , target: "29" },
  { value: "大零号湾视频"  , target: "30" },
  { value: "大零号湾企业"  , target: "31" },
  { value: "节卡机器人"  , target: "32" },
  { value: "霖鼎光学"  , target: "33" },
  { value: "服务地方"  , target: "34" },
  { value: "云南洱海-海菜花"  , target: "35" },
  { value: "第三篇章-机械臂视频"  , target: "36" },
  { value: "交大何为视频"  , target: "37" },
  { value: "结束语"  , target: "38" }
];

// ==================== 主页面组件 ====================
@Entry
@Component
struct Index {
  // 网络请求相关状态
  @State status: string = '—';
  @State serverUrl: string = 'http://192.168.1.117:8080';
  @State selectedDest: string = "00";
  @State selectedIdx: number = 0;
  private pollTimer: number = -1;
  // STT/agent 配置
  @State sttAndAgentUrl: string = 'http://192.168.1.117:8081';

  // 语音录音/识别相关状态
  @State isRecording: boolean = false;
  @State recognizedText: string = '';
  @State recordTime: string = '00:00';
  @State isConverting: boolean = false;
  private seconds: number = 0;
  private recordTimer: number = 0;

  // 录音核心对象
  private avRecorder?: media.AVRecorder;
  private startingRecording: boolean = false;
  private cancelStart: boolean = false;
  private fileFd: number | null = null;
  private audioPath: string = '';
  private context = getContext(this) as common.UIAbilityContext;

  // 录音配置
  private avProfile: media.AVRecorderProfile = {
    audioBitrate: 64000,
    audioChannels: 1,
    audioCodec: media.CodecMimeType.AUDIO_AAC,
    audioSampleRate: 48000,
    fileFormat: media.ContainerFormatType.CFT_MPEG_4A,
  };

  private avConfig: media.AVRecorderConfig = {
    audioSourceType: media.AudioSourceType.AUDIO_SOURCE_TYPE_MIC,
    profile: this.avProfile,
    url: 'fd://'
  };

  // ==================== 生命周期 ====================
  aboutToAppear() {
    this.pollStatus();
    this.pollTimer = setInterval(() => this.pollStatus(), POLL_INTERVAL_MS);
    this.keepScreenOn(true);
  }

  aboutToDisappear() {
    clearInterval(this.pollTimer);
    this.releaseRecorder();
  }

  onPageHide() {
    this.releaseRecorder();
  }
  
  // ==================== 屏幕常亮 ======================
  async keepScreenOn(status: boolean) {
    try {
      let windowClass = await window.getLastWindow(this.context)
      await windowClass.setWindowKeepScreenOn(status)
    } catch (e) {
      logger.warn(`failed to keep screen on: ${(e as Error).message}`)
    }
  }

  // ==================== 网络请求功能 ====================
  // 轮询设备状态
  private pollStatus(): void {
    const base = this.serverUrl.trim();
    if (!base) return;

    const req = http.createHttp();
    req.request(`${base}/status`, {
      method: http.RequestMethod.GET,
      connectTimeout: 5000,
      readTimeout: 5000,
    }).then(resp => {
      this.status = String(resp.result);
    }).catch((err: Error) => {
      this.status = `connection failed: ${err.message}`;
    }).finally(() => req.destroy());
  }

  private sendTour() {
    const base = this.serverUrl.trim();
    if (!base) {
      promptAction.showToast({ message: "Please fill in the server URL for chassis" });
      logger.warn("serverUrl is empty")
      return;
    }

    const req = http.createHttp();
    req.request(`${base}/tour?dst=${this.selectedDest}`, {
      method: http.RequestMethod.PUT,
      connectTimeout: 3000,
      readTimeout: 3000,
    }).then(() => {
      const msg: string = `sent tour to dest: ${DEST_LIST[this.selectedIdx].value} (${this.selectedDest})`;
      logger.info(msg);
      promptAction.showToast({ message: msg });
    }).catch((err: Error) => {
      const msg: string = `sent failed: ${err.message}`;
      logger.error(msg);
      promptAction.showToast({ message: msg });
    }).finally(() => req.destroy());
  }

  private resetTour() {
    const base = this.serverUrl.trim();
    if (!base) {
      promptAction.showToast({ message: "Please fill in the server URL for chassis" });
      logger.warn("serverUrl is empty")
      return;
    }

    const req = http.createHttp();
    req.request(`${base}/reset`, {
      method: http.RequestMethod.PUT,
      connectTimeout: 3000,
      readTimeout: 3000,
    }).then(() => {
      const msg: string = "reset tour";
      logger.info(msg);
      promptAction.showToast({ message: msg });
    }).catch((err: Error) => {
      const msg: string = `reset failed: ${err.message}`;
      logger.error(msg);
      promptAction.showToast({ message: msg });
    }).finally(() => req.destroy());
  }

  // ==================== 语音录音功能 ====================
  async startRecording(): Promise<void> {
    if (this.startingRecording || this.isRecording) return;
    this.startingRecording = true;
    this.cancelStart = false;
    let path: string = '';
    let file: fs.File | undefined = undefined;
    let recorder: media.AVRecorder | undefined = undefined;
    try {
      path = `${this.context.cacheDir}/rec_${Date.now()}.m4a`;
      file = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE);
      if (this.cancelStart) return;
      this.avConfig.url = `fd://${file.fd}`;

      recorder = await media.createAVRecorder();
      if (this.cancelStart) return;
      recorder.on('error', (err) => {
        const msg: string = `recorder failed: ${err.message}`;
        logger.error(msg);
        promptAction.showToast({ message: msg });
      });

      await recorder.prepare(this.avConfig);
      if (this.cancelStart) return;
      await recorder.start();
      if (this.cancelStart) return;

      this.audioPath = path;
      this.fileFd = file.fd;
      this.avRecorder = recorder;
      this.isRecording = true;
      this.startRecordTimer();
    } catch (err) {
      const msg: string = `recorder startup failed: ${(err as Error).message}`;
      logger.error(msg);
      promptAction.showToast({ message: msg });
    } finally {
      if (file && !this.isRecording) {
        try {
          try {
            if (recorder) await recorder.release();
          } finally {
            await fs.close(file);
            await fs.unlink(path);
          }
        } catch (err) {
          logger.warn(`recorder cleanup failed: ${(err as Error).message}`);
        }
      }
      this.startingRecording = false;
    }
  }

  async stopRecording() {
    if (!this.avRecorder) return;

    try {
      await this.avRecorder.stop();
      await this.avRecorder.release();
      this.avRecorder = undefined;
      this.fileFd && fs.closeSync(this.fileFd);
      this.fileFd = null;

      this.isRecording = false;
      this.stopRecordTimer();
      this.sttConvert();
    } catch (err) {
      const msg: string = `recorder stop failed: ${(err as Error).message}`;
      logger.error(msg);
      promptAction.showToast({ message: msg });
    }
  }

  // 语音转文字（后端发送给 Agent）
  private async sttConvert() {
    try {
      const base = this.sttAndAgentUrl.trim();
      if (!base) {
        promptAction.showToast({ message: "Please fill in the STT URL" });
        logger.warn("sttAndAgentUrl is empty")
        throw new Error('STT Url is missing');
      }

      this.isConverting = true;
      logger.warn("====================== start STT convert ============================")
      const sttEndpoint = `${base}/v1/audio/transcriptions`;

      const req = http.createHttp();

      // 构建 multipart/form-data 请求 [[1]][[17]]
      const response = await req.request(sttEndpoint, {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'multipart/form-data'
        },
        // 表单字段列表（API 11+ 支持）
        multiFormDataList: [
          {
            name: 'file',                    // 表单字段名，对应 curl -F "file=@..."
            filePath: this.audioPath,        // 本地文件绝对路径（沙箱路径）
            remoteFileName: `rec_${Date.now()}.m4a`,  // 上传时的文件名
            contentType: 'audio/mp4'         // 文件 MIME 类型
          },
          {
            name: 'response_format',         // 表单字段名
            contentType: 'text/plain',
            data: 'json'                     // 字段值，对应 curl -F "response_format=json"
          }
          // 如需指定模型可添加:
          // { name: 'model', contentType: 'text/plain', data: 'whisper-1' }
        ],
        connectTimeout: 60000,   // 连接超时 30 秒（根级别参数）[[17]]
        readTimeout: 60000,      // 读取超时 30 秒（根级别参数）[[17]]
        expectDataType: http.HttpDataType.STRING  // 期望返回字符串类型
      });

      // 解析 OpenAI 格式响应: { "text": "recognized text here", ... }
      const result: STTResp = JSON.parse(response.result as string);
      if (result?.text) {
        this.recognizedText = result.text;
        logger.info(`STT recognized: ${result.text}`);
      } else {
        throw new Error('Invalid STT response: missing text field');
      }

    } catch (err) {
      this.recognizedText = `STT task failed: ${(err as Error).message}`;
      logger.error(this.recognizedText);
      promptAction.showToast({ message: this.recognizedText });
    } finally {
      this.isConverting = false;
      // 清理临时录音文件（优化缓存）
      try {
        this.audioPath && fs.unlinkSync(this.audioPath);
      } catch (cleanErr) {
        logger.warn(`failed to clean temp audio file: ${(cleanErr as Error).message}`);
      }
      logger.warn("====================== end STT convert ============================")
      promptAction.showToast({ message: "STT task finished!" });
    }
  }

  // ==================== 工具方法 ====================
  private startRecordTimer() {
    this.seconds = 0;
    this.recordTimer = setInterval(() => {
      this.seconds++;
      const m = Math.floor(this.seconds / 60).toString().padStart(2, '0');
      const s = (this.seconds % 60).toString().padStart(2, '0');
      this.recordTime = `${m}:${s}`;
    }, 1000);
  }

  private stopRecordTimer() {
    clearInterval(this.recordTimer);
    this.recordTimer = 0;
    this.recordTime = '00:00';
  }

  private releaseRecorder() {
    this.cancelStart = true;
    if (this.isRecording) this.stopRecording();
    clearInterval(this.recordTimer);
  }

  // ==================== UI 渲染 ====================
  build() {
    Scroll() {
      Column({ space: 20 }) {
        // 1. 设备状态
        this.StatusCard();
        // 2. 服务器地址
        this.ServerInput("Robot",this.serverUrl , v => this.serverUrl = v);
        // 3. 目的地下拉框
        this.DestSelector("Dest");
        this.ServerInput("STT", this.sttAndAgentUrl, v => this.sttAndAgentUrl = v)
        // 4. 语音录音（独立模块）
        this.RecordModule();
        // 5. 识别结果（仅展示）
        this.ResultCard();
        // 6. 确认发送（完全独立，和录音无关联）
        this.ConfirmBtn();
      }
      .padding(24)
      .width('100%')
    }
    .height('100%')
    .backgroundColor('#F7F8FA');
  }

  // 状态卡片
  @Builder StatusCard() {
    Column({ space: 6 }) {
      Text("Robot Status").fontSize(13).fontColor('#666');
      Text(this.status).width('100%').padding(12).backgroundColor('#fff')
        .borderRadius(8).border({ width: 1, color: '#E5E6EB' });
    }
  }

  // 服务器输入
  @Builder ServerInput(label: string, text: string, onChange: (_: string) => void) {
    Row({ space: 8 }) {
      Text(label).fontSize(16).fontWeight(FontWeight.Bold).width(50).fontColor('#007DFF');
      TextInput({ placeholder: 'http://ipv4:port', text: text })
        .layoutWeight(1).onChange(onChange);
    }
  }

  // 目的地下拉框
  @Builder DestSelector(label: string) {
    Row({ space: 8 }) {
      Text(label).fontSize(16).fontWeight(FontWeight.Bold).width(50).fontColor('#007DFF');
      Select(DEST_LIST)
        .selected(this.selectedIdx)
        .layoutWeight(1)
        .onSelect(
          idx => {
            this.selectedIdx = idx;
            this.selectedDest = DEST_LIST[idx].target;
          })
    }
  }

  // 录音模块（完全独立）
  @Builder RecordModule() {
    Column({ space: 10 }) {
      // 录音动画
      if (this.isRecording) {
        Row() {
          ForEach([1,2,3,4,5], () => {
            Rect().width(6).height(25).fill('#FF3B30')
              .animation({ duration: 500, iterations: -1, playMode: PlayMode.Alternate })
              .scale({ y: Math.random() * 0.6 + 0.4 });
          })
        }
      }
      Column() {
        Text(this.isRecording ? this.recordTime : 'Record')
          .fontColor(this.isRecording ? '#FF3B30' : '#007DFF');
      }
      .width(110).height(110).borderRadius(55)
      .backgroundColor(this.isRecording ? '#FFECEA' : '#E5F0FF')
      .justifyContent(FlexAlign.Center)
      .onClick(() => this.isRecording ? this.stopRecording() : this.startRecording())
    }.alignItems(HorizontalAlign.Center).width('100%');
  }

  // 识别结果（仅展示）
  @Builder ResultCard() {
    Column({ space: 6 }) {
      Text("STT Result").fontSize(13).fontColor('#666');
      Text(this.recognizedText || '[Empty]')
        .width('100%').padding(12)
        .backgroundColor('#fff').borderRadius(8).border({ width: 1, color: '#E5E6EB' });
    }
  }

  // 确认按钮
  @Builder ConfirmBtn() {
    Row({ space: 6 }) {
      Button("Confirm")
        .width('50%')
        .height(48).backgroundColor('#007DFF').borderRadius(8)
        .onClick(() => this.sendTour());
      Button("Reset Tour")
        .width('50%')
        .height(48).backgroundColor('#007DFF').borderRadius(8)
        .onClick(() => this.resetTour());
    }
  }
}
