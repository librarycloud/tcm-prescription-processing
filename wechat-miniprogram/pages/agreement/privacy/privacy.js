import { loadRemoteLegalBlocks } from '../../../utils/legal-doc';

Page({
  data: {
    blocks: []
  },

  async onLoad() {
    const blocks = await loadRemoteLegalBlocks('privacy_policy');
    if (blocks.length) {
      this.setData({ blocks });
    }
  }
});
