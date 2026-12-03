import { getSessions, revokeSession } from '../../../api/auth';
import { formatDate } from '../../../utils/format';

function decorateSession(item) {
  return {
    ...item,
    deviceTitle: item.deviceName || '未知设备',
    ipText: item.ip || '未知 IP',
    locationText: item.location || '未知地点',
    lastActiveText: item.lastActiveAt ? formatDate(item.lastActiveAt) : '-'
  };
}

Page({
  data: {
    loading: false,
    revokingJti: '',
    revokingAll: false,
    sessions: [],
    hasOtherDevices: false
  },

  onShow() {
    this.load();
  },

  async onPullDownRefresh() {
    try {
      await this.load();
    } finally {
      wx.stopPullDownRefresh();
    }
  },

  async load() {
    this.setData({ loading: true });
    try {
      const data = await getSessions();
      const sorted = (Array.isArray(data) ? data : [])
        .sort((a, b) => {
          if (Boolean(a.isCurrent) !== Boolean(b.isCurrent)) {
            return a.isCurrent ? -1 : 1;
          }
          return Number(b.lastActiveAt || 0) - Number(a.lastActiveAt || 0);
        })
        .map(decorateSession);
      this.setData({
        sessions: sorted,
        hasOtherDevices: sorted.some((s) => !s.isCurrent)
      });
    } finally {
      this.setData({ loading: false });
    }
  },

  revokeOne(e) {
    const jti = e.currentTarget.dataset.jti;
    const name = e.currentTarget.dataset.name || '该设备';
    if (!jti || this.data.revokingJti) return;
    wx.showModal({
      title: '退出登录',
      content: `确认将当前账号在 ${name} 上退出登录吗？`,
      confirmColor: '#d54941',
      success: async (res) => {
        if (!res.confirm) return;
        this.setData({ revokingJti: jti });
        try {
          await revokeSession(jti);
          const sessions = this.data.sessions.filter((s) => s.jti !== jti);
          this.setData({
            sessions,
            hasOtherDevices: sessions.some((s) => !s.isCurrent)
          });
          wx.showToast({ title: '已退出该设备', icon: 'success' });
        } finally {
          this.setData({ revokingJti: '' });
        }
      }
    });
  },

  revokeAllOthers() {
    const others = this.data.sessions.filter((s) => !s.isCurrent);
    if (!others.length || this.data.revokingAll) return;
    wx.showModal({
      title: '退出所有其他设备',
      content: '确认将当前账号在所有其他设备上退出登录吗？',
      confirmColor: '#d54941',
      success: async (res) => {
        if (!res.confirm) return;
        this.setData({ revokingAll: true });
        try {
          for (const item of others) {
            await revokeSession(item.jti).catch(() => {});
          }
          await this.load();
          wx.showToast({ title: '已退出其他设备', icon: 'success' });
        } finally {
          this.setData({ revokingAll: false });
        }
      }
    });
  }
});
