import { abilityAccessCtrl, AbilityConstant, common, ConfigurationConstant, Permissions, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

import { AudioServerManager } from '../utils/AudioServerManager';
import { TTSPlayerService } from '../utils/TTSServerManager';

import logger from '../utils/Logger';


const permissions: Array<Permissions> = [
  'ohos.permission.MICROPHONE',
  'ohos.permission.WRITE_MEDIA',
  'ohos.permission.READ_MEDIA'
];

async function reqPermissionsFromUser(permissions: Array<Permissions>, context: common.UIAbilityContext): Promise<void> {
  let atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
  // requestPermissionsFromUser会判断权限的授权状态来决定是否唤起弹窗
  let data = await atManager.requestPermissionsFromUser(context, permissions);
  let grantStatus: Array<number> = data.authResults;
  let length: number = grantStatus.length;
  for (let i = 0; i < length; i++) {
    if (grantStatus[i] === 0) {
      // 用户授权，可以继续访问目标操作
      logger.info(`user granted permission: ${permissions[i]}`);
    } else {
      // 用户拒绝授权，提示用户必须授权才能访问当前页面的功能，并引导用户到系统设置中打开相应的权限
      logger.warn(`user refused to grant permission ${permissions[i]}. Grant status: ${grantStatus[i]}`);
      return;
    }
  }
}

export default class EntryAbility extends UIAbility {

  private tts: TTSPlayerService | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      logger.error('Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
    AudioServerManager.getInstance(this.context)
      .start()
      .catch((e: Error) => logger.error('Audio server start failed. Cause: %{public}s', JSON.stringify(e)));
    if (this.tts == null) {
      this.tts = new TTSPlayerService();
      // this.tts.start()
      //   .catch((e: Error) => logger.error('TTS stream player server start failed. Cause: %{public}s', JSON.stringify(e)));
    }
    logger.info('%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    logger.info('%{public}s', 'Ability onDestroy');
    if (this.tts) {
      this.tts.stop();
      this.tts = null;
    }
    AudioServerManager.getInstance().destroy();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    logger.info('%{public}s', 'Ability onWindowStageCreate');

    reqPermissionsFromUser(permissions, this.context);

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        logger.error('Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      logger.info('Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    logger.info('%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    logger.info('%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    // Ability has back to background
    logger.info('%{public}s', 'Ability onBackground');
  }
}