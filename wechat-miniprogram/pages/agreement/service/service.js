import { loadRemoteLegalBlocks } from '../../../utils/legal-doc';

Page({
  data: {
    blocks: []
  },

  async onLoad() {
    const blocks = await loadRemoteLegalBlocks('user_agreement');
    if (blocks.length) {
      this.setData({ blocks });
    }
  }
});
