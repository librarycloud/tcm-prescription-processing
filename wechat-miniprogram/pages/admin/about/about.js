import { copyToClipboard, getAppBaseInfo, getDeviceInfo, isHarmonyOS } from '../../../utils/wechat';

const DEFAULT_VERSION = '1.5.0';

Page({
  data: {
    version: DEFAULT_VERSION,
    envLabel: '微信小程序',
    platformLabel: '-'
  },

  onLoad() {
    let version = DEFAULT_VERSION;
    let envLabel = '正式版';
    try {
      const accountInfo = wx.getAccountInfoSync();
      version = accountInfo?.miniProgram?.version || DEFAULT_VERSION;
      const env = accountInfo?.miniProgram?.envVersion;
      envLabel = env === 'develop' ? '开发版' : (env === 'trial' ? '体验版' : '正式版');
    } catch (e) {}

    const device = getDeviceInfo();
    const base = getAppBaseInfo();
    const osName = isHarmonyOS()
      ? 'HarmonyOS'
      : (device.system || device.platform || '未知系统');
    const sdk = base.SDKVersion ? `基础库 ${base.SDKVersion}` : '';

    this.setData({
      version,
      envLabel,
      platformLabel: [osName, sdk].filter(Boolean).join(' · ') || '微信小程序'
    });
  },

  goPrivacy() {
    wx.navigateTo({ url: '/pages/agreement/privacy/privacy' });
  },

  goService() {
    wx.navigateTo({ url: '/pages/agreement/service/service' });
  },

  copyIcp() {
    copyToClipboard('沪ICP备2026040883号-2A', 'ICP备案号');
  }
});
