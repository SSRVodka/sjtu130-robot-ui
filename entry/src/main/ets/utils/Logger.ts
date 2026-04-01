import hilog from '@ohos.hilog'

class Logger {
  private domain: number = 0x000
  private prefix: string = ''

  constructor(prefix: string) {
    this.prefix = prefix
    this.domain = 0x000
  }

  debug(format: string, ...args: any[]): void {
    hilog.debug(this.domain, this.prefix, format, args)
  }

  info(format: string, ...args: any[]): void {
    hilog.info(this.domain, this.prefix, format, args)
  }

  warn(format: string, ...args: any[]): void {
    hilog.warn(this.domain, this.prefix, format, args)
  }

  error(format: string, ...args: any[]): void {
    hilog.error(this.domain, this.prefix, format, args)
  }
}

const _audioServerLogger = new Logger("[SSRVodka-AudioServerManager]");
export const audioServerLogger = _audioServerLogger;

const _ttsServerLogger = new Logger("[SSRVodka-TTSServerManager]");
export const ttsServerLogger = _ttsServerLogger;

export default new Logger('[SSRVodka-MAIN-UI]');
